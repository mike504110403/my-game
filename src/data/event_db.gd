extends Node
## EventDB — data-driven event/ending registry, loaded from JSON on _ready.
## Replaces the pre-pivot card/enemy/relic registry (ADR 0006 pivot away
## from the card-battle skeleton).
##
## Public API (the seam EventState and tests depend on):
##   get_event(id) -> Dictionary       (deep copy; safe to mutate)
##   get_ending(id) -> Dictionary      (deep copy; safe to mutate)
##   all_events() -> Array             (deep copies, file order; safe to mutate)
##   all_endings() -> Array            (deep copies, file order; safe to mutate)
##   validate_data() -> Array[String]        (schema + required-ids only; safe
##                                            to call against an exported
##                                            build — see its own doc comment)
##   validate_translations() -> Array[String] (dev-time only: strings.csv vs.
##                                             compiled .translation)
##   validate() -> Array[String]       (validate_data() + validate_translations();
##                                      kept for tests/dev tooling that want
##                                      "is everything legal" in one call)
##   reload() -> void                  (clears cache, re-reads from disk)
##
## Everything else (JSON loading, schema checks, translation completeness
## checks) is an implementation detail hidden behind this API.
##
## Schema (frozen — see .claude/briefs/p1-event-engine.md):
##   event:  {id, art(optional, may be ""), text_key, choices:[choice]}
##   choice: {id, text_key, requires?, effects}
##     requires keys (all optional): san_min/san_max(int), item/flag/not_flag(str)
##     effects keys: hp/san(int, +/-), add_item/remove_item/set_flag(str),
##                   goto(event id) XOR ending(ending id) — exactly one required
##   ending: {id, text_key, art?, tone(required, "good"/"bad" — see ALLOWED_TONES)}
##
## Translation completeness note: strings.csv is the source of truth for
## translations, not the compiled .translation resources — see card_db.gd's
## (now-deleted) header comment for the full rationale; the same dual-source
## check (raw CSV vs. compiled TranslationServer) is reused verbatim here.
##
## Content convention: an effects.hp (or .san) value far in excess of
## max_hp/max_san is a deliberate placeholder idiom, not a bug — clamping in
## EventState._apply_effects() turns it into "fully heal" without the
## content author needing to know the numeric cap. See ev_finale.rest's
## "hp": 999 in data/events.json for the placeholder example P3 may keep or
## replace with an explicit number once real max_hp values are tuned.

const EVENTS_PATH := "res://data/events.json"
const ENDINGS_PATH := "res://data/endings.json"
const STRINGS_CSV_PATH := "res://translations/strings.csv"

const TRANSLATION_LOCALES: Array[String] = ["en", "zh_TW"]

const REQUIRES_INT_KEYS: Array[String] = ["san_min", "san_max"]
const REQUIRES_STR_KEYS: Array[String] = ["item", "flag", "not_flag"]
const REQUIRES_KEYS: Array[String] = ["san_min", "san_max", "item", "flag", "not_flag"]

const EFFECTS_INT_KEYS: Array[String] = ["hp", "san"]
const EFFECTS_STR_KEYS: Array[String] = ["add_item", "remove_item", "set_flag", "goto", "ending"]
const EFFECTS_KEYS: Array[String] = ["hp", "san", "add_item", "remove_item", "set_flag", "goto", "ending"]

## EventState's forced-transition rules (see src/events/event_state.gd) hard-
## code these two ids — validate() flags their absence as a data error same
## as any other malformed schema, since a P3 content edit that accidentally
## drops either one would otherwise only surface as a silent runtime no-op
## (a forced transition to a nonexistent event/ending) instead of a caught
## load-time error.
const REQUIRED_MADNESS_EVENT_ID := "ev_madness_onset"
const REQUIRED_DEATH_ENDING_ID := "ending_death"

## ending.tone whitelist — ending.gd reads this to pick its victory/defeat
## sfx instead of pattern-matching the ending id (see fix brief item T2).
const ALLOWED_TONES: Array[String] = ["good", "bad"]

## Any new tr() key added in a scene script MUST be added here as well, or
## translation validation will silently not cover it (same rule as the old
## registry's
## now-deleted UI_TRANSLATION_KEYS).
const UI_TRANSLATION_KEYS: Array[String] = [
	"ui.main_menu.title",
	"ui.main_menu.start",
	"ui.main_menu.quit",
	"ui.event.hp",
	"ui.event.san",
	"ui.event.items",
	"ui.event.locked_san",
	"ui.event.locked_item",
	"ui.event.locked_flag",
	"ui.event.locked_suffix",
	"ui.ending.back",
]

