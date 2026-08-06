extends RefCounted
## Reachability guard for the P3 C-line content (data/events.json + data/
## endings.json — 25 events, 3 endings, see docs/story/c-line-script.md),
## run from tests/run_tests.gd. Replaces the P1 placeholder-chain version of
## this file (5 events, 6 reachable states) — see git history for that
## version's technique writeup.
##
## Why this is NOT a single exhaustive BFS over full concrete state anymore:
## the P1 placeholder chain had ~6 reachable (event, hp, san, items, flags)
## states total, so a plain memoized BFS over exact hp/san values and full
## item/flag sets finished in "a fraction of a second" (see that version's
## own header). The P3 content has 25 events, ~20 largely-independent
## story flags, and several revisitable hub events (ev_church, ev_streets,
## ev_tidal_stairs) — the same exact-state BFS technique was measured (via
## an offline Python mirror of this exact algorithm, same state key, same
## settlement rules) to need on the order of a quarter million distinct
## states before it stumbles onto 'ending_death'/'ending_madness', even
## though the graph-shortest routes to those endings are only 14 choices
## long. hp/san combinatorics compounding with the flag/item powerset is
## what balloons the reachable state count, not path length. Full
## exhaustive coverage of that space is not worth paying for in a test that
## runs on every `run_tests.gd` invocation.
##
## So this file uses two techniques instead, matching what each fact
## actually needs:
##  1. A capped exhaustive BFS (same clone/state-key idiom as before) for
##     the facts that surface CHEAP in that same offline measurement —
##     'ending_calm' shortest path (found at depth 8, ~1300 states) and at
##     least one san_max ("insight") choice becoming visible (found at
##     depth 7, ~2500 states). STATE_CAP is set an order of magnitude above
##     what was actually needed, so this remains a real (if bounded)
##     exhaustive search over that budget, not a heuristic.
##  2. Two explicit scripted walkthroughs — the same pattern
##     event_state_tests.gd already uses for
##     _test_integration_walkthrough_death_ending /
##     _test_integration_walkthrough_madness_ending — replaying a fixed,
##     hand-verified choice sequence through the real EventState seam to
##     prove 'ending_death' and 'ending_madness' are each reachable from
##     the default start. Each sequence was derived from the same offline
##     BFS mirror (so it is a real measured route, not guessed) and is
##     replayed here through the production seam, so any drift in gating/
##     effects/settlement order between the mirror and the real engine
##     would turn these red.
##
## Also included: an art-asset existence guard (P3 acceptance criterion —
## every event's "art" field must resolve to a real file under
## assets/art/events/), since this is the file the P3 brief names as the
## fallback home for that check if EventDB/event_db_tests carries no
## equivalent.

const EventState := preload("res://src/events/event_state.gd")

## An order of magnitude above the ~2500 states actually needed to reach
## MIN_STEPS_TO_ENDING_CALM and the first visible insight choice (measured
## offline) — see header. Exceeding this cap during the capped BFS is
## itself a test failure (see run()), not a silent partial result.
const STATE_CAP := 25000

## Measured shortest path (see header) from the default start (ev_dock,
## HP70/SAN50, no items/flags) to 'ending_calm':
##   ev_dock.take_notice -> ev_streets.enter_chandlery ->
##   ev_chandlery.ask_scored_column -> ev_mob.shove_through ->
##   ev_shore_night.main_mouth -> ev_sea_cave.kneel_among_them ->
##   ev_rite.rush_altar -> ev_dawn_ferry.take_her_aboard
## Satisfies the P3 transcription notes' "predict >= 6" — the v1.1 script
## edit that gave ev_chandlery.c a shortcut into ev_mob (see docs/story/
## c-line-script.md's transcription note 6) makes this shorter than a full
## main-story walk, but still requires clearing Act 1 -> a crisis event ->
## Act 3's cave/rite/ferry chain, so 8 remains a real structural minimum,
## not a shortcut back to a single hub choice.
const MIN_STEPS_TO_ENDING_CALM := 8

