extends Node
## CardDB — data-driven card/enemy/relic registry, loaded from JSON on _ready.
##
## Public API (the seam Wave 2/3 and tests depend on):
##   get_card(id) -> Dictionary        (deep copy; safe to mutate)
##   get_enemy(id) -> Dictionary       (deep copy; safe to mutate)
##   get_relic(id) -> Dictionary       (deep copy; safe to mutate)
##   all_cards() -> Array              (deep copies; safe to mutate)
##   all_enemies() -> Array            (deep copies; safe to mutate)
##   all_relics() -> Array             (deep copies; safe to mutate)
##   validate() -> Array[String]       (empty array == data is legal)
##   reload() -> void                  (clears cache, re-reads from disk)
##
## Everything else (JSON loading, schema checks, translation completeness
## checks) is an implementation detail hidden behind this API.
##
## Translation completeness note: strings.csv is the source of truth for
## translations, not the compiled .translation resources. validate() reads
## strings.csv directly (FileAccess) so a CSV edit is caught immediately by
## `godot --headless --path . -s res://tests/run_tests.gd` with no `--import`
## step in between. It additionally cross-checks the compiled .translation
## (via TranslationServer) against the CSV value and flags a mismatch as a
## stale/out-of-date compiled translation.

const CARDS_PATH := "res://data/cards.json"
const ENEMIES_PATH := "res://data/enemies.json"
const RELICS_PATH := "res://data/relics.json"
const STRINGS_CSV_PATH := "res://translations/strings.csv"

const CARD_TYPES: Array[String] = ["attack", "skill", "power", "madness"]
const CARD_RARITIES: Array[String] = ["common", "uncommon", "rare", "special"]
const EFFECT_OPS: Array[String] = ["damage", "block", "draw", "energy", "san_damage", "heal", "apply_status"]
const EFFECT_TARGETS: Array[String] = ["enemy", "self", "all_enemies"]
const RELIC_EFFECT_OPS: Array[String] = ["max_hp", "start_strength", "san_after_battle", "first_turn_energy"]
const TRANSLATION_LOCALES: Array[String] = ["en", "zh_TW"]

## strings.csv became the sole source of truth for player-visible UI text
## once the scenes stopped hardcoding literals (main_menu.tscn / battle.tscn
## now set text via tr() at runtime). Translation validation must therefore
## cover these keys too, not just card/enemy name_key/desc_key — otherwise
## deleting a UI row from strings.csv goes completely undetected.
## Any new tr() key added in a scene script MUST be added here as well,
## or translation validation will silently not cover it.
const UI_TRANSLATION_KEYS: Array[String] = [
	"ui.main_menu.title",
	"ui.main_menu.start",
	"ui.main_menu.quit",
	"ui.battle.back",
	"ui.battle.hp",
	"ui.battle.san",
	"ui.battle.energy",
	"ui.battle.block",
	"ui.battle.enemy_hp",
	"ui.battle.deck_discard",
	"ui.battle.intent_damage",
	"ui.battle.intent_san",
	"ui.battle.intent_block",
	"ui.battle.intent_buff",
	"ui.battle.intent_unknown",
	"ui.battle.end_turn",
	"ui.battle.victory",
	"ui.battle.defeat",
	"ui.battle.card_button",
	"ui.battle.setup_failed",
	"ui.battle.run_progress",
	"ui.reward.title",
	"ui.reward.skip",
	"ui.reward.relic_granted",
	"ui.settlement.victory",
	"ui.settlement.defeat",
]

var _cards: Dictionary = {}
var _card_order: Array = []
var _enemies: Dictionary = {}
var _enemy_order: Array = []
var _relics: Dictionary = {}
var _relic_order: Array = []
var _load_errors: Array = []
var _loaded := false


func _ready() -> void:
	_load()


func get_card(id: String) -> Dictionary:
	_load()
	var card: Dictionary = _cards.get(id, {})
	return card.duplicate(true)


func get_enemy(id: String) -> Dictionary:
	_load()
	var enemy: Dictionary = _enemies.get(id, {})
	return enemy.duplicate(true)


func all_cards() -> Array:
	_load()
	var out: Array = []
	for id in _card_order:
		var card: Dictionary = _cards[id]
		out.append(card.duplicate(true))
	return out