var _events: Dictionary = {}
var _event_order: Array = []
var _endings: Dictionary = {}
var _ending_order: Array = []
var _load_errors: Array = []
var _loaded := false


func _ready() -> void:
	_load()


func get_event(id: String) -> Dictionary:
	_load()
	var event: Dictionary = _events.get(id, {})
	return event.duplicate(true)


func get_ending(id: String) -> Dictionary:
	_load()
	var ending: Dictionary = _endings.get(id, {})
	return ending.duplicate(true)


func all_events() -> Array:
	_load()
	var out: Array = []
	for id in _event_order:
		out.append((_events[id] as Dictionary).duplicate(true))
	return out


func all_endings() -> Array:
	_load()
	var out: Array = []
	for id in _ending_order:
		out.append((_endings[id] as Dictionary).duplicate(true))
	return out


## Clears all cached state and re-reads events.json / endings.json from disk.
func reload() -> void:
	_loaded = false
	_events.clear()
	_event_order.clear()
	_endings.clear()
	_ending_order.clear()
	_load_errors.clear()
	_load()


## Validates event/ending schema + required-ids only — every check here
## reads only events.json/endings.json (already loaded into memory by
## _load()), never the filesystem again. That distinction is load-bearing:
## this is the check main_menu.gd's start-gate calls (see fix brief item
## T1), and it must return the same empty result in a real exported build
## as it does from the source tree. validate_translations() cannot make
## that promise — see its doc comment — so it is deliberately excluded
## here. Includes any load-time errors (malformed entries dropped while
## reading events.json/endings.json — nothing is silently discarded).
## Returns an array of human-readable error strings; empty == legal.
func validate_data() -> Array:
	_load()
	var errors: Array = []
	errors.append_array(_load_errors)
	_validate_events(errors)
	_validate_endings(errors)
	_validate_required_ids(errors)
	return errors


## Validates translation completeness: translations/strings.csv (the source
## of truth for translations) against the compiled .en/.zh_TW.translation
## resources. Dev-time only — strings.csv is an *import source* file (the
## same relationship a .png has to its .import sidecar) and is never
## included in an exported .pck, only its compiled .translation outputs
## are. Calling this against a real exported build reports every key as
## "missing" (the CSV read fails outright), which is exactly the P1
## fix-round BLOCKER this split exists to prevent from reaching
## main_menu.gd's start-gate — see validate_data()'s doc comment and
## tools/export_smoke.gd. Returns an array of human-readable error
## strings; empty == legal.
func validate_translations() -> Array:
	_load()
	var errors: Array = []
	_validate_translations(errors)
	return errors


## Union of validate_data() and validate_translations() for callers that
## want "is everything legal" in one call (tests, dev tooling). Production
## code should reach for validate_data() specifically — see its doc
## comment for why main_menu.gd's start-gate must never depend on this
## wider check.
func validate() -> Array:
	var errors: Array = validate_data()
	errors.append_array(validate_translations())
	return errors


# ---------------------------------------------------------------------------
# Internal: loading
# ---------------------------------------------------------------------------

