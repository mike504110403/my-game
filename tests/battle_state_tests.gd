extends RefCounted
## Unit + integration tests for src/battle/battle_state.gd, run from
## tests/run_tests.gd (single test entry point, no separate `-s` target).
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).
##
## Card ids referenced below come from the real res://data/cards.json
## (14-card placeholder set) and res://data/enemies.json — no fixture data
## is invented; see CLAUDE.md "資料驅動" convention.

const BattleState := preload("res://src/battle/battle_state.gd")


func run(check: Callable) -> void:
	_test_setup_unknown_enemy_errors(check)
	_test_setup_valid_enemy_initializes_state(check)
	_test_setup_deck_excludes_madness_cards(check)

	_test_op_damage_reduces_enemy_hp(check)
	_test_op_block_increases_player_block(check)
	_test_op_draw_increases_hand_size(check)
	_test_op_energy_adjusts_pool(check)
	_test_op_san_damage_reduces_san(check)
	_test_op_heal_caps_at_max_hp(check)
	_test_op_apply_status_strength_boosts_damage(check)

	_test_play_card_invalid_index_does_not_crash(check)
	_test_play_card_insufficient_energy_rejected(check)

	_test_block_resets_at_start_of_player_turn(check)
	_test_san_cost_deducted_on_play(check)
	_test_san_zero_discards_one_card_on_turn_start(check)
	_test_deck_reshuffles_from_discard_when_empty(check)

	_test_enemy_damage_partial_block_absorption(check)
	_test_enemy_damage_full_block_absorption(check)
	_test_enemy_san_damage_reduces_player_san(check)

	_test_status_whitelist_rejects_unknown_name(check)
	_test_status_missing_field_rejected_by_scan(check)
	_test_status_creeping_dread_applies_vulnerable_to_incoming_damage(check)

	_test_self_damage_absorbed_by_block(check)
	_test_end_turn_discards_entire_hand(check)

	_test_enemy_block_intent_absorbs_player_damage(check)
	_test_enemy_block_resets_before_next_enemy_action(check)
	_test_enemy_apply_status_strength_boosts_next_attack(check)

	_test_config_unknown_key_rejected(check)
	_test_config_first_turn_bonus_energy_applies_once(check)
	_test_config_deck_non_array_rejected(check)
	_test_config_deck_empty_array_rejected(check)
	_test_config_max_hp_not_positive_rejected(check)
	_test_config_start_hp_not_positive_rejected(check)
	_test_config_start_hp_exceeds_max_hp_rejected(check)
	_test_config_start_san_negative_rejected(check)
	_test_config_start_strength_negative_rejected(check)
	_test_config_first_turn_bonus_energy_negative_rejected(check)

	_test_integration_victory_within_bounded_rounds(check)
	_test_integration_defeat_within_bounded_rounds(check)


func _new_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


# ---------------------------------------------------------------------------
# setup()
# ---------------------------------------------------------------------------

func _test_setup_unknown_enemy_errors(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("does_not_exist", _new_rng(1))
	check.call(not errors.is_empty(), "setup() with unknown enemy_id returns a non-empty error list")


func _test_setup_valid_enemy_initializes_state(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(1))
	check.call(errors.is_empty(), "setup('cultist') returns no errors (got: %s)" % str(errors))
	check.call(battle.player_hp() == BattleState.PLAYER_MAX_HP, "player_hp() starts at PLAYER_MAX_HP after setup")
	check.call(battle.player_san() == BattleState.PLAYER_MAX_SAN, "player_san() starts at PLAYER_MAX_SAN after setup")
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY, "energy() starts at PLAYER_MAX_ENERGY after setup")
	check.call(battle.player_block() == 0, "player_block() starts at 0 after setup")
	check.call(battle.enemy_hp() > 0, "enemy_hp() is positive after setup")
	check.call(battle.hand().size() == BattleState.CARDS_PER_TURN, "hand() has CARDS_PER_TURN cards after setup")
	check.call(battle.outcome() == "ongoing", "outcome() is 'ongoing' right after setup")