## Hand-verified (via the offline BFS mirror, then replayed against the
## real EventState seam) scripted route to 'ending_death': presses the
## innkeeper twice (san_min:30 gate, satisfied both times) to rack up san
## loss fast, loops the followed/inn/room7 crisis once, then funnels
## through ev_chandlery's v1.1 ev_mob shortcut and the Act 3 chain to reach
## ev_rite with san <= 10 (unlocking the 'watch_to_end' insight choice),
## then takes the altar's empty place — hp:-999 clamps to 0 and the
## engine's forced-death priority (EventState._resolve_transition(), hp<=0
## checked before any declared transition) fires, overriding this choice's
## own declared "ending" (added purely to satisfy schema — see the P3 brief
## decision approving this fix and data/events.json's own comment).
const DEATH_WALKTHROUGH: Array = [
	["ev_dock", "head_to_inn"],
	["ev_inn", "press_pause"],
	["ev_room7", "read_all"],
	["ev_streets", "stop_passerby"],
	["ev_followed", "turn_and_face"],
	["ev_inn", "press_pause"],
	["ev_room7", "read_all"],
	["ev_streets", "enter_chandlery"],
	["ev_chandlery", "ask_scored_column"],
	["ev_mob", "shove_through"],
	["ev_shore_night", "main_mouth"],
	["ev_sea_cave", "kneel_among_them"],
	["ev_rite", "watch_to_end"],
	["ev_mad_priest", "take_empty_place"],
]

## Same route as DEATH_WALKTHROUGH up to ev_rite (see above), diverging
## only at the final choice: bowing back to the priest declares
## 'ending_madness' outright (no forced transition involved here — hp/san
## are both still above zero at this point), unlike the death route's
## forced-transition override.
const MADNESS_WALKTHROUGH: Array = [
	["ev_dock", "head_to_inn"],
	["ev_inn", "press_pause"],
	["ev_room7", "read_all"],
	["ev_streets", "stop_passerby"],
	["ev_followed", "turn_and_face"],
	["ev_inn", "press_pause"],
	["ev_room7", "read_all"],
	["ev_streets", "enter_chandlery"],
	["ev_chandlery", "ask_scored_column"],
	["ev_mob", "shove_through"],
	["ev_shore_night", "main_mouth"],
	["ev_sea_cave", "kneel_among_them"],
	["ev_rite", "watch_to_end"],
	["ev_mad_priest", "bow_in_return"],
]

## P3 content review fix round F1 (D1, MAJOR): the reachability rewrite that
## replaced the P1 placeholder chain's exhaustive BFS (see header) dropped
## the old version's direct 'ev_madness_onset' reachability assertion, and
## both scripted walkthroughs above reach their endings via a DECLARED
## "ending" transition, not the forced one — CLAUDE.md's headline SAN-zero-
## forces-madness rule (and the whole 3-event madness line: ev_madness_onset/
## ev_mad_streets/ev_mad_priest/ev_mad_notices, each with in-degree 0 from
## normal content and reachable ONLY via this one forced edge) therefore had
## zero coverage against real P3 content — a shape guard that looked
## complete but tested nothing load-bearing about the mechanic it exists to
## guard.
##
## Route hand-verified independently (an offline Python mirror of this exact
## algorithm/state key/settlement rules — same technique used throughout
## this file — before transcribing into GDScript) against the reviewer's own
## independently-derived route; both agree on every SAN value and the exact
## step where the forced transition fires:
##   dock.follow_paste(-3=47) -> streets.stop_passerby(-2=45) ->
##   followed.turn_and_face(-7=38) -> inn.press_pause(-3=35, san_min:30 OK
##   at san 38) -> room7.read_all(-8=27) -> streets.stop_passerby(-2=25) ->
##   followed.turn_and_face(-7=18) -> inn.go_upstairs(+0=18, press_pause's
##   san_min:30 no longer satisfiable here — go_upstairs is its unconditional
##   sibling, same add_item:brass_key effect) -> room7.read_all(-8=10) ->
##   streets.stop_passerby(-2=8) -> followed.turn_and_face(-7=1) ->
##   inn.go_upstairs(+0=1) -> room7.read_all(-8 would give -7, clamps to 0)
##   -- SAN hits exactly 0 on this 13th choice, forcing madness_onset over
##   read_all's own declared goto (ev_streets) -- -> madness_onset.
##   walk_back_eyes_open -> mad_streets.go_read_notices ->
##   mad_notices.take_bucket -> ending "ending_madness". HP is untouched by
##   every choice on this route (stays 70 throughout), so forced_death can
##   never preempt forced_madness here — the priority-tiebreak scenario is
##   already covered by event_state_tests.gd's unit tests; this route's job
##   is proving the forced-madness EDGE itself is reachable in the real
##   25-event graph, not re-testing the tiebreak.
const MADNESS_FORCED_WALKTHROUGH: Array = [
	["ev_dock", "follow_paste"],
	["ev_streets", "stop_passerby"],
	["ev_followed", "turn_and_face"],
	["ev_inn", "press_pause"],
	["ev_room7", "read_all"],
	["ev_streets", "stop_passerby"],
	["ev_followed", "turn_and_face"],
	["ev_inn", "go_upstairs"],
	["ev_room7", "read_all"],
	["ev_streets", "stop_passerby"],
	["ev_followed", "turn_and_face"],
	["ev_inn", "go_upstairs"],
	["ev_room7", "read_all"],
	["ev_madness_onset", "walk_back_eyes_open"],
	["ev_mad_streets", "go_read_notices"],
	["ev_mad_notices", "take_bucket"],
]

