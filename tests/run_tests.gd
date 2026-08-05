extends SceneTree
## Headless CLI test entry point.
##
##   godot --headless --path . -s res://tests/run_tests.gd
##
## Prints "ALL TESTS PASSED" and exits 0 on success; otherwise prints the
## failing assertions and exits 1. Only exercises the CardDB public API
## (get_card / get_enemy / all_cards / all_enemies / validate / reload).
##
## No `--import` step is required before this: validate()'s translation
## check reads translations/strings.csv directly off disk.

var _failures: Array[String] = []

# Untyped on purpose: autoload globals are not resolvable as a static
# identifier from a custom -s SceneTree entry script (they only exist as
# global constants once the *normal* main scene compiles). Fetching the
# singleton node by path and calling through a Variant sidesteps that,
# while still exercising the real CardDB autoload instance.
var _card_db


func _initialize() -> void:
	_card_db = root.get_node_or_null("CardDB")
	if _card_db == null:
		print("TESTS FAILED: CardDB autoload not found at /root/CardDB")
		quit(1)
		return

	_test_get_card_returns_known_card()
	_test_get_card_unknown_returns_empty()
	_test_get_enemy_returns_known_enemy()
	_test_get_relic_returns_known_relic()
	_test_get_relic_unknown_returns_empty()
	_test_all_cards_composition()
	_test_all_enemies_composition()
	_test_all_relics_composition()
	_test_effect_shapes()
	_test_get_card_returns_independent_copy()
	_test_all_cards_returns_independent_copies()
	_test_get_enemy_returns_independent_copy()
	_test_all_enemies_returns_independent_copies()
	_test_get_relic_returns_independent_copy()
	_test_all_relics_returns_independent_copies()
	_test_reload_smoke()
	_test_validate_real_data_passes()
	_test_validate_starter_count_rejects_bad_values()

	var battle_tests = load("res://tests/battle_state_tests.gd").new()
	battle_tests.run(Callable(self, "_check"))

	var run_tests = load("res://tests/run_state_tests.gd").new()
	run_tests.run(Callable(self, "_check"))

	var content_fill_tests = load("res://tests/content_fill_tests.gd").new()
	content_fill_tests.run(Callable(self, "_check"))

	var art_wiring_tests = load("res://tests/art_wiring_tests.gd").new()
	art_wiring_tests.run(Callable(self, "_check"))

	var sfx_wiring_tests = load("res://tests/sfx_wiring_tests.gd").new()
	sfx_wiring_tests.run(Callable(self, "_check"))

	var scene_smoke_tests = load("res://tests/scene_smoke_tests.gd").new()
	scene_smoke_tests.run(Callable(self, "_check"))

	var meta_save_store_tests = load("res://tests/meta_save_store_tests.gd").new()
	meta_save_store_tests.run(Callable(self, "_check"))

	var meta_memory_tree_tests = load("res://tests/meta_memory_tree_tests.gd").new()
	meta_memory_tree_tests.run(Callable(self, "_check"))

	var meta_heirloom_vault_tests = load("res://tests/meta_heirloom_vault_tests.gd").new()
	meta_heirloom_vault_tests.run(Callable(self, "_check"))

	var meta_memory_points_tests = load("res://tests/meta_memory_points_tests.gd").new()
	meta_memory_points_tests.run(Callable(self, "_check"))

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
#
# Shape-only on purpose (ST6): these assert the contract (keys present,
# correct GDScript types) rather than specific data content like "strike
# costs exactly 1". Whether the *content* is legal (right enum values,
# integer-valued numbers, translations present) is validate()'s job and is
# covered by _test_validate_real_data_passes() plus the mutation drills.
# ---------------------------------------------------------------------------

func _test_get_card_returns_known_card() -> void:
	var card: Dictionary = _card_db.get_card("strike")
	_check(not card.is_empty(), "get_card('strike') returns non-empty dict")
	_check(card.has("id") and card["id"] is String, "card has string id")
	_check(card.has("type") and card["type"] is String, "card has string type")
	_check(card.has("rarity") and card["rarity"] is String, "card has string rarity")
	_check(card.has("cost") and (card["cost"] is int or card["cost"] is float), "card has numeric cost")
	_check(card.has("effects") and card["effects"] is Array, "card has effects array")


func _test_get_card_unknown_returns_empty() -> void:
	var card: Dictionary = _card_db.get_card("does_not_exist")
	_check(card.is_empty(), "get_card('does_not_exist') returns empty dict")


