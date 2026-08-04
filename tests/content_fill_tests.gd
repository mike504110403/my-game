extends RefCounted
## Wave 4a content sanity tests, run from tests/run_tests.gd (same style as
## battle_state_tests.gd / run_state_tests.gd: each test calls the shared
## `check` Callable).
##
## Covers what the per-op / per-rule tests in battle_state_tests.gd and
## run_state_tests.gd don't: that the *entire* 32-card pool and *entire*
## 9-enemy roster are individually exercisable without crashing (a schema
## mistake in one specific new card/enemy would otherwise only surface much
## later, if at all, since most existing tests only ever touch a handful of
## fixture ids), plus the Wave 4a composition invariants (32/11/10/5/6 card
## counts, blasphemous >= 6, starter deck == 10, madness starter_count == 0).

const BattleState := preload("res://src/battle/battle_state.gd")
const RunState := preload("res://src/run/run_state.gd")


func run(check: Callable) -> void:
	_test_all_cards_playable(check)
	_test_all_enemies_fightable(check)
	_test_card_pool_composition(check)
	_test_starter_deck_totals_ten(check)
	_test_madness_cards_never_have_starter_count(check)
	_test_starter_count_validation_wired_into_validate_cards(check)


func _new_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _find_hand_index(battle, card_id: String) -> int:
	var hand: Array = battle.hand()
	for i in range(hand.size()):
		if String(hand[i].get("id", "")) == card_id:
			return i
	return -1


## Same deck-pull technique as battle_state_tests.gd's _force_hand_to_contain
## (legitimate white-box access — GDScript has no real privacy). Only used
## for cards that are actually in the default deck; madness cards (never in
## the default non-madness deck) are injected straight into hand instead —
## see _test_all_cards_playable below.
func _force_hand_to_contain(battle, card_id: String) -> void:
	if _find_hand_index(battle, card_id) != -1:
		return
	battle._deck.erase(card_id)
	battle._deck.append(card_id)
	if not battle._hand.is_empty():
		var displaced: String = battle._hand.pop_back()
		battle._deck.push_front(displaced)
	battle._draw_cards(1)


# ---------------------------------------------------------------------------
# Full-card-playable: every card in the pool, played in isolation against a
# fresh 'cultist' battle with energy forced high enough to afford any cost.
# ---------------------------------------------------------------------------