## Step 13 (ev_room7.read_all, the third and final read_all on the route
## above) is where SAN clamps to 0 and the forced-madness transition fires —
## see MADNESS_FORCED_WALKTHROUGH's doc comment for the full SAN trace.
const MADNESS_FORCED_MID_CHECKS: Array = [
	{"step": 13, "expected_transition": "forced_madness", "expected_event_id": "ev_madness_onset"},
]

const ART_DIR := "res://assets/art/events/"


func run(check: Callable) -> void:
	var result := _explore()
	check.call(
		not result.get("capped", true),
		"reachability: capped BFS (budget %d states) finishes without hitting its cap while proving the facts below (states explored: %d)" % [STATE_CAP, result.get("explored", 0)]
	)
	check.call(
		result.get("reached_endings", {}).has("ending_calm"),
		"reachability: default start (ev_dock, HP70/SAN50) can end the run at 'ending_calm' within the capped BFS"
	)
	var ending_calm_depth: int = result.get("reached_endings", {}).get("ending_calm", -1)
	check.call(
		ending_calm_depth == MIN_STEPS_TO_ENDING_CALM,
		"reachability: shortest path to 'ending_calm' is exactly %d choices (got %d) — measured via an offline BFS mirror, pinned here so a content edit that shortens or lengthens it is caught" % [MIN_STEPS_TO_ENDING_CALM, ending_calm_depth]
	)
	check.call(
		result.get("insight_visible", false),
		"reachability: at least one san_max-gated ('insight') choice becomes visible at some state within the capped BFS"
	)

	_run_walkthrough(check, "ending_death", DEATH_WALKTHROUGH, "forced_death")
	_run_walkthrough(check, "ending_madness", MADNESS_WALKTHROUGH, "ending")
	_run_walkthrough(check, "ending_madness", MADNESS_FORCED_WALKTHROUGH, "ending", MADNESS_FORCED_MID_CHECKS)

	_check_art_assets(check)


# ---------------------------------------------------------------------------
# Scripted walkthroughs (see header note 2)
# ---------------------------------------------------------------------------

func _choice_index(event: Dictionary, choice_id: String) -> int:
	var choices: Array = event.get("choices", [])
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == choice_id:
			return i
	return -1