func _test_get_enemy_returns_known_enemy() -> void:
	var enemy: Dictionary = _card_db.get_enemy("cultist")
	_check(not enemy.is_empty(), "get_enemy('cultist') returns non-empty dict")
	_check(enemy.has("id") and enemy["id"] is String, "enemy has string id")
	_check(enemy.has("max_hp") and (enemy["max_hp"] is int or enemy["max_hp"] is float), "enemy has numeric max_hp")
	_check(enemy.has("intent_pattern") and enemy["intent_pattern"] is Array, "enemy has intent_pattern array")


func _test_get_relic_returns_known_relic() -> void:
	var relic: Dictionary = _card_db.get_relic("blood_amulet")
	_check(not relic.is_empty(), "get_relic('blood_amulet') returns non-empty dict")
	_check(relic.has("id") and relic["id"] is String, "relic has string id")
	_check(relic.has("name_key") and relic["name_key"] is String, "relic has string name_key")
	_check(relic.has("effect") and relic["effect"] is Dictionary, "relic has effect dictionary")


func _test_get_relic_unknown_returns_empty() -> void:
	var relic: Dictionary = _card_db.get_relic("does_not_exist")
	_check(relic.is_empty(), "get_relic('does_not_exist') returns empty dict")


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


func _test_all_relics_composition() -> void:
	var relics: Array = _card_db.all_relics()
	_check(relics.size() == 4, "all_relics().size() == 4 (got %d)" % relics.size())
	for r in relics:
		_check(String(r.get("id", "")) != "", "relic has non-empty id")
		var effect: Dictionary = r.get("effect", {})
		_check(effect.has("op") and effect.has("value"), "relic '%s' effect has op/value keys" % r.get("id", "?"))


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


# ---------------------------------------------------------------------------
# Anti-pollution (ST1): the getters must hand back copies, not references
# into CardDB's internal cache — otherwise one caller mutating its dict
# would corrupt what every other caller (and every future Wave 2 system)
# sees next.
# ---------------------------------------------------------------------------

func _test_get_card_returns_independent_copy() -> void:
	var card: Dictionary = _card_db.get_card("strike")
	var original_effects_count: int = (card.get("effects", []) as Array).size()

	card["cost"] = 999999
	card["effects"] = []
	if card.has("id"):
		card["id"] = "polluted"

	var refetched: Dictionary = _card_db.get_card("strike")
	_check(int(refetched.get("cost", -1)) != 999999, "mutating a get_card() result does not change cost on the next get_card() call")
	_check((refetched.get("effects", []) as Array).size() == original_effects_count, "mutating a get_card() result's effects array does not affect the next get_card() call")
	_check(String(refetched.get("id", "")) == "strike", "mutating a get_card() result's id does not affect the next get_card() call")


func _test_all_cards_returns_independent_copies() -> void:
	var cards: Array = _card_db.all_cards()
	_check(cards.size() > 0, "all_cards() returns at least one card to mutate for the pollution check")
	if cards.size() > 0:
		var first: Dictionary = cards[0]
		first["cost"] = -424242
		var effects: Variant = first.get("effects", null)
		if effects is Array and (effects as Array).size() > 0:
			(effects as Array)[0]["value"] = -424242

	var cards_again: Array = _card_db.all_cards()
	var polluted := false
	for c in cards_again:
		if int(c.get("cost", 0)) == -424242:
			polluted = true
		for e in (c.get("effects", []) as Array):
			if int(e.get("value", 0)) == -424242:
				polluted = true
	_check(not polluted, "mutating an all_cards() result (including nested effects) does not affect the next all_cards() call")


func _test_get_enemy_returns_independent_copy() -> void:
	var enemy: Dictionary = _card_db.get_enemy("cultist")
	var original_intent_count: int = (enemy.get("intent_pattern", []) as Array).size()

	enemy["max_hp"] = 999999
	enemy["intent_pattern"] = []
	if enemy.has("id"):
		enemy["id"] = "polluted"

	var refetched: Dictionary = _card_db.get_enemy("cultist")
	_check(int(refetched.get("max_hp", -1)) != 999999, "mutating a get_enemy() result does not change max_hp on the next get_enemy() call")
	_check((refetched.get("intent_pattern", []) as Array).size() == original_intent_count, "mutating a get_enemy() result's intent_pattern array does not affect the next get_enemy() call")
	_check(String(refetched.get("id", "")) == "cultist", "mutating a get_enemy() result's id does not affect the next get_enemy() call")


