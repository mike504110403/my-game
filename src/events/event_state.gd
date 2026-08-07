extends RefCounted
class_name EventState
## EventState — narrative-event run logic (P1, see docs/adr/0006 and
## .claude/briefs/p1-event-engine.md). Replaces the pre-pivot per-battle and
## per-run state machines.
##
## Pure logic, no scene-tree dependency beyond reaching the EventDB autoload
## for event/ending data (same trust boundary the old state machines had
## with the old card/enemy/relic registry). An RNG is injected into
## setup_run() for future use (branching
## content, random flavor) even though no rule in P1 actually rolls dice yet
## — no bare randi()/randf() may ever be added here; go through the injected
## RandomNumberGenerator instead.
##
## Public seam:
##   setup_run(rng, config={}) -> Array[String]   error list, empty == success
##   current_event() -> Dictionary                deep copy; {} once outcome() != ""
##   choose(choice_index) -> Dictionary            {ok, applied, outcome} / {ok:false, reason}
##   peek(choice_index) -> Dictionary              {ok, summary} / {ok:false, reason} — P2b,
##                                                 see that method's own doc comment
##   hp() / max_hp() / san() / max_san()
##   items() -> Array[String]                      copy
##   flags() -> Array[String]                       copy, one entry per set flag
##   outcome() -> String                           "" while ongoing, else the ending id reached
##   encounter_count() -> int
##   foresight_charges() -> int                    P2b, remaining peek() budget for this run
##
## static var active: EventState — cross-scene handoff, same static-field
## idea the pre-pivot run state used (change_scene_to_file() has no built-in way to
## carry a RefCounted's data into the next scene, and the brief rules out
## adding a new autoload just for this).
##
## Design note on current_event()'s choices: EVERY choice from the raw event
## data is returned, not just the visible ones — each is augmented with
## visible/enabled/locked_reason so gating is directly assertable in tests
## without needing a UI. Filtering out invisible choices before rendering is
## the caller's job (scenes/event.gd).
##
## Design note on gating priority: when a choice's requires dict fails more
## than one condition at once, locked_reason reports the first one found by
## checking in schema order san_min, item, flag, not_flag (san_max is
## handled separately — it hides rather than disables, so it never produces
## a locked_reason). This ordering isn't specified by the brief; it's fixed
## here as a single documented choice so behavior is deterministic and a
## content author can rely on it, rather than left ambiguous per call site.
##
## Design note on choose()'s "applied" dict: reports exactly what changed
## this call (hp_delta/san_delta are the actual clamped deltas, not the raw
## effect values) plus how the transition was decided
## ("goto"/"ending"/"forced_death"/"forced_madness") and its target id. This
## mirrors the pre-pivot battle loop's play/end-turn event dictionaries —
## UI code reads these to decide which sfx to play instead of diffing
## before/after stats itself.

const CONFIG_START_HP := "start_hp"
const CONFIG_MAX_HP := "max_hp"
const CONFIG_START_SAN := "start_san"
const CONFIG_MAX_SAN := "max_san"
const CONFIG_START_ITEMS := "start_items"
const CONFIG_ENTRY_EVENT := "entry_event"
## P2b additions (main_menu wires these from MemoryTree.aggregate_effects()/
## HeirloomVault.aggregate_equipped() — see .claude/briefs/p2b-meta-wiring.md).
## Neither changes existing gating/effects/forced-transition semantics for a
## run that doesn't set them (both default to their "off" value below).
const CONFIG_INSIGHT_ALWAYS := "insight_always"
const CONFIG_FORESIGHT_CHARGES := "foresight_charges"
const ALLOWED_CONFIG_KEYS: Array[String] = [
	CONFIG_START_HP,
	CONFIG_MAX_HP,
	CONFIG_START_SAN,
	CONFIG_MAX_SAN,
	CONFIG_START_ITEMS,
	CONFIG_ENTRY_EVENT,
	CONFIG_INSIGHT_ALWAYS,
	CONFIG_FORESIGHT_CHARGES,
]

const DEFAULT_MAX_HP := 70
const DEFAULT_MAX_SAN := 50