## Replays `steps` (an Array of [expected_event_id, choice_id] pairs) from a
## fresh default-start EventState through the real seam (current_event() ->
## choose()), asserting at each hop that the run is actually at the
## expected event (a content edit that reroutes any goto along this path
## would fail loudly here rather than silently choosing the wrong index)
## and that the target choice is enabled. Asserts the run ends at
## `expected_ending` via `expected_transition` ("forced_death"/"ending").
##
## `mid_checks` (P3 content fix round F1): optional Array of Dictionaries
## {"step": int (1-based index into `steps`), "expected_transition": String,
## "expected_event_id": String (optional)} asserting the applied.transition
## (and, if given, the resulting current_event().id) immediately after that
## specific step — for routes where a MID-route transition matters and isn't
## already covered by the final-step check below, e.g. proving a forced
## transition fires partway through a longer route rather than just at the
## end (see MADNESS_FORCED_WALKTHROUGH's step 13).
func _run_walkthrough(check: Callable, expected_ending: String, steps: Array, expected_transition: String, mid_checks: Array = []) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var state := EventState.new()
	var setup_errors: Array = state.setup_run(rng)
	check.call(setup_errors.is_empty(), "walkthrough (%s) setup: default setup_run() succeeds (got errors: %s)" % [expected_ending, str(setup_errors)])

	var last_result: Dictionary = {}
	for i in range(steps.size()):
		var step: Array = steps[i]
		var expected_event_id: String = step[0]
		var choice_id: String = step[1]

		var event := state.current_event()
		var actual_event_id := String(event.get("id", ""))
		if actual_event_id != expected_event_id:
			check.call(false, "walkthrough (%s): expected to be at '%s' but current_event() is '%s' — scripted route no longer matches the real graph" % [expected_ending, expected_event_id, actual_event_id])
			return

		var index := _choice_index(event, choice_id)
		if index == -1:
			check.call(false, "walkthrough (%s): event '%s' has no choice '%s' anymore" % [expected_ending, expected_event_id, choice_id])
			return

		var choice: Dictionary = (event.get("choices", []) as Array)[index]
		if not bool(choice.get("enabled", false)):
			check.call(false, "walkthrough (%s): choice '%s.%s' is not enabled at this point in the scripted route (locked_reason: %s)" % [expected_ending, expected_event_id, choice_id, String(choice.get("locked_reason", ""))])
			return

		last_result = state.choose(index)
		if not bool(last_result.get("ok", false)):
			check.call(false, "walkthrough (%s): choose() on '%s.%s' was rejected (reason: %s)" % [expected_ending, expected_event_id, choice_id, String(last_result.get("reason", ""))])
			return

		for mid in mid_checks:
			var mid_dict: Dictionary = mid
			if int(mid_dict.get("step", -1)) != i + 1:
				continue
			var mid_transition := String(last_result.get("applied", {}).get("transition", ""))
			var expected_mid_transition := String(mid_dict.get("expected_transition", ""))
			check.call(mid_transition == expected_mid_transition, "walkthrough (%s): step %d's (%s.%s) applied.transition is '%s' (got '%s')" % [expected_ending, i + 1, expected_event_id, choice_id, expected_mid_transition, mid_transition])
			if mid_dict.has("expected_event_id"):
				var mid_event_id := String(state.current_event().get("id", ""))
				var expected_mid_event_id := String(mid_dict["expected_event_id"])
				check.call(mid_event_id == expected_mid_event_id, "walkthrough (%s): after step %d, current_event().id is '%s' (got '%s')" % [expected_ending, i + 1, expected_mid_event_id, mid_event_id])

	check.call(state.outcome() == expected_ending, "walkthrough (%s): scripted route reaches outcome() == '%s' (got '%s')" % [expected_ending, expected_ending, state.outcome()])
	var actual_transition := String(last_result.get("applied", {}).get("transition", ""))
	check.call(actual_transition == expected_transition, "walkthrough (%s): final step's applied.transition is '%s' (got '%s')" % [expected_ending, expected_transition, actual_transition])


# ---------------------------------------------------------------------------
# Art asset existence guard
# ---------------------------------------------------------------------------

func _check_art_assets(check: Callable) -> void:
	# Untyped on purpose — see run_tests.gd's _event_db field comment and
	# event_state_tests.gd's _test_gate_priority_order_... for why a static
	# type can't be inferred for the EventDB singleton fetched this way.
	var db = Engine.get_main_loop().root.get_node_or_null("EventDB")
	if db == null:
		check.call(false, "reachability: EventDB autoload not found for the art-asset existence check")
		return
	# all_events().size() == 25 is already asserted by run_tests.gd's own
	# _test_all_events_composition() — not duplicated here (see P3 content
	# fix round F5); this function only needs the count as a loop-completion
	# anchor for the art check below (`checked == 25`).
	var all_events: Array = db.all_events()
	var checked := 0
	for event in all_events:
		var art := String((event as Dictionary).get("art", ""))
		if art == "":
			continue
		checked += 1
		var path := ART_DIR + art + ".png"
		check.call(ResourceLoader.exists(path), "reachability: event '%s' art path resolves to a real resource (%s)" % [String((event as Dictionary).get("id", "")), path])
	check.call(checked == 25, "reachability: all 25 events declare a non-empty art field (checked %d)" % checked)