func _test_all_cards_playable(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var cards: Array = db.all_cards()
	check.call(cards.size() == 32, "content fill: card pool has exactly 32 cards to exercise (got %d)" % cards.size())

	var seed_value := 100
	for card in cards:
		var card_id := String(card.get("id", ""))
		var battle := BattleState.new()
		var errors: Array = battle.setup("cultist", _new_rng(seed_value))
		seed_value += 1
		if not errors.is_empty():
			check.call(false, "content fill: BattleState.setup() succeeds while testing card '%s' (errors: %s)" % [card_id, str(errors)])
			continue

		if String(card.get("type", "")) == "madness":
			# Madness cards are never in the default non-madness deck — inject
			# directly into hand rather than trying to pull one through the
			# deck.
			battle._hand.push_front(card_id)
		else:
			_force_hand_to_contain(battle, card_id)

		battle._player_energy = 10
		var idx := _find_hand_index(battle, card_id)
		check.call(idx != -1, "content fill: card '%s' is present in hand before playing" % card_id)
		if idx == -1:
			continue

		var result: Dictionary = battle.play_card(idx)
		check.call(result.get("ok", false), "content fill: play_card('%s') returns ok:true (got %s)" % [card_id, str(result)])

		## Fix item 9: ok:true alone doesn't prove every effect on the card
		## actually executed — _execute_player_effect() and _apply_status()
		## both return {"ignored": true, ...} for an unknown op/status instead
		## of failing play_card() outright (see battle_state.gd:402/459), so a
		## typo'd op or status on any of the 32 cards would silently no-op
		## while this loop still reports ok:true. Scanning every returned
		## event for an "ignored" key catches that class of schema drift.
		var events: Array = result.get("events", [])
		var ignored_events: Array = []
		for event in events:
			if (event as Dictionary).has("ignored"):
				ignored_events.append(event)
		check.call(ignored_events.is_empty(), "content fill: play_card('%s')'s events contain no 'ignored' entries (got %s)" % [card_id, str(events)])


# ---------------------------------------------------------------------------
# Full-enemy-fightable: every enemy in the roster, three end_turn() rounds
# with no player action, watching for crashes or out-of-range stats.
# ---------------------------------------------------------------------------

func _test_all_enemies_fightable(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var enemies: Array = db.all_enemies()
	check.call(enemies.size() == 9, "content fill: enemy roster has exactly 9 enemies to exercise (got %d)" % enemies.size())

	var seed_value := 200
	for enemy in enemies:
		var enemy_id := String(enemy.get("id", ""))
		var battle := BattleState.new()
		var errors: Array = battle.setup(enemy_id, _new_rng(seed_value))
		seed_value += 1
		check.call(errors.is_empty(), "content fill: BattleState.setup('%s') succeeds (errors: %s)" % [enemy_id, str(errors)])
		if not errors.is_empty():
			continue

		for i in range(3):
			if battle.outcome() != "ongoing":
				break
			battle.end_turn()

		## Fix item 8: the three `>= 0` assertions this replaced were a fake
		## guard — they only proved BattleState's own hp/san clamps never go
		## negative (true by construction: _absorb_incoming_damage() and
		## _apply_san_damage() both max(0, ...) internally), which holds even
		## if an enemy's intent_pattern dealt zero damage. Every one of the 9
		## rosters' intent_pattern first 3 steps includes at least one
		## "damage" op (checked against data/enemies.json), so 3 unblocked
		## end_turn() rounds must actually cost the player hp — that's what
		## is asserted below instead.
		## Mutation drill (brief acceptance criterion 3-i): zero out any one
		## enemy's intent_pattern values in data/enemies.json — that enemy's
		## assertion(s) below go red (hp/san stay pinned at max).
		check.call(battle.player_hp() < battle.player_max_hp(), "content fill: enemy '%s' — 3 unblocked rounds actually damage the player (hp %d, max %d)" % [enemy_id, battle.player_hp(), battle.player_max_hp()])

		# Derived from data, not hand-maintained: any enemy whose pattern
		# includes san_damage must actually drain SAN. Assumes the san step
		# falls within the first 3 pattern steps (true for all current data).
		var drains_san := false
		for step in (enemy.get("intent_pattern", []) as Array):
			if step is Dictionary and String(step.get("op", "")) == "san_damage":
				drains_san = true
		if drains_san:
			check.call(battle.player_san() < BattleState.PLAYER_MAX_SAN, "content fill: enemy '%s' — 3 unblocked rounds actually drain SAN (san %d, max %d)" % [enemy_id, battle.player_san(), BattleState.PLAYER_MAX_SAN])


# ---------------------------------------------------------------------------
# Composition assertions (Wave 4a acceptance criteria #5).
#
# Dominance ruling (Wave 4a fix round + re-review, 2026-08-05): a
# strict-dominance rescan of the full 32-card pool (same type, cost<=,
# san_cost<=, every effect dimension >=, at least one strictly >, with
# all_enemies treated as equivalent to enemy while battles are single-enemy)
# turned up 5 residual pairs after rite_of_blood/eldritch_pact were brought
# back into their power bands. All 5 are accepted as intentional, not bugs —
# do NOT "fix" them if a future rescan flags them again:
#   - dodge > defend, harpoon_strike > heavy_blow: a common card dominating
#     its starter-deck counterpart is by design — starters exist to be
#     replaced as the run's reward pool offers better options.
#   - strike > cleave, tentacle_lash > cleave: cleave is an AoE card priced
#     for multi-enemy battles that don't exist yet; AoE has no pricing
#     anchor until they do, so it is deliberately weak in single-enemy play
#     rather than distorted to compete there. Revisit when multi-enemy
#     battles ship.
#   - creeping_dread > eldritch_whispers: both are madness (punishment)
#     cards the player can never choose to draw — dominance among cards with
#     no player choice carries no strategic pressure.
# ---------------------------------------------------------------------------

func _test_card_pool_composition(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var cards: Array = db.all_cards()
	check.call(cards.size() == 32, "content fill: total card pool is 32 (got %d)" % cards.size())

	var counts := {"attack": 0, "skill": 0, "power": 0, "madness": 0}
	var blasphemous := 0
	for c in cards:
		var t := String(c.get("type", ""))
		if counts.has(t):
			counts[t] += 1
		if int(c.get("san_cost", 0)) > 0:
			blasphemous += 1

	check.call(counts["attack"] == 11, "content fill: attack card count is 11 (got %d)" % counts["attack"])
	check.call(counts["skill"] == 10, "content fill: skill card count is 10 (got %d)" % counts["skill"])
	check.call(counts["power"] == 5, "content fill: power card count is 5 (got %d)" % counts["power"])
	check.call(counts["madness"] == 6, "content fill: madness card count is 6 (got %d)" % counts["madness"])
	check.call(blasphemous >= 6, "content fill: blasphemous (san_cost>0) card count is >= 6 (got %d)" % blasphemous)


## MAJOR mutation target (brief acceptance criterion 3-i): reverting
## RunState.setup_run() to "one copy of every non-madness card" (the pre-
## Wave-4a behavior) must turn this assertion red, since the deck would then
## be 26 cards, not 10.
func _test_starter_deck_totals_ten(check: Callable) -> void:
	var run := RunState.new()
	var errors: Array = run.setup_run(_new_rng(1))
	check.call(errors.is_empty(), "content fill: setup_run() succeeds building the starter deck (errors: %s)" % str(errors))
	check.call(run.deck_ids().size() == 10, "content fill: starter deck totals exactly 10 cards (got %d)" % run.deck_ids().size())


func _test_madness_cards_never_have_starter_count(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	for card in db.all_cards():
		if String(card.get("type", "")) == "madness":
			var starter_count := int(card.get("starter_count", 0))
			check.call(starter_count == 0, "content fill: madness card '%s' has starter_count 0 (got %d)" % [card.get("id", "?"), starter_count])


## Fix item 10: run_tests.gd's _test_validate_starter_count_rejects_bad_values()
## calls CardDB._validate_card_starter_count() directly — a fake guard, since
## it never exercises the real call site (card_db.gd's _validate_cards(),
## which loops every loaded card and calls _validate_card_starter_count() at
## its per-card "where" line). Deleting that call site would leave the
## direct-call test green while validate() itself silently stopped catching
## bad starter_count data. This test instead white-box-injects a fixture
## card straight into CardDB's loaded _cards/_card_order (the same
## legitimate white-box pattern content_fill_tests.gd already uses via
## _force_hand_to_contain) and drives it through _validate_cards() itself,
## so it actually exercises the wiring.
## Mutation drill (brief acceptance criterion 3-ii): comment out
## `_validate_card_starter_count(errors, where, card)` in card_db.gd's
## _validate_cards() — this test goes red (errors stays empty) while the
## fixture card is otherwise schema-legal in every other respect.
func _test_starter_count_validation_wired_into_validate_cards(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	db.validate()  # ensure _load() has populated _cards / _card_order

	var fixture_id := "__wave4a_fix_starter_count_fixture__"
	db._cards[fixture_id] = {
		"id": fixture_id,
		"name_key": "card.strike.name",
		"desc_key": "card.strike.desc",
		"cost": 1,
		"type": "attack",
		"rarity": "common",
		"san_cost": 0,
		"starter_count": -1,
		"effects": [{ "op": "damage", "value": 1, "target": "enemy" }],
	}
	db._card_order.append(fixture_id)

	var errors: Array = []
	db._validate_cards(errors)

	db._card_order.erase(fixture_id)
	db._cards.erase(fixture_id)

	# Assert the error is specifically about starter_count — a bare
	# "not empty" check would go green for the wrong reason the moment
	# _validate_cards() grows any rule this fixture doesn't satisfy.
	var starter_count_error := false
	for e in errors:
		if String(e).contains("starter_count"):
			starter_count_error = true
	check.call(starter_count_error, "content fill: _validate_cards() (the real per-card loop that calls _validate_card_starter_count at its call site) flags the injected card's starter_count -1 specifically (got errors: %s)" % str(errors))