## Hardcoded forced-transition targets — EventDB.validate() flags their
## absence from events.json/endings.json as a data error (see
## EventDB.REQUIRED_MADNESS_EVENT_ID / REQUIRED_DEATH_ENDING_ID), so by the
## time a validated dataset reaches this class both are guaranteed to exist.
const MADNESS_ONSET_EVENT_ID := "ev_madness_onset"
const DEATH_ENDING_ID := "ending_death"
const IN_MADNESS_FLAG := "in_madness"

const TRANSITION_GOTO := "goto"
const TRANSITION_ENDING := "ending"
const TRANSITION_FORCED_DEATH := "forced_death"
const TRANSITION_FORCED_MADNESS := "forced_madness"

const LOCKED_SAN := "ui.event.locked_san"
const LOCKED_ITEM := "ui.event.locked_item"
const LOCKED_FLAG := "ui.event.locked_flag"

static var active: EventState = null

var _rng: RandomNumberGenerator
var _hp := 0
var _max_hp := 0
var _san := 0
var _max_san := 0
var _items: Array[String] = []
var _flags: Dictionary = {}
var _current_event_id := ""
var _outcome := ""
var _encounter_count := 0
var _insight_always := false
var _foresight_charges := 0
## Set-like (no duplicates), file order of first visit — every event id this
## run has actually stood on (the entry event, plus every id
## _current_event_id is ever reassigned to via goto/forced-madness). Feeds
## RunSettlement.settle()'s meta-progression write (chronicle-engine wave,
## ADR 0007's "events_any" chapter-unlock condition) — see visited_events().
var _visited_events: Array[String] = []


# ---------------------------------------------------------------------------
# Public seam
# ---------------------------------------------------------------------------

## Initializes a fresh run (or completely resets an existing one — every
## field below is unconditionally reassigned, so a second call is a full
## reset, never a partial merge with leftover state from the first). Returns
## an error list (empty == success); on any error, state is left untouched
## (caller should not proceed).
func setup_run(rng: RandomNumberGenerator, config: Dictionary = {}) -> Array[String]:
	var errors: Array[String] = []
	if rng == null:
		errors.append("rng must not be null")
		return errors

	for key in config.keys():
		if not ALLOWED_CONFIG_KEYS.has(String(key)):
			errors.append("setup_run() config: unknown key '%s'" % str(key))

	var db := _event_db()
	if db == null:
		errors.append("EventDB autoload not found")
		return errors

	var all_events: Array = db.all_events()
	if all_events.is_empty():
		errors.append("no events loaded from EventDB")

	_validate_config_values(config, errors, all_events)
	if not errors.is_empty():
		return errors

	var max_hp: int = int(config.get(CONFIG_MAX_HP, DEFAULT_MAX_HP))
	var max_san: int = int(config.get(CONFIG_MAX_SAN, DEFAULT_MAX_SAN))

	_rng = rng
	_max_hp = max_hp
	_hp = int(config.get(CONFIG_START_HP, max_hp))
	_max_san = max_san
	_san = int(config.get(CONFIG_START_SAN, max_san))
	_items = []
	if config.has(CONFIG_START_ITEMS):
		for item in (config.get(CONFIG_START_ITEMS) as Array):
			_items.append(String(item))
	_flags = {}
	_encounter_count = 0
	_outcome = ""
	_insight_always = bool(config.get(CONFIG_INSIGHT_ALWAYS, false))
	_foresight_charges = int(config.get(CONFIG_FORESIGHT_CHARGES, 0))
	_visited_events = []

	if config.has(CONFIG_ENTRY_EVENT):
		_current_event_id = String(config.get(CONFIG_ENTRY_EVENT))
	else:
		_current_event_id = String((all_events[0] as Dictionary).get("id", ""))
	_mark_visited(_current_event_id)

	return []