# ---------------------------------------------------------------------------
# Capped exhaustive BFS (see header note 1)
# ---------------------------------------------------------------------------

func _clone(state: EventState) -> EventState:
	var clone := EventState.new()
	clone._rng = state._rng
	clone._hp = state._hp
	clone._max_hp = state._max_hp
	clone._san = state._san
	clone._max_san = state._max_san
	clone._items = state._items.duplicate()
	clone._flags = state._flags.duplicate()
	clone._current_event_id = state._current_event_id
	clone._outcome = state._outcome
	clone._encounter_count = state._encounter_count
	# P2b fields — this file's _explore() only ever starts from a no-config
	# setup_run() (both default to false/0, matching EventState.new()'s own
	# declared defaults), so omitting these was a silent no-op today, not a
	# live bug. Copied anyway to close the trap: _clone() forking a
	# differently-configured state in the future (e.g. if a walkthrough ever
	# reused this helper) would otherwise silently explore the wrong graph
	# (insight_always's san_max-hiding lift, or foresight_charges' peek()
	# budget, both dropped on every branch) with no error to catch it.
	clone._insight_always = state._insight_always
	clone._foresight_charges = state._foresight_charges
	return clone


## encounter_count is deliberately excluded from the key: it never affects
## future gating/effects, so folding it in would make the memoization
## useless (every state would look "new" forever along a looping choice).
## Depth (steps taken to reach a state) is tracked separately in _explore()
## precisely because it must NOT be part of identity here.
func _state_key(state: EventState) -> String:
	var items: Array = state._items.duplicate()
	items.sort()
	var flags: Array = state._flags.keys()
	flags.sort()
	return "%s|%d|%d|%s|%s|%s" % [
		state._current_event_id, state._hp, state._san,
		",".join(items), ",".join(flags), state._outcome,
	]


func _explore() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var start := EventState.new()
	var setup_errors: Array = start.setup_run(rng)
	if not setup_errors.is_empty():
		push_error("reachability: default setup_run() failed unexpectedly: %s" % str(setup_errors))
		return {"explored": 0, "reached_endings": {}, "insight_visible": false, "capped": true}

	var reached_endings: Dictionary = {}  # ending id -> shortest depth (in choices)
	var insight_visible := false

	var queue: Array = [start]
	var start_key := _state_key(start)
	var visited: Dictionary = {start_key: true}
	var depths: Dictionary = {start_key: 0}
	var head := 0
	var capped := false

	while head < queue.size():
		# Early exit once both facts this bounded search exists to prove are
		# established (see header note 1) — the reachable state space keeps
		# growing combinatorially well past this point (offline measurement:
		# a quarter million-plus states before 'ending_death'/'ending_madness'
		# turn up, which this file deliberately does NOT wait for — see
		# DEATH_WALKTHROUGH/MADNESS_WALKTHROUGH instead), so continuing to
		# explore after these two are proven would only race the cap for no
		# benefit. STATE_CAP stays meaningful as a genuine failure signal: if
		# a future content edit makes either fact require more exploration
		# than the budget allows, `capped` still comes back true.
		if reached_endings.has("ending_calm") and insight_visible:
			break
		if visited.size() > STATE_CAP:
			capped = true
			break

		var state: EventState = queue[head]
		head += 1
		var depth: int = depths[_state_key(state)]

		if state.outcome() != "":
			if not reached_endings.has(state.outcome()) or depth < reached_endings[state.outcome()]:
				reached_endings[state.outcome()] = depth
			continue

		var event: Dictionary = state.current_event()
		var choices: Array = event.get("choices", [])
		for i in range(choices.size()):
			var choice: Dictionary = choices[i]
			if (choice.get("requires", {}) as Dictionary).has("san_max") and bool(choice.get("visible", false)):
				insight_visible = true

			if not bool(choice.get("enabled", false)):
				continue

			var branch := _clone(state)
			var result: Dictionary = branch.choose(i)
			if not result.get("ok", false):
				continue

			var key := _state_key(branch)
			if visited.has(key):
				continue
			visited[key] = true
			depths[key] = depth + 1
			queue.append(branch)

	return {
		"explored": visited.size(),
		"reached_endings": reached_endings,
		"insight_visible": insight_visible,
		"capped": capped,
	}