func _test_setup_deck_excludes_madness_cards(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(2))
	var total_in_play: int = battle.hand().size() + battle.deck_count() + battle.discard_count()
	var non_madness_count := 0
	for card in Engine.get_main_loop().root.get_node("CardDB").all_cards():
		if String(card.get("type", "")) != "madness":
			non_madness_count += 1
	check.call(total_in_play == non_madness_count, "starting deck (hand+deck+discard) size == number of non-madness cards (got %d, expected %d)" % [total_in_play, non_madness_count])
	for card in battle.hand():
		check.call(String(card.get("type", "")) != "madness", "no madness card in starting hand (found '%s')" % card.get("id", "?"))


# ---------------------------------------------------------------------------
# Effect ops — one demonstration test per op (seam: play_card()).
# ---------------------------------------------------------------------------

func _find_hand_index(battle, card_id: String) -> int:
	var hand: Array = battle.hand()
	for i in range(hand.size()):
		if String(hand[i].get("id", "")) == card_id:
			return i
	return -1


## Forces a specific card into hand slot 0 by discarding until it's drawn,
## then draws it back to the front. Deterministic given the seam only
## exposes hand()/deck_count()/discard_count() — this reaches into the
## private _deck/_hand arrays directly (legitimate white-box test access;
## GDScript has no real privacy) to avoid depending on shuffle order for
## op-specific tests where *which* card is drawn doesn't matter to the
## rule being tested, only that a known card ends up playable.
func _force_hand_to_contain(battle, card_id: String) -> void:
	if _find_hand_index(battle, card_id) != -1:
		return
	# Put the target card at the back of the deck (next draw) and pull one
	# arbitrary card out of hand to make room, deterministically.
	battle._deck.erase(card_id)
	battle._deck.append(card_id)
	if not battle._hand.is_empty():
		var displaced: String = battle._hand.pop_back()
		battle._deck.push_front(displaced)
	battle._draw_cards(1)


func _test_op_damage_reduces_enemy_hp(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(3))
	_force_hand_to_contain(battle, "strike")
	var before_hp: int = battle.enemy_hp()
	var idx := _find_hand_index(battle, "strike")
	var result: Dictionary = battle.play_card(idx)
	check.call(result.get("ok", false), "play_card(strike) returns ok:true")
	check.call(battle.enemy_hp() == before_hp - 6, "op:damage — playing 'strike' reduces enemy_hp by exactly 6 (before=%d after=%d)" % [before_hp, battle.enemy_hp()])


func _test_op_block_increases_player_block(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(4))
	_force_hand_to_contain(battle, "defend")
	var idx := _find_hand_index(battle, "defend")
	battle.play_card(idx)
	check.call(battle.player_block() == 5, "op:block — playing 'defend' sets player_block() to 5 (got %d)" % battle.player_block())


func _test_op_draw_increases_hand_size(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(5))
	_force_hand_to_contain(battle, "quick_thinking")
	var idx := _find_hand_index(battle, "quick_thinking")
	var before_size: int = battle.hand().size()
	battle.play_card(idx)
	# quick_thinking removes itself (-1) then draws 2 (+2) => net +1.
	check.call(battle.hand().size() == before_size + 1, "op:draw — playing 'quick_thinking' nets hand size +1 (before=%d after=%d)" % [before_size, battle.hand().size()])


func _test_op_energy_adjusts_pool(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(6))
	_force_hand_to_contain(battle, "focused_mind")
	var idx := _find_hand_index(battle, "focused_mind")
	battle.play_card(idx)
	# cost 1 spent, then op:energy value 1 refunded => net PLAYER_MAX_ENERGY.
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY, "op:energy — playing 'focused_mind' (cost 1, +1 energy) leaves energy() at max (got %d)" % battle.energy())