## Value-level validation for setup_run()'s config — same trust-boundary
## treatment the old per-battle setup's config check used: a malformed
## value is a reported setup error, never silently coerced or defaulted away.
func _validate_config_values(config: Dictionary, errors: Array[String], all_events: Array) -> void:
	var max_hp: int = int(config.get(CONFIG_MAX_HP, DEFAULT_MAX_HP))
	if config.has(CONFIG_MAX_HP) and (not (config[CONFIG_MAX_HP] is int) or max_hp <= 0):
		errors.append("setup_run() config: '%s' must be an integer > 0 (got %s)" % [CONFIG_MAX_HP, str(config[CONFIG_MAX_HP])])

	var start_hp: int = int(config.get(CONFIG_START_HP, max_hp))
	if config.has(CONFIG_START_HP):
		if not (config[CONFIG_START_HP] is int) or start_hp <= 0:
			errors.append("setup_run() config: '%s' must be an integer > 0 (got %s)" % [CONFIG_START_HP, str(config[CONFIG_START_HP])])
		elif start_hp > max_hp:
			errors.append("setup_run() config: '%s' (%d) must not exceed '%s' (%d)" % [CONFIG_START_HP, start_hp, CONFIG_MAX_HP, max_hp])

	var max_san: int = int(config.get(CONFIG_MAX_SAN, DEFAULT_MAX_SAN))
	if config.has(CONFIG_MAX_SAN) and (not (config[CONFIG_MAX_SAN] is int) or max_san <= 0):
		errors.append("setup_run() config: '%s' must be an integer > 0 (got %s)" % [CONFIG_MAX_SAN, str(config[CONFIG_MAX_SAN])])

	var start_san: int = int(config.get(CONFIG_START_SAN, max_san))
	if config.has(CONFIG_START_SAN):
		if not (config[CONFIG_START_SAN] is int) or start_san < 0:
			errors.append("setup_run() config: '%s' must be an integer >= 0 (got %s)" % [CONFIG_START_SAN, str(config[CONFIG_START_SAN])])
		elif start_san > max_san:
			errors.append("setup_run() config: '%s' (%d) must not exceed '%s' (%d)" % [CONFIG_START_SAN, start_san, CONFIG_MAX_SAN, max_san])

	if config.has(CONFIG_START_ITEMS):
		var items_config: Variant = config[CONFIG_START_ITEMS]
		if not (items_config is Array):
			errors.append("setup_run() config: '%s' must be an Array" % CONFIG_START_ITEMS)
		else:
			for item in (items_config as Array):
				if not (item is String) or String(item) == "":
					errors.append("setup_run() config: '%s' entries must be non-empty Strings (got %s)" % [CONFIG_START_ITEMS, str(item)])

	if config.has(CONFIG_ENTRY_EVENT):
		var entry_event: Variant = config[CONFIG_ENTRY_EVENT]
		if not (entry_event is String) or String(entry_event) == "":
			errors.append("setup_run() config: '%s' must be a non-empty String" % CONFIG_ENTRY_EVENT)
		else:
			var found := false
			for event in all_events:
				if String((event as Dictionary).get("id", "")) == String(entry_event):
					found = true
					break
			if not found:
				errors.append("setup_run() config: '%s' references unknown event id '%s'" % [CONFIG_ENTRY_EVENT, String(entry_event)])

	if config.has(CONFIG_INSIGHT_ALWAYS) and not (config[CONFIG_INSIGHT_ALWAYS] is bool):
		errors.append("setup_run() config: '%s' must be a bool (got %s)" % [CONFIG_INSIGHT_ALWAYS, str(config[CONFIG_INSIGHT_ALWAYS])])

	if config.has(CONFIG_FORESIGHT_CHARGES):
		var foresight_charges: Variant = config[CONFIG_FORESIGHT_CHARGES]
		if not (foresight_charges is int) or int(foresight_charges) < 0:
			errors.append("setup_run() config: '%s' must be an integer >= 0 (got %s)" % [CONFIG_FORESIGHT_CHARGES, str(foresight_charges)])


## Returns {} once the run has ended (outcome() != ""). Otherwise a deep
## copy of the current event with each choice augmented by visible/enabled/
## locked_reason — see the gating design note at the top of this file.
func current_event() -> Dictionary:
	if _outcome != "":
		return {}
	var event := _get_event_copy(_current_event_id)
	if event.is_empty():
		return {}
	_annotate_choices(event)
	return event


## Applies choice_index's effects and returns {ok:true, applied:{...},
## outcome:String} on success, or {ok:false, reason:String} — with state
## left completely unchanged — on any illegal call: the run already ended,
## an out-of-range/negative index, or a choice that isn't currently
## selectable (hidden or disabled).
func choose(choice_index: int) -> Dictionary:
	if _outcome != "":
		return {"ok": false, "reason": "already_ended"}

	var event := _get_event_copy(_current_event_id)
	if event.is_empty():
		return {"ok": false, "reason": "no_current_event"}
	_annotate_choices(event)

	var choices: Array = event.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return {"ok": false, "reason": "invalid_index"}

	var choice: Dictionary = choices[choice_index]
	if not bool(choice.get("enabled", false)):
		return {"ok": false, "reason": "choice_unavailable"}

	var effects: Dictionary = choice.get("effects", {})
	var applied := _apply_effects(effects)

	_encounter_count += 1
	return {"ok": true, "applied": applied, "outcome": _outcome}


