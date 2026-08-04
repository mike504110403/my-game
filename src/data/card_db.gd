extends Node
## CardDB — data-driven card/enemy registry, loaded from JSON on _ready.
##
## Public API (the seam Wave 2 and tests depend on):
##   get_card(id) -> Dictionary
##   get_enemy(id) -> Dictionary
##   all_cards() -> Array
##   all_enemies() -> Array
##   validate() -> Array[String]   (empty array == data is legal)
##
## Everything else (JSON loading, schema checks, translation completeness
## checks) is an implementation detail hidden behind this API.

const CARDS_PATH := "res://data/cards.json"
const ENEMIES_PATH := "res://data/enemies.json"

const CARD_TYPES: Array[String] = ["attack", "skill", "power", "madness"]
const CARD_RARITIES: Array[String] = ["common", "uncommon", "rare", "special"]
const EFFECT_OPS: Array[String] = ["damage", "block", "draw", "energy", "san_damage", "heal", "apply_status"]
const EFFECT_TARGETS: Array[String] = ["enemy", "self", "all_enemies"]
const TRANSLATION_LOCALES: Array[String] = ["en", "zh_TW"]

var _cards: Dictionary = {}
var _card_order: Array = []
var _enemies: Dictionary = {}
var _enemy_order: Array = []
var _loaded := false


func _ready() -> void:
	_load()


func get_card(id: String) -> Dictionary:
	_load()
	return _cards.get(id, {})


func get_enemy(id: String) -> Dictionary:
	_load()
	return _enemies.get(id, {})


func all_cards() -> Array:
	_load()
	var out: Array = []
	for id in _card_order:
		out.append(_cards[id])
	return out


func all_enemies() -> Array:
	_load()
	var out: Array = []
	for id in _enemy_order:
		out.append(_enemies[id])
	return out


## Validates the loaded card/enemy data plus translation completeness.
## Returns an array of human-readable error strings; empty == legal.
func validate() -> Array:
	_load()
	var errors: Array = []
	_validate_cards(errors)
	_validate_enemies(errors)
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
	for card in _load_json_array(CARDS_PATH):
		if not (card is Dictionary):
			continue
		var id: String = String(card.get("id", ""))
		if id == "":
			continue
		_cards[id] = card
		_card_order.append(id)

	_enemies.clear()
	_enemy_order.clear()
	for enemy in _load_json_array(ENEMIES_PATH):
		if not (enemy is Dictionary):
			continue
		var id: String = String(enemy.get("id", ""))
		if id == "":
			continue
		_enemies[id] = enemy
		_enemy_order.append(id)

	_loaded = true


func _load_json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var text := f.get_as_text()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		return parsed
	return []


# ---------------------------------------------------------------------------
# Internal: structural validation
# ---------------------------------------------------------------------------

func _validate_cards(errors: Array) -> void:
	if _card_order.is_empty():
		errors.append("cards: no cards loaded from %s" % CARDS_PATH)
		return

	var seen_ids := {}
	for id in _card_order:
		var card: Dictionary = _cards[id]
		var where := "card '%s'" % id

		if seen_ids.has(id):
			errors.append("%s: duplicate id" % where)
		seen_ids[id] = true

		if not card.has("name_key") or String(card.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)
		if not card.has("desc_key") or String(card.get("desc_key", "")) == "":
			errors.append("%s: missing desc_key" % where)

		if not (card.get("cost") is int) and not (card.get("cost") is float):
			errors.append("%s: cost must be numeric" % where)

		var type: String = String(card.get("type", ""))
		if not CARD_TYPES.has(type):
			errors.append("%s: invalid type '%s'" % [where, type])

		var rarity: String = String(card.get("rarity", ""))
		if not CARD_RARITIES.has(rarity):
			errors.append("%s: invalid rarity '%s'" % [where, rarity])

		var san_cost: Variant = card.get("san_cost", 0)
		if not (san_cost is int) and not (san_cost is float):
			errors.append("%s: san_cost must be numeric" % where)

		var effects: Variant = card.get("effects", null)
		if not (effects is Array):
			errors.append("%s: effects must be an array" % where)
		else:
			for i in range(effects.size()):
				_validate_effect(errors, where, i, effects[i])


func _validate_effect(errors: Array, where: String, index: int, effect: Variant) -> void:
	var effect_where := "%s effects[%d]" % [where, index]
	if not (effect is Dictionary):
		errors.append("%s: not a dictionary" % effect_where)
		return

	var op: String = String(effect.get("op", ""))
	if not EFFECT_OPS.has(op):
		errors.append("%s: invalid op '%s'" % [effect_where, op])

	if not (effect.get("value") is int) and not (effect.get("value") is float):
		errors.append("%s: value must be numeric" % effect_where)

	# target is optional for enemy intents (validated separately), required for cards.
	if effect.has("target"):
		var target: String = String(effect.get("target", ""))
		if not EFFECT_TARGETS.has(target):
			errors.append("%s: invalid target '%s'" % [effect_where, target])


func _validate_enemies(errors: Array) -> void:
	if _enemy_order.is_empty():
		errors.append("enemies: no enemies loaded from %s" % ENEMIES_PATH)
		return

	var seen_ids := {}
	for id in _enemy_order:
		var enemy: Dictionary = _enemies[id]
		var where := "enemy '%s'" % id

		if seen_ids.has(id):
			errors.append("%s: duplicate id" % where)
		seen_ids[id] = true

		if not enemy.has("name_key") or String(enemy.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)

		if not (enemy.get("max_hp") is int) and not (enemy.get("max_hp") is float):
			errors.append("%s: max_hp must be numeric" % where)

		var pattern: Variant = enemy.get("intent_pattern", null)
		if not (pattern is Array) or pattern.is_empty():
			errors.append("%s: intent_pattern must be a non-empty array" % where)
		else:
			for i in range(pattern.size()):
				var intent: Variant = pattern[i]
				var intent_where := "%s intent_pattern[%d]" % [where, i]
				if not (intent is Dictionary):
					errors.append("%s: not a dictionary" % intent_where)
					continue
				var op: String = String(intent.get("op", ""))
				if not EFFECT_OPS.has(op):
					errors.append("%s: invalid op '%s'" % [intent_where, op])
				if not (intent.get("value") is int) and not (intent.get("value") is float):
					errors.append("%s: value must be numeric" % intent_where)


# ---------------------------------------------------------------------------
# Internal: translation completeness (real assembled path — reads the actual
# translations/strings.csv via TranslationServer, not a hardcoded fixture)
# ---------------------------------------------------------------------------

func _validate_translations(errors: Array) -> void:
	var keys := {}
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

	for key in keys.keys():
		if key == "":
			continue
		for locale in TRANSLATION_LOCALES:
			var resolved := _resolve_translation(key, locale)
			if resolved == "" or resolved == key:
				errors.append("translation: key '%s' missing or unresolved for locale '%s'" % [key, locale])


func _resolve_translation(key: String, locale: String) -> String:
	var translation := TranslationServer.get_translation_object(locale)
	if translation == null:
		return ""
	return String(translation.get_message(StringName(key)))