func _load() -> void:
	if _loaded:
		return
	_events.clear()
	_event_order.clear()
	_endings.clear()
	_ending_order.clear()
	_load_errors.clear()

	var raw_events: Array = _load_json_array(EVENTS_PATH, "events")
	for i in range(raw_events.size()):
		var where := "events[%d]" % i
		var entry: Variant = raw_events[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var event: Dictionary = entry
		var id: String = String(event.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _reject_duplicate_id(_events, id, where):
			continue
		_normalize_event_numbers(event)
		_events[id] = event
		_event_order.append(id)

	var raw_endings: Array = _load_json_array(ENDINGS_PATH, "endings")
	for i in range(raw_endings.size()):
		var where := "endings[%d]" % i
		var entry: Variant = raw_endings[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var ending: Dictionary = entry
		var id: String = String(ending.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _reject_duplicate_id(_endings, id, where):
			continue
		_endings[id] = ending
		_ending_order.append(id)

	_loaded = true


func _reject_duplicate_id(container: Dictionary, id: String, where: String) -> bool:
	if container.has(id):
		_load_errors.append("%s: duplicate id '%s', dropped" % [where, id])
		return true
	return false


func _load_json_array(path: String, label: String) -> Array:
	if not FileAccess.file_exists(path):
		_load_errors.append("%s: file not found at %s" % [label, path])
		return []

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_load_errors.append("%s: failed to open %s (error %d)" % [label, path, FileAccess.get_open_error()])
		return []

	var text := f.get_as_text()
	var json := JSON.new()
	var parse_err: Error = json.parse(text)
	if parse_err != OK:
		_load_errors.append("%s: JSON syntax error in %s at line %d: %s" % [label, path, json.get_error_line(), json.get_error_message()])
		return []

	var data: Variant = json.data
	if not (data is Array):
		_load_errors.append("%s: root of %s must be a JSON array (got %s)" % [label, path, type_string(typeof(data))])
		return []

	return data


## Leaves genuinely fractional values untouched (so validate() can still flag
## them) but promotes clean integer-valued floats (as produced by JSON.parse,
## which has no distinct int type) into real GDScript ints.
static func _normalize_int(v: Variant) -> Variant:
	if _is_int_value(v):
		return int(v)
	return v


static func _is_int_value(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return floor(v) == v
	return false


func _normalize_event_numbers(event: Dictionary) -> void:
	var choices: Variant = event.get("choices", null)
	if not (choices is Array):
		return
	for choice in choices:
		if not (choice is Dictionary):
			continue
		var requires: Variant = (choice as Dictionary).get("requires", null)
		if requires is Dictionary:
			for key in REQUIRES_INT_KEYS:
				if (requires as Dictionary).has(key):
					(requires as Dictionary)[key] = _normalize_int((requires as Dictionary)[key])
		var effects: Variant = (choice as Dictionary).get("effects", null)
		if effects is Dictionary:
			for key in EFFECTS_INT_KEYS:
				if (effects as Dictionary).has(key):
					(effects as Dictionary)[key] = _normalize_int((effects as Dictionary)[key])


# ---------------------------------------------------------------------------
# Internal: structural validation
# ---------------------------------------------------------------------------

func _validate_events(errors: Array) -> void:
	if _event_order.is_empty():
		errors.append("events: no events loaded from %s" % EVENTS_PATH)
		return

	for id in _event_order:
		var event: Dictionary = _events[id]
		var where := "event '%s'" % id

		if String(event.get("text_key", "")) == "":
			errors.append("%s: missing text_key" % where)

		var choices: Variant = event.get("choices", null)
		if not (choices is Array) or (choices as Array).is_empty():
			errors.append("%s: choices must be a non-empty array" % where)
			continue

		var seen_choice_ids: Dictionary = {}
		for i in range(choices.size()):
			_validate_choice(errors, where, i, choices[i], seen_choice_ids)


func _validate_choice(errors: Array, event_where: String, index: int, choice: Variant, seen_choice_ids: Dictionary) -> void:
	var where := "%s choices[%d]" % [event_where, index]
	if not (choice is Dictionary):
		errors.append("%s: not a dictionary" % where)
		return
	var choice_dict: Dictionary = choice

	var choice_id: String = String(choice_dict.get("id", ""))
	if choice_id == "":
		errors.append("%s: missing or empty id" % where)
	elif seen_choice_ids.has(choice_id):
		errors.append("%s: duplicate choice id '%s' within this event" % [where, choice_id])
	else:
		seen_choice_ids[choice_id] = true

	if String(choice_dict.get("text_key", "")) == "":
		errors.append("%s: missing text_key" % where)

	_validate_requires(errors, where, choice_dict.get("requires", {}))
	_validate_effects(errors, where, choice_dict.get("effects", {}))


func _validate_requires(errors: Array, where: String, requires: Variant) -> void:
	if requires == null:
		return
	if not (requires is Dictionary):
		errors.append("%s requires: must be a dictionary" % where)
		return
	var requires_dict: Dictionary = requires
	for key in requires_dict.keys():
		var key_str := String(key)
		if not REQUIRES_KEYS.has(key_str):
			errors.append("%s requires: unknown key '%s'" % [where, key_str])
			continue
		if REQUIRES_INT_KEYS.has(key_str) and not _is_int_value(requires_dict[key]):
			errors.append("%s requires: '%s' must be an integer value (got %s)" % [where, key_str, str(requires_dict[key])])
		if REQUIRES_STR_KEYS.has(key_str) and String(requires_dict[key]) == "":
			errors.append("%s requires: '%s' must be a non-empty string" % [where, key_str])


## goto/ending existence is checked by the caller (validate()'s second pass,
## _validate_required_ids's sibling below) once every event/ending id is
## known — this function only checks shape (whitelist, types, XOR).
func _validate_effects(errors: Array, where: String, effects: Variant) -> void:
	if not (effects is Dictionary) or (effects as Dictionary).is_empty():
		errors.append("%s effects: must be a non-empty dictionary with exactly one of 'goto'/'ending'" % where)
		return
	var effects_dict: Dictionary = effects
	for key in effects_dict.keys():
		var key_str := String(key)
		if not EFFECTS_KEYS.has(key_str):
			errors.append("%s effects: unknown key '%s'" % [where, key_str])
			continue
		if EFFECTS_INT_KEYS.has(key_str) and not _is_int_value(effects_dict[key]):
			errors.append("%s effects: '%s' must be an integer value (got %s)" % [where, key_str, str(effects_dict[key])])
		if EFFECTS_STR_KEYS.has(key_str) and String(effects_dict[key]) == "":
			errors.append("%s effects: '%s' must be a non-empty string" % [where, key_str])

	var has_goto: bool = effects_dict.has("goto")
	var has_ending: bool = effects_dict.has("ending")
	if has_goto and has_ending:
		errors.append("%s effects: 'goto' and 'ending' are mutually exclusive" % where)
	elif not has_goto and not has_ending:
		errors.append("%s effects: exactly one of 'goto'/'ending' is required" % where)


## Second pass over every choice's effects.goto/effects.ending, run only
## after every event/ending id is known (so a goto pointing at an event
## later in file order is never a false positive).
func _validate_transition_targets(errors: Array) -> void:
	for id in _event_order:
		var event: Dictionary = _events[id]
		var where := "event '%s'" % id
		var choices: Variant = event.get("choices", null)
		if not (choices is Array):
			continue
		for i in range(choices.size()):
			var choice: Variant = choices[i]
			if not (choice is Dictionary):
				continue
			var effects: Variant = (choice as Dictionary).get("effects", null)
			if not (effects is Dictionary):
				continue
			var effects_dict: Dictionary = effects
			if effects_dict.has("goto"):
				var target := String(effects_dict["goto"])
				if not _events.has(target):
					errors.append("%s choices[%d] effects: goto target '%s' does not exist" % [where, i, target])
			if effects_dict.has("ending"):
				var ending_target := String(effects_dict["ending"])
				if not _endings.has(ending_target):
					errors.append("%s choices[%d] effects: ending target '%s' does not exist" % [where, i, ending_target])


func _validate_endings(errors: Array) -> void:
	if _ending_order.is_empty():
		errors.append("endings: no endings loaded from %s" % ENDINGS_PATH)
		return
	for id in _ending_order:
		var ending: Dictionary = _endings[id]
		if String(ending.get("text_key", "")) == "":
			errors.append("ending '%s': missing text_key" % id)

		var tone := String(ending.get("tone", ""))
		if tone == "":
			errors.append("ending '%s': missing tone" % id)
		elif not ALLOWED_TONES.has(tone):
			errors.append("ending '%s': tone must be one of %s (got '%s')" % [id, str(ALLOWED_TONES), tone])

	# Transition targets can only be checked once every id above is known.
	_validate_transition_targets(errors)


func _validate_required_ids(errors: Array) -> void:
	if not _events.has(REQUIRED_MADNESS_EVENT_ID):
		errors.append("events: required event '%s' (EventState's forced san==0 transition target) is missing" % REQUIRED_MADNESS_EVENT_ID)
	if not _endings.has(REQUIRED_DEATH_ENDING_ID):
		errors.append("endings: required ending '%s' (EventState's forced hp==0 transition target) is missing" % REQUIRED_DEATH_ENDING_ID)


# ---------------------------------------------------------------------------
# Internal: translation completeness (verbatim strategy from card_db.gd)
# ---------------------------------------------------------------------------

func _validate_translations(errors: Array) -> void:
	var csv_table: Dictionary = _load_csv_table(errors)
	var keys: Dictionary = _collect_translation_keys()

	for key in keys.keys():
		if key == "":
			continue
		var locale_values: Dictionary = {}
		for locale in TRANSLATION_LOCALES:
			var csv_value := ""
			var found := false
			if csv_table.has(key) and (csv_table[key] as Dictionary).has(locale):
				csv_value = String((csv_table[key] as Dictionary)[locale])
				found = csv_value != "" and csv_value != key

			if not found:
				errors.append("translation: key '%s' missing or empty in strings.csv for locale '%s'" % [key, locale])
				continue

			locale_values[locale] = csv_value

			var compiled_value := _resolve_compiled_translation(key, locale)
			if compiled_value != csv_value:
				errors.append("translation: key '%s' locale '%s' — compiled .translation ('%s') is stale vs strings.csv ('%s'); rerun --import" % [key, locale, compiled_value, csv_value])

		_validate_format_specifiers(errors, key, locale_values)


## Compares %d/%s occurrence counts across every locale that has a value for
## `key` (locales missing a value were already flagged above and are simply
## skipped here). Order-insensitive on purpose — a translator may reorder
## placeholders to fit the target language's grammar; only the count per
## specifier needs to match, or a %d that becomes a %s (or vice versa) in
## one locale would silently corrupt String.format()/`%` substitution at
## runtime instead of being caught at validate() time.
func _validate_format_specifiers(errors: Array, key: String, locale_values: Dictionary) -> void:
	if locale_values.size() < 2:
		return
	var reference_locale: String = TRANSLATION_LOCALES[0]
	if not locale_values.has(reference_locale):
		return
	var reference_counts: Dictionary = _format_specifier_counts(String(locale_values[reference_locale]))
	for locale in locale_values.keys():
		if locale == reference_locale:
			continue
		var counts: Dictionary = _format_specifier_counts(String(locale_values[locale]))
		if counts != reference_counts:
			errors.append("translation: key '%s' format specifier mismatch between '%s' (%s) and '%s' (%s)" % [key, reference_locale, str(reference_counts), locale, str(counts)])


## Counts %s/%d occurrences in `text`. Static + pure so it can be unit-tested
## directly without going through the CSV/TranslationServer pipeline.
##
## "%%" (literal percent, per GDScript's/Python-style "%" string formatting)
## is consumed as a pair and never counted as — or allowed to feed into —
## a specifier: without this, "%%d" (a literal "%" followed by a literal
## "d", zero specifiers) would be misread as one %d specifier by naively
## pairing the second "%" with the trailing "d".
static func _format_specifier_counts(text: String) -> Dictionary:
	var counts := {"%s": 0, "%d": 0}
	var i := 0
	while i < text.length():
		if text[i] == "%" and i + 1 < text.length():
			var pair := text.substr(i, 2)
			if pair == "%%":
				i += 2
				continue
			if counts.has(pair):
				counts[pair] += 1
			i += 2
			continue
		i += 1
	return counts


func _collect_translation_keys() -> Dictionary:
	var keys: Dictionary = {}
	for ui_key in UI_TRANSLATION_KEYS:
		keys[ui_key] = true
	for id in _event_order:
		var event: Dictionary = _events[id]
		if event.has("text_key"):
			keys[String(event["text_key"])] = true
		var choices: Variant = event.get("choices", null)
		if choices is Array:
			for choice in choices:
				if choice is Dictionary and (choice as Dictionary).has("text_key"):
					keys[String((choice as Dictionary)["text_key"])] = true
	for id in _ending_order:
		var ending: Dictionary = _endings[id]
		if ending.has("text_key"):
			keys[String(ending["text_key"])] = true
	return keys


func _load_csv_table(errors: Array) -> Dictionary:
	var table: Dictionary = {}

	if not FileAccess.file_exists(STRINGS_CSV_PATH):
		errors.append("translations: %s not found" % STRINGS_CSV_PATH)
		return table

	var f := FileAccess.open(STRINGS_CSV_PATH, FileAccess.READ)
	if f == null:
		errors.append("translations: failed to open %s (error %d)" % [STRINGS_CSV_PATH, FileAccess.get_open_error()])
		return table

	var header: PackedStringArray = f.get_csv_line()
	var locale_columns: Dictionary = {}
	for i in range(header.size()):
		locale_columns[String(header[i])] = i

	for locale in TRANSLATION_LOCALES:
		if not locale_columns.has(locale):
			errors.append("translations: strings.csv missing '%s' column" % locale)

	while not f.eof_reached():
		var row: PackedStringArray = f.get_csv_line()
		if row.size() == 0:
			continue
		var key: String = String(row[0])
		if key == "":
			continue
		var row_data: Dictionary = {}
		for locale in TRANSLATION_LOCALES:
			if locale_columns.has(locale):
				var col: int = locale_columns[locale]
				if col < row.size():
					row_data[locale] = String(row[col])
		table[key] = row_data

	return table


func _resolve_compiled_translation(key: String, locale: String) -> String:
	var translation := TranslationServer.get_translation_object(locale)
	if translation == null:
		return ""
	return String(translation.get_message(StringName(key)))