## P2b "predisive insight" — a bounded, non-mutating look at what
## choice_index's effects WOULD do, without applying them: hp/san deltas,
## item add/remove, whether it sets a flag, and which transition kind the
## choice itself declares ("goto" or "ending") — deliberately never the
## transition's TARGET id, since foresight is "a sense of the cost", not a
## walkthrough. This also means a peek at a choice that declares "goto"
## never reveals that a forced hp<=0/san<=0 transition would actually fire
## instead (that's only resolved by really applying the effects in
## choose()) — peek reports the choice's own declared shape, not a
## simulation of _resolve_transition()'s runtime priority rules.
##
## Consumes exactly one of the run's foresight_charges on success. Every
## rejection path (already ended, bad index, hidden/disabled choice, no
## charges left) leaves state — including the charge count — completely
## unchanged, mirroring choose()'s own "reject with state untouched"
## discipline.
func peek(choice_index: int) -> Dictionary:
	if _outcome != "":
		return {"ok": false, "reason": "already_ended"}

	if _foresight_charges <= 0:
		return {"ok": false, "reason": "no_charges"}

	var event := _get_event_copy(_current_event_id)
	if event.is_empty():
		return {"ok": false, "reason": "no_current_event"}
	_annotate_choices(event)

	var choices: Array = event.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return {"ok": false, "reason": "invalid_index"}

	var choice: Dictionary = choices[choice_index]
	if not bool(choice.get("enabled", false)):
		return {"ok": false, "reason": "choice_unavailable"}

	var effects: Dictionary = choice.get("effects", {})
	var summary := {
		"hp_delta": int(effects.get("hp", 0)),
		"san_delta": int(effects.get("san", 0)),
		"add_item": String(effects.get("add_item", "")),
		"remove_item": String(effects.get("remove_item", "")),
		"sets_flag": effects.has("set_flag"),
		"transition_type": TRANSITION_GOTO if effects.has("goto") else TRANSITION_ENDING,
	}

	_foresight_charges -= 1
	return {"ok": true, "summary": summary}


func hp() -> int:
	return _hp


func max_hp() -> int:
	return _max_hp


func san() -> int:
	return _san


func max_san() -> int:
	return _max_san


func items() -> Array[String]:
	return _items.duplicate()


func flags() -> Array[String]:
	var out: Array[String] = []
	for key in _flags.keys():
		out.append(String(key))
	return out


func outcome() -> String:
	return _outcome


func encounter_count() -> int:
	return _encounter_count


func foresight_charges() -> int:
	return _foresight_charges


## Copy of every event id this run has actually stood on, file order of
## first visit. See the field's own doc comment.
func visited_events() -> Array[String]:
	return _visited_events.duplicate()


# ---------------------------------------------------------------------------
# Internal: gating
# ---------------------------------------------------------------------------

## Records `id` into _visited_events exactly once (set-like — see that
## field's own doc comment). Called for the entry event (setup_run()) and
## every subsequent _current_event_id reassignment in _resolve_transition()
## (goto, forced-madness); never for a forced-death or a declared "ending"
## transition, since neither of those changes _current_event_id.
func _mark_visited(id: String) -> void:
	if not _visited_events.has(id):
		_visited_events.append(id)


func _get_event_copy(id: String) -> Dictionary:
	var db := _event_db()
	if db == null:
		return {}
	return db.get_event(id)


## Mutates event["choices"] in place, replacing each raw choice dict with an
## annotated copy carrying visible/enabled/locked_reason. event must already
## be this instance's own deep copy (from _get_event_copy) — never the
## EventDB cache — since this function writes into it.
func _annotate_choices(event: Dictionary) -> void:
	var raw_choices: Array = event.get("choices", [])
	var annotated: Array = []
	for choice in raw_choices:
		annotated.append(_evaluate_choice(choice as Dictionary))
	event["choices"] = annotated