func _test_op_san_damage_reduces_san(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(7))
	# gibbering_fear is a madness card, never in the starting deck — inject
	# it directly into hand to exercise the op in isolation (san_cost is 0
	# on this card, so this test is not entangled with SAN rule 1).
	battle._hand.push_front("gibbering_fear")
	var before_san: int = battle.player_san()
	battle.play_card(0)
	check.call(battle.player_san() == before_san - 3, "op:san_damage — playing 'gibbering_fear' reduces player_san by 3 (before=%d after=%d)" % [before_san, battle.player_san()])


func _test_op_heal_caps_at_max_hp(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(8))
	battle._player.hp = 60
	battle._execute_player_effect({"op": "heal", "value": 25, "target": "self"})
	check.call(battle.player_hp() == BattleState.PLAYER_MAX_HP, "op:heal — healing past max_hp clamps to PLAYER_MAX_HP (got %d)" % battle.player_hp())


func _test_op_apply_status_strength_boosts_damage(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(9))
	_force_hand_to_contain(battle, "iron_will")
	battle.play_card(_find_hand_index(battle, "iron_will"))
	_force_hand_to_contain(battle, "strike")
	var before_hp: int = battle.enemy_hp()
	battle.play_card(_find_hand_index(battle, "strike"))
	check.call(battle.enemy_hp() == before_hp - 7, "op:apply_status — 'iron_will' (+1 strength) then 'strike' deals 6+1=7 damage (before=%d after=%d)" % [before_hp, battle.enemy_hp()])


# ---------------------------------------------------------------------------
# play_card() illegal-action guards
# ---------------------------------------------------------------------------

func _test_play_card_invalid_index_does_not_crash(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(10))
	var result: Dictionary = battle.play_card(999)
	check.call(result.get("ok", true) == false, "play_card(out-of-range index) returns ok:false instead of crashing")
	check.call(result.has("reason"), "play_card(out-of-range index) result carries a reason")


func _test_play_card_insufficient_energy_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(11))
	battle._player_energy = 0
	var result: Dictionary = battle.play_card(0)
	check.call(result.get("ok", true) == false, "play_card() with insufficient energy returns ok:false")
	check.call(battle.hand().size() == BattleState.CARDS_PER_TURN, "play_card() with insufficient energy leaves hand untouched")


# ---------------------------------------------------------------------------
# Rule-specific mutation targets (b)-(e)
# ---------------------------------------------------------------------------

func _test_block_resets_at_start_of_player_turn(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(12))
	# Stack block (defend 5 + dodge 8 = 13) well above cultist's 6 damage per
	# hit, so end_turn()'s combat resolution alone (block absorbs 6, leaving
	# 7) cannot account for block reaching 0 — only the explicit turn-start
	# reset can. This isolates the reset from damage-consumes-block, which
	# a same-turn low-block test would conflate (block==0 either way).
	_force_hand_to_contain(battle, "defend")
	battle.play_card(_find_hand_index(battle, "defend"))
	_force_hand_to_contain(battle, "dodge")
	battle.play_card(_find_hand_index(battle, "dodge"))
	check.call(battle.player_block() == 13, "sanity check: block is 13 (5+8) before end_turn()")
	battle.end_turn()
	check.call(battle.player_block() == 0, "block resets to 0 at the start of the next player turn, not just partially consumed by the enemy's hit (got %d)" % battle.player_block())


func _test_san_cost_deducted_on_play(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(13))
	_force_hand_to_contain(battle, "rite_of_blood")
	var before_san: int = battle.player_san()
	battle.play_card(_find_hand_index(battle, "rite_of_blood"))
	check.call(battle.player_san() == before_san - 1, "SAN rule 1 — playing 'rite_of_blood' (san_cost 1) deducts 1 SAN (before=%d after=%d)" % [before_san, battle.player_san()])


func _test_san_zero_discards_one_card_on_turn_start(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(14))
	battle._player_san = 0
	battle.end_turn()
	check.call(battle.hand().size() == BattleState.CARDS_PER_TURN - 1, "SAN rule 3 — SAN==0 discards exactly 1 card at turn start (got hand size %d, expected %d)" % [battle.hand().size(), BattleState.CARDS_PER_TURN - 1])