func all_enemies() -> Array:
	_load()
	var out: Array = []
	for id in _enemy_order:
		var enemy: Dictionary = _enemies[id]
		out.append(enemy.duplicate(true))
	return out


func get_relic(id: String) -> Dictionary:
	_load()
	var relic: Dictionary = _relics.get(id, {})
	return relic.duplicate(true)


func all_relics() -> Array:
	_load()
	var out: Array = []
	for id in _relic_order:
		var relic: Dictionary = _relics[id]
		out.append(relic.duplicate(true))
	return out


## Clears all cached state and re-reads cards.json / enemies.json / relics.json from disk.
func reload() -> void:
	_loaded = false
	_cards.clear()
	_card_order.clear()
	_enemies.clear()
	_enemy_order.clear()
	_relics.clear()
	_relic_order.clear()
	_load_errors.clear()
	_load()


## Validates the loaded card/enemy/relic data plus translation completeness.
## Includes any load-time errors (malformed entries that were dropped while
## reading cards.json / enemies.json / relics.json — nothing is silently
## discarded). Returns an array of human-readable error strings; empty ==
## legal.
func validate() -> Array:
	_load()
	var errors: Array = []
	errors.append_array(_load_errors)
	_validate_cards(errors)
	_validate_enemies(errors)
	_validate_relics(errors)
	_validate_translations(errors)
	return errors


# ---------------------------------------------------------------------------
# Internal: loading
# ---------------------------------------------------------------------------