func _evaluate_choice(choice: Dictionary) -> Dictionary:
	var out := choice.duplicate(true)
	var requires: Dictionary = choice.get("requires", {})

	var visible := true
	# P2b: insight_always (from a purchased MemoryTree node) only lifts the
	# san_max gate's HIDING behavior — it does not touch enabled/
	# locked_reason below, matching the brief's "只影響可見性，其餘語意不變".
	if requires.has("san_max") and _san > int(requires["san_max"]) and not _insight_always:
		visible = false

	var enabled := visible
	var locked_reason := ""
	if visible:
		if requires.has("san_min") and _san < int(requires["san_min"]):
			enabled = false
			locked_reason = LOCKED_SAN
		elif requires.has("item") and not _items.has(String(requires["item"])):
			enabled = false
			locked_reason = LOCKED_ITEM
		elif requires.has("flag") and not _flags.has(String(requires["flag"])):
			enabled = false
			locked_reason = LOCKED_FLAG
		elif requires.has("not_flag") and _flags.has(String(requires["not_flag"])):
			enabled = false
			locked_reason = LOCKED_FLAG

	out["visible"] = visible
	out["enabled"] = enabled
	out["locked_reason"] = locked_reason
	return out


# ---------------------------------------------------------------------------
# Internal: effect resolution
#
# Settlement order (frozen by the brief): hp/san adjust (clamped) -> item/
# flag -> forced transition check -> declared transition (goto/ending),
# applied only if no forced transition fired.
# ---------------------------------------------------------------------------

func _apply_effects(effects: Dictionary) -> Dictionary:
	var applied := {
		"hp_delta": 0,
		"san_delta": 0,
		"added_item": "",
		"removed_item": "",
		"set_flag": "",
		"transition": "",
		"target": "",
	}

	if effects.has("hp"):
		var before_hp := _hp
		_hp = clampi(_hp + int(effects["hp"]), 0, _max_hp)
		applied["hp_delta"] = _hp - before_hp

	if effects.has("san"):
		var before_san := _san
		_san = clampi(_san + int(effects["san"]), 0, _max_san)
		applied["san_delta"] = _san - before_san

	if effects.has("add_item"):
		var add_id := String(effects["add_item"])
		if not _items.has(add_id):
			_items.append(add_id)
		applied["added_item"] = add_id

	if effects.has("remove_item"):
		var remove_id := String(effects["remove_item"])
		_items.erase(remove_id)
		applied["removed_item"] = remove_id

	if effects.has("set_flag"):
		var flag_name := String(effects["set_flag"])
		_flags[flag_name] = true
		applied["set_flag"] = flag_name

	_resolve_transition(effects, applied)
	return applied


## Forced transitions are judged before the choice's own declared transition
## (goto/ending) and, when one fires, replace it entirely — a choice that
## both drops hp to 0 and declares an "ending" never reaches that ending;
## it reaches the death ending instead. hp==0 takes priority over san==0 if
## both happen on the same choice (mirrors the old battle loop's outcome
## resolution "enemy check first" tie-break precedent: one terminal condition must win
## deterministically rather than leaving both partially applied).
func _resolve_transition(effects: Dictionary, applied: Dictionary) -> void:
	if _hp <= 0:
		_outcome = DEATH_ENDING_ID
		applied["transition"] = TRANSITION_FORCED_DEATH
		applied["target"] = DEATH_ENDING_ID
		return

	if _san <= 0 and not _flags.has(IN_MADNESS_FLAG):
		_flags[IN_MADNESS_FLAG] = true
		_current_event_id = MADNESS_ONSET_EVENT_ID
		_mark_visited(_current_event_id)
		applied["transition"] = TRANSITION_FORCED_MADNESS
		applied["target"] = MADNESS_ONSET_EVENT_ID
		return

	if effects.has("goto"):
		_current_event_id = String(effects["goto"])
		_mark_visited(_current_event_id)
		applied["transition"] = TRANSITION_GOTO
		applied["target"] = _current_event_id
	elif effects.has("ending"):
		_outcome = String(effects["ending"])
		applied["transition"] = TRANSITION_ENDING
		applied["target"] = _outcome


# ---------------------------------------------------------------------------
# Internal: EventDB access
# ---------------------------------------------------------------------------

func _event_db() -> Node:
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null("EventDB")
	return null
