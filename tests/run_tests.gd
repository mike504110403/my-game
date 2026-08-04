extends SceneTree
## Headless CLI test entry point.
##
##   godot --headless --path . -s res://tests/run_tests.gd
##
## Prints "ALL TESTS PASSED" and exits 0 on success; otherwise prints the
## failing assertions and exits 1. Only exercises the CardDB public API
## (get_card / get_enemy / all_cards / all_enemies / validate).

var _failures: Array[String] = []

# Untyped on purpose: autoload globals are not resolvable as a static
# identifier from a custom -s SceneTree entry script (they only exist as
# global constants once the *normal* main scene compiles). Fetching the
# singleton node by path and calling through a Variant sidesteps that,
# while still exercising the real CardDB autoload instance.
var _card_db


func _initialize() -> void:
	_card_db = root.get_node("CardDB")
	_test_get_card_returns_known_card()
	_test_get_card_unknown_returns_empty()
	_test_get_enemy_returns_known_enemy()
	_test_all_cards_composition()
	_test_all_enemies_composition()
	_test_effect_shapes()
	_test_validate_real_data_passes()

	if _failures.is_empty():
		print("ALL TESTS PASSED")
		quit(0)
	else:
		print("--- FAILURES (%d) ---" % _failures.size())
		for f in _failures:
			print(" - %s" % f)
		print("TESTS FAILED")
		quit(1)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: %s" % message)
	else:
		_failures.append(message)


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

func _test_get_card_returns_known_card() -> void:
	var card: Dictionary = _card_db.get_card("strike")
	_check(not card.is_empty(), "get_card('strike') returns non-empty dict")
	_check(card.get("type") == "attack", "get_card('strike').type == 'attack'")
	_check(card.get("cost") == 1, "get_card('strike').cost == 1")


func _test_get_card_unknown_returns_empty() -> void:
	var card: Dictionary = _card_db.get_card("does_not_exist")
	_check(card.is_empty(), "get_card('does_not_exist') returns empty dict")


func _test_get_enemy_returns_known_enemy() -> void:
	var enemy: Dictionary = _card_db.get_enemy("cultist")
	_check(not enemy.is_empty(), "get_enemy('cultist') returns non-empty dict")
	_check(int(enemy.get("max_hp", 0)) > 0, "get_enemy('cultist').max_hp > 0")


func _test_all_cards_composition() -> void:
	var cards: Array = _card_db.all_cards()
	_check(cards.size() >= 12, "all_cards().size() >= 12 (got %d)" % cards.size())

	var counts := {"attack": 0, "skill": 0, "power": 0, "madness": 0}
	var blasphemous := 0
	for c in cards:
		var t: String = String(c.get("type", ""))
		if counts.has(t):
			counts[t] += 1
		if int(c.get("san_cost", 0)) > 0:
			blasphemous += 1

	_check(counts["attack"] >= 3, "attack cards >= 3 (got %d)" % counts["attack"])
	_check(counts["skill"] >= 3, "skill cards >= 3 (got %d)" % counts["skill"])
	_check(counts["power"] >= 3, "power cards >= 3 (got %d)" % counts["power"])
	_check(counts["madness"] >= 2, "madness cards >= 2 (got %d)" % counts["madness"])
	_check(blasphemous >= 2, "blasphemous (san_cost>0) cards >= 2 (got %d)" % blasphemous)


func _test_all_enemies_composition() -> void:
	var enemies: Array = _card_db.all_enemies()
	_check(enemies.size() >= 3, "all_enemies().size() >= 3 (got %d)" % enemies.size())
	for e in enemies:
		var pattern: Variant = e.get("intent_pattern", [])
		_check(pattern is Array and not pattern.is_empty(), "enemy '%s' has non-empty intent_pattern" % e.get("id", "?"))


func _test_effect_shapes() -> void:
	var card: Dictionary = _card_db.get_card("strike")
	var effects: Array = card.get("effects", [])
	_check(effects.size() > 0, "'strike' has at least one effect")
	if effects.size() > 0:
		var effect: Dictionary = effects[0]
		_check(effect.has("op") and effect.has("value") and effect.has("target"), "'strike' effect has op/value/target keys")

	var enemy: Dictionary = _card_db.get_enemy("deep_one")
	var intents: Array = enemy.get("intent_pattern", [])
	_check(intents.size() > 0, "'deep_one' has at least one intent step")
	if intents.size() > 0:
		var intent: Dictionary = intents[0]
		_check(intent.has("op") and intent.has("value"), "'deep_one' intent step has op/value keys")


func _test_validate_real_data_passes() -> void:
	# Real assembled path: _card_db.validate() reads the actual
	# res://data/cards.json, res://data/enemies.json and
	# res://translations/strings.csv on disk — no hardcoded fixture
	# stands in for them here. This is what the mutation drill
	# (temporarily deleting a strings.csv row) turns red.
	var errors: Array = _card_db.validate()
	if not errors.is_empty():
		for e in errors:
			print("  validate() error: %s" % e)
	_check(errors.is_empty(), "_card_db.validate() returns no errors against real data files")