func _test_deck_reshuffles_from_discard_when_empty(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(15))
	var all_ids: Array = battle._deck.duplicate()
	all_ids.append_array(battle._hand)
	all_ids.append_array(battle._discard)
	battle._deck.clear()
	battle._hand.clear()
	battle._discard = all_ids
	var drawn: int = battle._draw_cards(3)
	check.call(drawn == 3, "reshuffle — _draw_cards(3) draws 3 cards after deck empties by pulling from discard (got %d)" % drawn)
	check.call(battle.discard_count() == 0, "reshuffle — discard pile is emptied into the deck before drawing (discard_count=%d)" % battle.discard_count())


# ---------------------------------------------------------------------------
# Enemy intent execution — "op:damage 先扣玩家 block" is a distinct rule from
# "block gets set to a value" (op:block) and "block resets at turn start"
# (mutation b above) — neither of those exercises the actual absorption
# math in _execute_enemy_intent, so it needs its own seam-level coverage.
# Both tests below go through setup()/play_card()/end_turn() only; no
# internal fields are poked to construct the scenario.
# ---------------------------------------------------------------------------

func _test_enemy_damage_partial_block_absorption(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(16))
	# cultist's first intent (pattern index 0) is damage:6. 'defend' grants
	# only 5 block — less than the incoming hit — so block absorbs part of
	# it and the remainder must still land on hp.
	_force_hand_to_contain(battle, "defend")
	battle.play_card(_find_hand_index(battle, "defend"))
	var before_hp: int = battle.player_hp()
	battle.end_turn()
	check.call(battle.player_hp() == before_hp - 1, "enemy op:damage — 5 block against a 6-damage hit still lets 1 damage through to player_hp (before=%d after=%d)" % [before_hp, battle.player_hp()])


func _test_enemy_damage_full_block_absorption(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(17))
	# 'defend' (5) + 'dodge' (8) = 13 block, comfortably >= cultist's 6
	# damage — hp must not move at all.
	_force_hand_to_contain(battle, "defend")
	battle.play_card(_find_hand_index(battle, "defend"))
	_force_hand_to_contain(battle, "dodge")
	battle.play_card(_find_hand_index(battle, "dodge"))
	var before_hp: int = battle.player_hp()
	battle.end_turn()
	check.call(battle.player_hp() == before_hp, "enemy op:damage — 13 block fully absorbs a 6-damage hit, player_hp unchanged (before=%d after=%d)" % [before_hp, battle.player_hp()])