func _load() -> void:
	if _loaded:
		return
	_cards.clear()
	_card_order.clear()
	_enemies.clear()
	_enemy_order.clear()
	_relics.clear()
	_relic_order.clear()
	_load_errors.clear()

	var raw_cards: Array = _load_json_array(CARDS_PATH, "cards")
	for i in range(raw_cards.size()):
		var where := "cards[%d]" % i
		var entry: Variant = raw_cards[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var card: Dictionary = entry
		var id: String = String(card.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _reject_duplicate_id(_cards, id, where):
			continue
		_normalize_card_numbers(card)
		_cards[id] = card
		_card_order.append(id)

	var raw_enemies: Array = _load_json_array(ENEMIES_PATH, "enemies")
	for i in range(raw_enemies.size()):
		var where := "enemies[%d]" % i
		var entry: Variant = raw_enemies[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var enemy: Dictionary = entry
		var id: String = String(enemy.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _reject_duplicate_id(_enemies, id, where):
			continue
		_normalize_enemy_numbers(enemy)
		_enemies[id] = enemy
		_enemy_order.append(id)

	var raw_relics: Array = _load_json_array(RELICS_PATH, "relics")
	for i in range(raw_relics.size()):
		var where := "relics[%d]" % i
		var entry: Variant = raw_relics[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var relic: Dictionary = entry
		var id: String = String(relic.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _reject_duplicate_id(_relics, id, where):
			continue
		_normalize_relic_numbers(relic)
		_relics[id] = relic
		_relic_order.append(id)

	_loaded = true


## Shared duplicate-id guard for both the card and enemy load loops.
## Returns true (and records a load error with the offending index) when id
## already exists in container — the caller must then skip registering it,
## instead of silently overwriting the first entry with the same id.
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


## Leaves genuinely fractional values untouched (so validate() can still
## flag them) but promotes clean integer-valued floats (as produced by
## JSON.parse, which has no distinct int type) into real GDScript ints.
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


func _normalize_card_numbers(card: Dictionary) -> void:
	if card.has("cost"):
		card["cost"] = _normalize_int(card["cost"])
	if card.has("san_cost"):
		card["san_cost"] = _normalize_int(card["san_cost"])
	if card.has("starter_count"):
		card["starter_count"] = _normalize_int(card["starter_count"])
	var effects: Variant = card.get("effects", null)
	if effects is Array:
		for effect in effects:
			if effect is Dictionary and effect.has("value"):
				effect["value"] = _normalize_int(effect["value"])


func _normalize_enemy_numbers(enemy: Dictionary) -> void:
	if enemy.has("max_hp"):
		enemy["max_hp"] = _normalize_int(enemy["max_hp"])
	var pattern: Variant = enemy.get("intent_pattern", null)
	if pattern is Array:
		for intent in pattern:
			if intent is Dictionary and intent.has("value"):
				intent["value"] = _normalize_int(intent["value"])


func _normalize_relic_numbers(relic: Dictionary) -> void:
	var effect: Variant = relic.get("effect", null)
	if effect is Dictionary and (effect as Dictionary).has("value"):
		(effect as Dictionary)["value"] = _normalize_int((effect as Dictionary)["value"])


# ---------------------------------------------------------------------------
# Internal: structural validation
# ---------------------------------------------------------------------------

func _validate_cards(errors: Array) -> void:
	if _card_order.is_empty():
		errors.append("cards: no cards loaded from %s" % CARDS_PATH)
		return

	for id in _card_order:
		var card: Dictionary = _cards[id]
		var where := "card '%s'" % id

		if String(card.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)
		if String(card.get("desc_key", "")) == "":
			errors.append("%s: missing desc_key" % where)

		if not _is_int_value(card.get("cost")):
			errors.append("%s: cost must be an integer value (got %s)" % [where, str(card.get("cost"))])

		var type: String = String(card.get("type", ""))
		if not CARD_TYPES.has(type):
			errors.append("%s: invalid type '%s'" % [where, type])

		var rarity: String = String(card.get("rarity", ""))
		if not CARD_RARITIES.has(rarity):
			errors.append("%s: invalid rarity '%s'" % [where, rarity])

		var san_cost: Variant = card.get("san_cost", 0)
		if not _is_int_value(san_cost):
			errors.append("%s: san_cost must be an integer value (got %s)" % [where, str(san_cost)])

		_validate_card_starter_count(errors, where, card)

		var effects: Variant = card.get("effects", null)
		if not (effects is Array) or effects.is_empty():
			errors.append("%s: effects must be a non-empty array" % where)
		else:
			for i in range(effects.size()):
				_validate_card_effect(errors, where, i, effects[i])


## Optional starter_count (Wave 4a): how many copies of this card go into a
## fresh run's starting deck (RunState.setup_run()). Absent means 0 — most
## cards are not starters. When present it must be an integer >= 0; a
## fractional, negative, or non-numeric value is a data error same as any
## other malformed schema field, not a silent fallback to 0.
func _validate_card_starter_count(errors: Array, where: String, card: Dictionary) -> void:
	if not card.has("starter_count"):
		return
	var starter_count: Variant = card.get("starter_count")
	if not _is_int_value(starter_count):
		errors.append("%s: starter_count must be an integer value (got %s)" % [where, str(starter_count)])
		return
	if int(starter_count) < 0:
		errors.append("%s: starter_count must be >= 0 (got %s)" % [where, str(starter_count)])


## Card effects always require a target (unlike enemy intent steps, which
## have no target field at all per schema) — a missing key is itself an
## error, not just an invalid value.
func _validate_card_effect(errors: Array, where: String, index: int, effect: Variant) -> void:
	var effect_where := "%s effects[%d]" % [where, index]
	if not (effect is Dictionary):
		errors.append("%s: not a dictionary" % effect_where)
		return

	var op: String = String(effect.get("op", ""))
	if not EFFECT_OPS.has(op):
		errors.append("%s: invalid op '%s'" % [effect_where, op])

	if not _is_int_value(effect.get("value")):
		errors.append("%s: value must be an integer value (got %s)" % [effect_where, str(effect.get("value"))])

	if not effect.has("target"):
		errors.append("%s: missing target" % effect_where)
	else:
		var target: String = String(effect.get("target", ""))
		if not EFFECT_TARGETS.has(target):
			errors.append("%s: invalid target '%s'" % [effect_where, target])


func _validate_enemies(errors: Array) -> void:
	if _enemy_order.is_empty():
		errors.append("enemies: no enemies loaded from %s" % ENEMIES_PATH)
		return

	for id in _enemy_order:
		var enemy: Dictionary = _enemies[id]
		var where := "enemy '%s'" % id

		if String(enemy.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)

		if not _is_int_value(enemy.get("max_hp")):
			errors.append("%s: max_hp must be an integer value (got %s)" % [where, str(enemy.get("max_hp"))])

		var pattern: Variant = enemy.get("intent_pattern", null)
		if not (pattern is Array) or pattern.is_empty():
			errors.append("%s: intent_pattern must be a non-empty array" % where)
		else:
			for i in range(pattern.size()):
				_validate_intent_step(errors, where, i, pattern[i])


## Enemy intent steps are {op, value} only — no target field per schema.
func _validate_intent_step(errors: Array, where: String, index: int, intent: Variant) -> void:
	var intent_where := "%s intent_pattern[%d]" % [where, index]
	if not (intent is Dictionary):
		errors.append("%s: not a dictionary" % intent_where)
		return

	var op: String = String(intent.get("op", ""))
	if not EFFECT_OPS.has(op):
		errors.append("%s: invalid op '%s'" % [intent_where, op])

	if not _is_int_value(intent.get("value")):
		errors.append("%s: value must be an integer value (got %s)" % [intent_where, str(intent.get("value"))])


func _validate_relics(errors: Array) -> void:
	if _relic_order.is_empty():
		errors.append("relics: no relics loaded from %s" % RELICS_PATH)
		return

	for id in _relic_order:
		var relic: Dictionary = _relics[id]
		var where := "relic '%s'" % id

		if String(relic.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)
		if String(relic.get("desc_key", "")) == "":
			errors.append("%s: missing desc_key" % where)

		var effect: Variant = relic.get("effect", null)
		if not (effect is Dictionary):
			errors.append("%s: effect must be a dictionary" % where)
			continue

		var op: String = String((effect as Dictionary).get("op", ""))
		if not RELIC_EFFECT_OPS.has(op):
			errors.append("%s effect: invalid op '%s'" % [where, op])

		if not _is_int_value((effect as Dictionary).get("value")):
			errors.append("%s effect: value must be an integer value (got %s)" % [where, str((effect as Dictionary).get("value"))])


# ---------------------------------------------------------------------------
# Internal: translation completeness
#
# strings.csv is the source of truth. We read it directly with FileAccess
# (not via ResourceLoader / the imported .translation) so a CSV edit is
# caught the moment the test runner starts — no `--import` step required in
# between. The compiled .translation (queried through TranslationServer) is
# only used as a secondary cross-check to catch a *stale* compiled resource
# (CSV edited, import not re-run) — a mismatch there is reported as an error
# too, distinct from a key missing from the CSV outright.
# ---------------------------------------------------------------------------

func _validate_translations(errors: Array) -> void:
	# Always read the CSV first (even if there happen to be no keys to check
	# yet) so a broken/missing strings.csv is never masked by an early
	# return — a vacuously-true "no keys, nothing to check" path must not
	# also swallow "the CSV itself is unreadable".
	var csv_table: Dictionary = _load_csv_table(errors)

	# _collect_translation_keys() always contains UI_TRANSLATION_KEYS, so the
	# key set is never empty — no early return needed here.
	var keys: Dictionary = _collect_translation_keys()

	for key in keys.keys():
		if key == "":
			continue
		for locale in TRANSLATION_LOCALES:
			var csv_value := ""
			var found := false
			if csv_table.has(key) and (csv_table[key] as Dictionary).has(locale):
				csv_value = String((csv_table[key] as Dictionary)[locale])
				found = csv_value != "" and csv_value != key

			if not found:
				errors.append("translation: key '%s' missing or empty in strings.csv for locale '%s'" % [key, locale])
				continue

			var compiled_value := _resolve_compiled_translation(key, locale)
			if compiled_value != csv_value:
				errors.append("translation: key '%s' locale '%s' — compiled .translation ('%s') is stale vs strings.csv ('%s'); rerun --import" % [key, locale, compiled_value, csv_value])


func _collect_translation_keys() -> Dictionary:
	var keys: Dictionary = {}
	for ui_key in UI_TRANSLATION_KEYS:
		keys[ui_key] = true
	for id in _card_order:
		var card: Dictionary = _cards[id]
		if card.has("name_key"):
			keys[String(card["name_key"])] = true
		if card.has("desc_key"):
			keys[String(card["desc_key"])] = true
	for id in _enemy_order:
		var enemy: Dictionary = _enemies[id]
		if enemy.has("name_key"):
			keys[String(enemy["name_key"])] = true
	for id in _relic_order:
		var relic: Dictionary = _relics[id]
		if relic.has("name_key"):
			keys[String(relic["name_key"])] = true
		if relic.has("desc_key"):
			keys[String(relic["desc_key"])] = true
	return keys


## Reads translations/strings.csv straight off disk via FileAccess.get_csv_line
## (handles quoted commas correctly). Returns { key: { locale: value } }.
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