func _test_all_enemies_returns_independent_copies() -> void:
	var enemies: Array = _card_db.all_enemies()
	_check(enemies.size() > 0, "all_enemies() returns at least one enemy to mutate for the pollution check")
	if enemies.size() > 0:
		var first: Dictionary = enemies[0]
		first["max_hp"] = -424242
		var pattern: Variant = first.get("intent_pattern", null)
		if pattern is Array and (pattern as Array).size() > 0:
			(pattern as Array)[0]["value"] = -424242

	var enemies_again: Array = _card_db.all_enemies()
	var polluted := false
	for e in enemies_again:
		if int(e.get("max_hp", 0)) == -424242:
			polluted = true
		for step in (e.get("intent_pattern", []) as Array):
			if int(step.get("value", 0)) == -424242:
				polluted = true
	_check(not polluted, "mutating an all_enemies() result (including nested intent_pattern) does not affect the next all_enemies() call")


func _test_get_relic_returns_independent_copy() -> void:
	var relic: Dictionary = _card_db.get_relic("blood_amulet")
	relic["name_key"] = "polluted"
	relic["effect"] = {}

	var refetched: Dictionary = _card_db.get_relic("blood_amulet")
	_check(String(refetched.get("name_key", "")) != "polluted", "mutating a get_relic() result does not change name_key on the next get_relic() call")
	_check(not (refetched.get("effect", {}) as Dictionary).is_empty(), "mutating a get_relic() result's effect dict does not affect the next get_relic() call")


func _test_all_relics_returns_independent_copies() -> void:
	var relics: Array = _card_db.all_relics()
	_check(relics.size() > 0, "all_relics() returns at least one relic to mutate for the pollution check")
	if relics.size() > 0:
		var first: Dictionary = relics[0]
		first["effect"] = {"op": "polluted", "value": -424242}

	var relics_again: Array = _card_db.all_relics()
	var polluted := false
	for r in relics_again:
		if String((r.get("effect", {}) as Dictionary).get("op", "")) == "polluted":
			polluted = true
	_check(not polluted, "mutating an all_relics() result (including nested effect) does not affect the next all_relics() call")


func _test_reload_smoke() -> void:
	# Smoke only: reload() doesn't crash and data still resolves afterwards.
	# The public API has no way to observe whether the cache was actually
	# cleared (getters return deep copies), so cache-clearing is NOT proven here.
	var before: Dictionary = _card_db.get_card("strike")
	_card_db.reload()
	var after: Dictionary = _card_db.get_card("strike")
	_check(not after.is_empty(), "get_card('strike') still resolves after reload()")
	_check(after.get("id") == before.get("id"), "reload() re-derives the same card data for get_card('strike')")


func _test_validate_real_data_passes() -> void:
	# Real assembled path: _card_db.validate() reads the actual
	# res://data/cards.json, res://data/enemies.json and
	# res://translations/strings.csv on disk — no hardcoded fixture
	# stands in for them here. This is what the mutation drills
	# (CSV row deletion, missing id, missing target, non-integer cost)
	# turn red, with no `--import` step required.
	var errors: Array = _card_db.validate()
	if not errors.is_empty():
		for e in errors:
			print("  validate() error: %s" % e)
	_check(errors.is_empty(), "_card_db.validate() returns no errors against real data files")


## MAJOR mutation target (brief acceptance criterion 3-ii): deleting
## _validate_card_starter_count()'s int/>=0 checks must turn this test red.
## Calls the private validation helper directly with fixture data (the same
## legitimate white-box pattern battle_state_tests.gd uses for
## _scan_card_statuses) rather than mutating the real cards.json, since
## CardDB.validate() only ever inspects data already loaded from disk.
func _test_validate_starter_count_rejects_bad_values() -> void:
	var negative_errors: Array = []
	_card_db._validate_card_starter_count(negative_errors, "card 'fixture'", {"starter_count": -1})
	_check(not negative_errors.is_empty(), "CardDB starter_count validation flags a negative starter_count (-1)")

	var string_errors: Array = []
	_card_db._validate_card_starter_count(string_errors, "card 'fixture'", {"starter_count": "two"})
	_check(not string_errors.is_empty(), "CardDB starter_count validation flags a non-integer (string) starter_count")

	var valid_errors: Array = []
	_card_db._validate_card_starter_count(valid_errors, "card 'fixture'", {"starter_count": 2})
	_check(valid_errors.is_empty(), "CardDB starter_count validation accepts a valid non-negative integer starter_count")

	var absent_errors: Array = []
	_card_db._validate_card_starter_count(absent_errors, "card 'fixture'", {})
	_check(absent_errors.is_empty(), "CardDB starter_count validation is a no-op when starter_count is absent (defaults to 0)")