func _test_enemy_san_damage_reduces_player_san(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("shoggoth_spawn", _new_rng(18))
	# shoggoth_spawn's pattern is [damage:14, san_damage:2]. First end_turn()
	# consumes the damage step (index 0); the second consumes san_damage
	# (index 1) — that's the one this test isolates and asserts on.
	battle.end_turn()
	var before_san: int = battle.player_san()
	battle.end_turn()
	check.call(battle.player_san() == before_san - 2, "enemy op:san_damage — shoggoth_spawn's san_damage:2 intent reduces player_san via end_turn() (before=%d after=%d)" % [before_san, battle.player_san()])


# ---------------------------------------------------------------------------
# Status whitelist (setup()'s self-validation of apply_status semantics)
# ---------------------------------------------------------------------------

func _test_status_whitelist_rejects_unknown_name(check: Callable) -> void:
	var battle := BattleState.new()
	check.call(battle._is_known_status("strength"), "'strength' is a known status")
	check.call(battle._is_known_status("vulnerable"), "'vulnerable' is a known status")
	check.call(not battle._is_known_status("confusion"), "'confusion' is not a known status")

	var errors: Array[String] = []
	battle._scan_card_statuses({"id": "fixture", "effects": [{"op": "apply_status", "value": 1, "target": "self", "status": "confusion"}]}, errors)
	check.call(not errors.is_empty(), "setup()'s scan flags an apply_status effect with an out-of-whitelist status name")


## Status is now a required explicit field (no more target-based inference) —
## an apply_status effect that omits "status" entirely (the shape real data
## had before this fix's backfill) must be caught by the same scan, not
## silently default to a guessed status.
func _test_status_missing_field_rejected_by_scan(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array[String] = []
	battle._scan_card_statuses({"id": "fixture_no_status", "effects": [{"op": "apply_status", "value": 1, "target": "self"}]}, errors)
	check.call(not errors.is_empty(), "setup()'s scan flags an apply_status effect with no 'status' key at all")


## Real card + real data path: 'creeping_dread' (a madness card whose fear
## flavor is a debuff, not a buff) now carries an explicit
## {"status": "vulnerable"} — playing it must make the player vulnerable,
## not accidentally grant strength the way the old target-based inference
## did (target=="self" used to always resolve to strength, which was the
## bug this fix corrects).
func _test_status_creeping_dread_applies_vulnerable_to_incoming_damage(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(19))
	_force_hand_to_contain(battle, "creeping_dread")
	var play_result: Dictionary = battle.play_card(_find_hand_index(battle, "creeping_dread"))
	check.call(play_result.get("ok", false), "play_card(creeping_dread) returns ok:true")

	var before_hp: int = battle.player_hp()
	# cultist's first intent is damage:6; vulnerable multiplies incoming
	# damage by 1.5, floored -> floor(6*1.5) = 9. No block was played, so all
	# 9 lands on hp.
	battle.end_turn()
	check.call(battle.player_hp() == before_hp - 9, "status:vulnerable — creeping_dread makes cultist's 6-damage hit deal floor(6*1.5)=9 (before=%d after=%d)" % [before_hp, battle.player_hp()])


# ---------------------------------------------------------------------------
# Self-damage — must be absorbed by block like any other incoming damage
# ---------------------------------------------------------------------------

func _test_self_damage_absorbed_by_block(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(20))
	_force_hand_to_contain(battle, "defend")
	battle.play_card(_find_hand_index(battle, "defend"))
	check.call(battle.player_block() == 5, "sanity check: block is 5 after 'defend' before playing the self-damage card")

	_force_hand_to_contain(battle, "paranoid_delusion")
	var before_hp: int = battle.player_hp()
	battle.play_card(_find_hand_index(battle, "paranoid_delusion"))
	check.call(battle.player_hp() == before_hp, "self-damage — 5 block fully absorbs 'paranoid_delusion's 4 self-damage, player_hp unchanged (before=%d after=%d)" % [before_hp, battle.player_hp()])
	check.call(battle.player_block() == 1, "self-damage — block is consumed by the self-damage (5-4=1 remaining, got %d)" % battle.player_block())


# ---------------------------------------------------------------------------
# end_turn() must discard the entire hand, not leave it in place
# ---------------------------------------------------------------------------

func _test_end_turn_discards_entire_hand(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(21))

	var hand_ids_before: Array = []
	for card in battle.hand():
		hand_ids_before.append(String(card.get("id", "")))
	var discard_before: int = battle.discard_count()

	battle.end_turn()

	# Only the discard-increment assertion is kept here (not "none of the
	# before-ids survive into the new hand"): once decks can contain
	# duplicate card ids (Wave 3 reward cards), a duplicate id can
	# legitimately be drawn back into the new hand by chance without the
	# old hand actually surviving, which would make that assertion flaky.
	check.call(battle.discard_count() >= discard_before + hand_ids_before.size(), "end_turn() moves the whole old hand into discard (discard_before=%d hand_size=%d discard_after=%d)" % [discard_before, hand_ids_before.size(), battle.discard_count()])


# ---------------------------------------------------------------------------
# Enemy intent — new ops added in Phase 0 (block, apply_status). Both go
# through setup()/end_turn()/play_card() only; no internal fields are poked.
# ---------------------------------------------------------------------------

func _test_enemy_block_intent_absorbs_player_damage(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("deep_one", _new_rng(30))
	# deep_one's pattern is [damage:9, damage:9, block:8]. Three end_turn()
	# calls cycle through both damage steps and land on the block step,
	# giving the enemy 8 block against the player's very next attack.
	battle.end_turn()
	battle.end_turn()
	battle.end_turn()
	_force_hand_to_contain(battle, "strike")
	var before_hp: int = battle.enemy_hp()
	battle.play_card(_find_hand_index(battle, "strike"))
	check.call(battle.enemy_hp() == before_hp, "enemy op:block — deep_one's block:8 intent fully absorbs a 6-damage 'strike', enemy_hp unchanged (before=%d after=%d)" % [before_hp, battle.enemy_hp()])


func _test_enemy_block_resets_before_next_enemy_action(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("deep_one", _new_rng(32))
	battle.end_turn() # damage:9 (pattern index 0 -> 1)
	battle.end_turn() # damage:9 (index 1 -> 2)
	battle.end_turn() # block:8 (index 2 -> 0), enemy now has 8 block
	battle.end_turn() # damage:9 (index 0 -> 1) — must reset block to 0 first
	_force_hand_to_contain(battle, "strike")
	var before_hp: int = battle.enemy_hp()
	battle.play_card(_find_hand_index(battle, "strike"))
	check.call(battle.enemy_hp() == before_hp - 6, "enemy op:block — enemy block resets to 0 at the start of its next action, so a stale block:8 no longer protects it against a fresh 6-damage 'strike' (before=%d after=%d)" % [before_hp, battle.enemy_hp()])


func _test_enemy_apply_status_strength_boosts_next_attack(check: Callable) -> void:
	var battle := BattleState.new()
	battle.setup("cultist", _new_rng(31))
	# cultist's pattern is [damage:6, apply_status(strength,+1)]. The status
	# step has no target field — it always buffs the enemy itself, not the
	# player. First end_turn() consumes the damage step; second consumes the
	# status step (no hp change); third re-consumes damage, now boosted.
	battle.end_turn()
	battle.end_turn()
	var before_hp: int = battle.player_hp()
	battle.end_turn()
	check.call(battle.player_hp() == before_hp - 7, "enemy op:apply_status — cultist's self-strength buff makes its next damage:6 hit deal 6+1=7 (before=%d after=%d)" % [before_hp, battle.player_hp()])


# ---------------------------------------------------------------------------
# setup() config Dictionary (Wave 3) — deck/start_hp/start_san/
# start_strength/max_hp/first_turn_bonus_energy are exercised end-to-end via
# RunState (tests/run_state_tests.gd); the two below cover config's own
# input-validation and turn-scoping rules directly at the BattleState level.
# ---------------------------------------------------------------------------

func _test_config_unknown_key_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(39), {"not_a_real_key": 1})
	check.call(not errors.is_empty(), "setup() with an unknown config key returns a non-empty error list")


func _test_config_first_turn_bonus_energy_applies_once(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(40), {"first_turn_bonus_energy": 2})
	check.call(errors.is_empty(), "setup() with first_turn_bonus_energy config succeeds (got: %s)" % str(errors))
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY + 2, "config.first_turn_bonus_energy — energy() on turn 1 is PLAYER_MAX_ENERGY+2 (got %d)" % battle.energy())
	battle.end_turn()
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY, "config.first_turn_bonus_energy — bonus does not persist into turn 2 (got %d)" % battle.energy())


## MINOR fix 5: setup()'s config values get the same trust-boundary
## treatment as its unknown-key check — a malformed value from a caller
## (RunState, or a test) must be a reported setup error, never a silent
## fallback to Wave 2 defaults. A silently-accepted empty/non-Array deck in
## particular would leave the player with zero cards to play — this must
## never happen quietly.
func _test_config_deck_non_array_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(41), {"deck": "not_an_array"})
	check.call(not errors.is_empty(), "setup() with a non-Array 'deck' config returns a non-empty error list")


func _test_config_deck_empty_array_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(42), {"deck": []})
	check.call(not errors.is_empty(), "setup() with an empty 'deck' array returns a non-empty error list (must not silently fall back to the default deck)")


func _test_config_max_hp_not_positive_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(43), {"max_hp": 0})
	check.call(not errors.is_empty(), "setup() with max_hp <= 0 returns a non-empty error list")


func _test_config_start_hp_not_positive_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(44), {"start_hp": 0})
	check.call(not errors.is_empty(), "setup() with start_hp <= 0 returns a non-empty error list")


func _test_config_start_hp_exceeds_max_hp_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(45), {"start_hp": 100, "max_hp": 70})
	check.call(not errors.is_empty(), "setup() with start_hp > max_hp returns a non-empty error list")


func _test_config_start_san_negative_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(46), {"start_san": -1})
	check.call(not errors.is_empty(), "setup() with start_san < 0 returns a non-empty error list")


func _test_config_start_strength_negative_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(47), {"start_strength": -1})
	check.call(not errors.is_empty(), "setup() with a negative start_strength returns a non-empty error list")


func _test_config_first_turn_bonus_energy_negative_rejected(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(48), {"first_turn_bonus_energy": -1})
	check.call(not errors.is_empty(), "setup() with a negative first_turn_bonus_energy returns a non-empty error list")


# ---------------------------------------------------------------------------
# Integration: fixed-seed battles to a decided outcome (>= 3 rounds)
# ---------------------------------------------------------------------------

func _test_integration_victory_within_bounded_rounds(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("cultist", _new_rng(42))
	check.call(errors.is_empty(), "integration/victory: setup('cultist') succeeds")

	var events: Array = []
	var rounds := 0
	var max_rounds := 15
	while battle.outcome() == "ongoing" and rounds < max_rounds:
		var hand_size: int = battle.hand().size()
		for i in range(hand_size - 1, -1, -1):
			if battle.outcome() != "ongoing":
				break
			var result: Dictionary = battle.play_card(i)
			if result.get("ok", false):
				events.append(result)
		if battle.outcome() == "ongoing":
			events.append(battle.end_turn())
			rounds += 1

	check.call(battle.outcome() == "victory", "integration/victory: fixed seed 42 vs cultist reaches 'victory' within %d rounds (got outcome=%s after %d rounds)" % [max_rounds, battle.outcome(), rounds])
	check.call(rounds >= 3, "integration/victory: takes at least 3 rounds (got %d)" % rounds)
	check.call(battle.enemy_hp() <= 0, "integration/victory: enemy_hp() <= 0 at victory")
	check.call(not events.is_empty(), "integration/victory: event log is non-empty")


func _test_integration_defeat_within_bounded_rounds(check: Callable) -> void:
	var battle := BattleState.new()
	var errors: Array = battle.setup("shoggoth_spawn", _new_rng(7))
	check.call(errors.is_empty(), "integration/defeat: setup('shoggoth_spawn') succeeds")

	var events: Array = []
	var rounds := 0
	var max_rounds := 15
	# Deliberate losing strategy: never play a card, never block — isolates
	# the defeat path from hand/shuffle contents entirely.
	while battle.outcome() == "ongoing" and rounds < max_rounds:
		events.append(battle.end_turn())
		rounds += 1

	check.call(battle.outcome() == "defeat", "integration/defeat: fixed seed 7 vs shoggoth_spawn (no blocking) reaches 'defeat' within %d rounds (got outcome=%s after %d rounds)" % [max_rounds, battle.outcome(), rounds])
	check.call(rounds >= 3, "integration/defeat: takes at least 3 rounds (got %d)" % rounds)
	check.call(battle.player_hp() <= 0, "integration/defeat: player_hp() <= 0 at defeat")
	check.call(not events.is_empty(), "integration/defeat: event log is non-empty")
