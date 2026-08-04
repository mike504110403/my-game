extends RefCounted
## Unit + integration tests for src/run/run_state.gd, run from
## tests/run_tests.gd (single test entry point, same style as
## battle_state_tests.gd: each test calls the shared `check` Callable).
##
## Most tests below force a battle to a decided outcome by poking
## BattleState's internal Combatant fields directly (_force_win/_force_defeat)
## rather than playing real cards — this is the same legitimate white-box
## access battle_state_tests.gd already uses (_force_hand_to_contain,
## _player_hp pokes) to get deterministic scenarios without depending on
## shuffle order or a scripted "always spend everything" bot. The two
## integration tests at the bottom are the exception: they go through
## RunState's seam only (begin_battle/play_card/end_turn/settle_battle/
## choose_reward/advance), matching the brief's requirement that at least
## one full-run test each way never reaches into internals.

const RunState := preload("res://src/run/run_state.gd")
const BattleState := preload("res://src/battle/battle_state.gd")


func run(check: Callable) -> void:
	_test_setup_run_missing_rng_errors(check)
	_test_setup_run_initializes_state(check)

	_test_is_boss_encounter_true_only_at_ninth(check)
	_test_begin_battle_uses_run_deck_and_hp_san(check)
	_test_begin_battle_refuses_before_settling_previous_battle(check)
	_test_begin_battle_refuses_when_run_already_decided(check)

	_test_settle_battle_rejects_ongoing_battle(check)
	_test_settle_battle_rejects_when_no_battle_pending(check)
	_test_hp_san_carry_over_between_encounters(check)
	_test_defeat_ends_run(check)
	_test_boss_victory_ends_run_with_no_rewards(check)

	_test_relic_grant_schedule_at_3_and_6_no_duplicate(check)
	_test_relic_grant_applies_immediate_max_hp_bonus(check)
	_test_relic_ritual_dagger_start_strength(check)
	_test_relic_obsidian_heart_first_turn_energy(check)
	_test_relic_censer_of_calm_caps_at_max_san(check)

	_test_reward_pool_excludes_madness_when_san_full(check)
	_test_reward_pool_includes_madness_when_san_low(check)

	_test_choose_reward_adds_card_to_deck_and_next_battle(check)
	_test_choose_reward_skip_does_not_add_card(check)
	_test_choose_reward_invalid_index_rejected(check)
	_test_choose_reward_rejected_when_no_pending_reward(check)

	_test_advance_rejected_before_settling(check)
	_test_advance_rejected_before_choosing_reward(check)
	_test_advance_rejects_second_call_without_new_battle(check)
	_test_advance_rejects_past_boss_encounter(check)

	_test_settle_battle_rewards_outer_array_is_a_copy(check)

	_test_integration_full_run_reaches_victory(check)
	_test_integration_full_run_reaches_defeat(check)


func _new_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _new_run(seed_value: int) -> RunState:
	var run := RunState.new()
	var errors: Array = run.setup_run(_new_rng(seed_value))
	assert(errors.is_empty(), "test fixture: setup_run() must succeed (got: %s)" % str(errors))
	return run


## White-box: forces the battle handed out by begin_battle() to victory
## without playing cards, so RunState-level rules (settle/reward/relic/
## advance) can be tested independent of hand/shuffle luck.
func _force_win(battle: BattleState) -> void:
	battle._enemy.hp = 0
	battle._update_outcome()


func _force_defeat(battle: BattleState) -> void:
	battle._player.hp = 0
	battle._update_outcome()


## Drives one encounter to victory and clears any pending reward with a
## skip, leaving the run ready for advance(). Returns settle_battle()'s
## result dict.
func _win_and_clear_reward(run: RunState) -> Dictionary:
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	if not (settle.get("rewards", []) as Array).is_empty():
		run.choose_reward(-1)
	return settle


# ---------------------------------------------------------------------------
# setup_run()
# ---------------------------------------------------------------------------

func _test_setup_run_missing_rng_errors(check: Callable) -> void:
	var run := RunState.new()
	var errors: Array = run.setup_run(null)
	check.call(not errors.is_empty(), "setup_run(null) returns a non-empty error list")


func _test_setup_run_initializes_state(check: Callable) -> void:
	var run := _new_run(1)
	check.call(run.encounter_index() == 1, "encounter_index() starts at 1 after setup_run()")
	check.call(run.total_encounters() == 9, "total_encounters() is 9")
	check.call(not run.is_boss_encounter(), "encounter 1 is not the boss encounter")
	check.call(run.player_hp() == BattleState.PLAYER_MAX_HP, "player_hp() starts at BattleState.PLAYER_MAX_HP (got %d)" % run.player_hp())
	check.call(run.player_san() == BattleState.PLAYER_MAX_SAN, "player_san() starts at BattleState.PLAYER_MAX_SAN (got %d)" % run.player_san())
	check.call(run.relics().is_empty(), "relics() starts empty")
	check.call(run.run_outcome() == "ongoing", "run_outcome() starts 'ongoing'")
	check.call(String(run.current_enemy_id()) != "", "current_enemy_id() is set after setup_run()")

	# Wave 4a: the starting deck is built from each card's starter_count
	# (default 0), not one copy of every non-madness card — the shipped
	# cards.json sums starter_count to exactly 10 (strike x4, defend x4,
	# heavy_blow x1, dodge x1).
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var expected_starter_total := 0
	for card in db.all_cards():
		expected_starter_total += int(card.get("starter_count", 0))
	check.call(run.deck_ids().size() == expected_starter_total, "starting deck size == sum of every card's starter_count (got %d, expected %d)" % [run.deck_ids().size(), expected_starter_total])
	check.call(run.deck_ids().size() == 10, "starting deck size is exactly 10 per the Wave 4a starter deck design (got %d)" % run.deck_ids().size())


# ---------------------------------------------------------------------------
# encounter progression / boss
# ---------------------------------------------------------------------------

func _test_is_boss_encounter_true_only_at_ninth(check: Callable) -> void:
	var run := _new_run(2)
	for i in range(1, 10):
		check.call(run.encounter_index() == i, "encounter_index() is %d before this iteration's battle" % i)
		check.call(run.is_boss_encounter() == (i == 9), "is_boss_encounter() is %s at encounter %d" % [str(i == 9), i])
		if run.run_outcome() != "ongoing":
			break
		_win_and_clear_reward(run)
		if run.run_outcome() == "ongoing":
			run.advance()
	check.call(run.run_outcome() == "victory", "clearing all 9 encounters (forced wins) ends the run in victory")


# ---------------------------------------------------------------------------
# begin_battle()
# ---------------------------------------------------------------------------

func _test_begin_battle_uses_run_deck_and_hp_san(check: Callable) -> void:
	var run := _new_run(3)
	var battle := run.begin_battle()
	check.call(battle != null, "begin_battle() succeeds on a fresh run (last_errors: %s)" % str(run.last_errors()))
	check.call(battle.player_hp() == run.player_hp(), "begin_battle()'s BattleState starts at run.player_hp()")
	check.call(battle.player_san() == run.player_san(), "begin_battle()'s BattleState starts at run.player_san()")

	var deck_and_hand_and_discard: Array = battle._deck.duplicate()
	deck_and_hand_and_discard.append_array(battle._hand)
	deck_and_hand_and_discard.append_array(battle._discard)
	check.call(deck_and_hand_and_discard.size() == run.deck_ids().size(), "begin_battle()'s BattleState deck (hand+deck+discard) size matches run.deck_ids().size() (got %d, expected %d)" % [deck_and_hand_and_discard.size(), run.deck_ids().size()])


func _test_begin_battle_refuses_before_settling_previous_battle(check: Callable) -> void:
	var run := _new_run(4)
	var first := run.begin_battle()
	check.call(first != null, "first begin_battle() succeeds")
	var second := run.begin_battle()
	check.call(second == null, "begin_battle() called again before settling the first battle returns null")
	check.call(not run.last_errors().is_empty(), "last_errors() explains the refusal")


func _test_begin_battle_refuses_when_run_already_decided(check: Callable) -> void:
	var run := _new_run(5)
	var battle := run.begin_battle()
	_force_defeat(battle)
	run.settle_battle(battle)
	check.call(run.run_outcome() == "defeat", "sanity check: run_outcome() is 'defeat' after a forced defeat")
	var next := run.begin_battle()
	check.call(next == null, "begin_battle() after the run is already decided returns null")
	check.call(not run.last_errors().is_empty(), "last_errors() explains the refusal")


# ---------------------------------------------------------------------------
# settle_battle()
# ---------------------------------------------------------------------------

func _test_settle_battle_rejects_ongoing_battle(check: Callable) -> void:
	var run := _new_run(6)
	var battle := run.begin_battle()
	var result: Dictionary = run.settle_battle(battle)
	check.call(result.get("ok", true) == false, "settle_battle() on a still-ongoing battle returns ok:false")


func _test_settle_battle_rejects_when_no_battle_pending(check: Callable) -> void:
	var run := _new_run(7)
	var battle := run.begin_battle()
	_force_win(battle)
	run.settle_battle(battle)
	var second: Dictionary = run.settle_battle(battle)
	check.call(second.get("ok", true) == false, "settle_battle() called twice on the same already-settled battle returns ok:false the second time")


func _test_hp_san_carry_over_between_encounters(check: Callable) -> void:
	var run := _new_run(8)
	var battle := run.begin_battle()
	battle._player.hp = 55
	battle._player_san = 41
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	check.call(run.player_hp() == 55, "settle_battle() writes the battle's ending hp back to the run (got %d)" % run.player_hp())
	if not (settle.get("rewards", []) as Array).is_empty():
		run.choose_reward(-1)
	run.advance()

	var next_battle := run.begin_battle()
	check.call(next_battle.player_hp() == 55, "hp carries over — encounter 2 begins at encounter 1's ending hp (got %d)" % next_battle.player_hp())
	check.call(next_battle.player_san() == 41, "san carries over — encounter 2 begins at encounter 1's ending san (got %d)" % next_battle.player_san())


func _test_defeat_ends_run(check: Callable) -> void:
	var run := _new_run(9)
	var battle := run.begin_battle()
	_force_defeat(battle)
	var settle: Dictionary = run.settle_battle(battle)
	check.call(run.run_outcome() == "defeat", "any encounter's defeat ends the run in defeat")
	check.call((settle.get("rewards", []) as Array).is_empty(), "a defeat settle produces no rewards")
	check.call(String(settle.get("relic_granted", "?")) == "", "a defeat settle grants no relic")


func _test_boss_victory_ends_run_with_no_rewards(check: Callable) -> void:
	var run := _new_run(10)
	run._encounter_index = 9
	check.call(run.is_boss_encounter(), "sanity check: encounter 9 is the boss encounter")
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	check.call(run.run_outcome() == "victory", "clearing the boss encounter (9) ends the run in victory")
	check.call((settle.get("rewards", []) as Array).is_empty(), "boss victory produces no reward slots")
	check.call(String(settle.get("relic_granted", "?")) == "", "boss victory grants no relic")


# ---------------------------------------------------------------------------
# Relics
# ---------------------------------------------------------------------------

func _test_relic_grant_schedule_at_3_and_6_no_duplicate(check: Callable) -> void:
	var run := _new_run(11)
	var granted_at: Dictionary = {}
	while run.run_outcome() == "ongoing" and run.encounter_index() <= 6:
		var index := run.encounter_index()
		var battle := run.begin_battle()
		_force_win(battle)
		var settle: Dictionary = run.settle_battle(battle)
		var relic_granted := String(settle.get("relic_granted", ""))
		if index == 3 or index == 6:
			check.call(relic_granted != "", "encounter %d's victory grants a relic (relic_granted was empty)" % index)
			granted_at[index] = relic_granted
		else:
			check.call(relic_granted == "", "encounter %d's victory grants no relic (got '%s')" % [index, relic_granted])
		if not (settle.get("rewards", []) as Array).is_empty():
			run.choose_reward(-1)
		if run.run_outcome() == "ongoing":
			run.advance()

	check.call(granted_at.has(3) and granted_at.has(6), "relics were granted at both encounter 3 and encounter 6")
	if granted_at.has(3) and granted_at.has(6):
		check.call(granted_at[3] != granted_at[6], "the relic granted at encounter 6 is not the same one already granted at encounter 3 (got '%s' both times)" % granted_at[3])


func _test_relic_grant_applies_immediate_max_hp_bonus(check: Callable) -> void:
	var run := _new_run(12)
	# Leave "blood_amulet" as the only not-yet-held relic so the grant is
	# deterministic regardless of the injected rng's state.
	run._relics = ["ritual_dagger", "censer_of_calm", "obsidian_heart"]
	run._encounter_index = 3
	var battle := run.begin_battle()
	check.call(battle.player_max_hp() == BattleState.PLAYER_MAX_HP, "sanity check: max_hp is still the base value before the grant")
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	check.call(String(settle.get("relic_granted", "")) == "blood_amulet", "the only remaining relic ('blood_amulet') is the one granted (got '%s')" % str(settle.get("relic_granted", "")))
	check.call(run.player_hp() == BattleState.PLAYER_MAX_HP + 10, "blood_amulet's max_hp+10 also raises current hp immediately (got %d)" % run.player_hp())
	if not (settle.get("rewards", []) as Array).is_empty():
		run.choose_reward(-1)
	run.advance()

	var next_battle := run.begin_battle()
	check.call(next_battle.player_max_hp() == BattleState.PLAYER_MAX_HP + 10, "next battle's max_hp cap is raised to 80 by blood_amulet (got %d)" % next_battle.player_max_hp())


func _test_relic_ritual_dagger_start_strength(check: Callable) -> void:
	var run := _new_run(13)
	run._relics = ["ritual_dagger"]
	var battle := run.begin_battle()
	check.call(battle._player.strength == 1, "ritual_dagger grants +1 strength at the start of the battle (got %d)" % battle._player.strength)


func _test_relic_obsidian_heart_first_turn_energy(check: Callable) -> void:
	var run := _new_run(14)
	run._relics = ["obsidian_heart"]
	var battle := run.begin_battle()
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY + 1, "obsidian_heart grants +1 energy on turn 1 (got %d)" % battle.energy())
	battle.end_turn()
	check.call(battle.energy() == BattleState.PLAYER_MAX_ENERGY, "obsidian_heart's bonus does not persist into turn 2 (got %d)" % battle.energy())


func _test_relic_censer_of_calm_caps_at_max_san(check: Callable) -> void:
	var run := _new_run(15)
	run._relics = ["censer_of_calm"]
	var battle := run.begin_battle()
	battle._player_san = BattleState.PLAYER_MAX_SAN - 1
	_force_win(battle)
	run.settle_battle(battle)
	check.call(run.player_san() == BattleState.PLAYER_MAX_SAN, "censer_of_calm's +3 san is capped at PLAYER_MAX_SAN, not 52 (got %d)" % run.player_san())


# ---------------------------------------------------------------------------
# Reward pool — SAN rule 2
# ---------------------------------------------------------------------------

func _test_reward_pool_excludes_madness_when_san_full(check: Callable) -> void:
	# Full SAN (the default after setup_run()) makes p == 0 — deterministic,
	# no seed search needed: every slot must land on the non-madness pool.
	var run := _new_run(1)
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	var rewards: Array = settle.get("rewards", [])
	check.call(rewards.size() == 3, "3 reward slots are produced on a non-boss victory (got %d)" % rewards.size())
	for r in rewards:
		check.call(String(r.get("type", "")) != "madness", "at full SAN every reward slot is non-madness (found '%s')" % r.get("id", "?"))


func _test_reward_pool_includes_madness_when_san_low(check: Callable) -> void:
	# SAN 0 makes p == 0.5 per slot — probabilistic, so this uses a seed
	# (1) found by search to reliably produce at least one madness card
	# among the 3 slots, matching the ★ mutation drill in the brief.
	var run := _new_run(1)
	run._san = 0
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	var rewards: Array = settle.get("rewards", [])
	var has_madness := false
	for r in rewards:
		if String(r.get("type", "")) == "madness":
			has_madness = true
	check.call(has_madness, "SAN rule 2 — at SAN 0 (p=0.5/slot), fixed seed 1's 3 reward slots include at least one madness card (got %s)" % str(rewards.map(func(r): return r.get("id"))))


# ---------------------------------------------------------------------------
# choose_reward()
# ---------------------------------------------------------------------------

func _test_choose_reward_adds_card_to_deck_and_next_battle(check: Callable) -> void:
	var run := _new_run(16)
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	var rewards: Array = settle.get("rewards", [])
	var before_size: int = run.deck_ids().size()
	var chosen_id := String(rewards[1].get("id", ""))
	var result: Dictionary = run.choose_reward(1)
	check.call(result.get("ok", false), "choose_reward(1) returns ok:true")
	check.call(run.deck_ids().size() == before_size + 1, "choosing a reward adds exactly one card to the deck (before=%d after=%d)" % [before_size, run.deck_ids().size()])
	check.call(run.deck_ids().has(chosen_id), "the chosen reward's id ('%s') is now in deck_ids()" % chosen_id)

	run.advance()
	var next_battle := run.begin_battle()
	check.call(next_battle._deck.has(chosen_id) or next_battle._hand.any(func(id): return id == chosen_id), "next encounter's BattleState deck contains the newly chosen card ('%s')" % chosen_id)


func _test_choose_reward_skip_does_not_add_card(check: Callable) -> void:
	var run := _new_run(17)
	var battle := run.begin_battle()
	_force_win(battle)
	run.settle_battle(battle)
	var before_size: int = run.deck_ids().size()
	var result: Dictionary = run.choose_reward(-1)
	check.call(result.get("ok", false), "choose_reward(-1) (skip) returns ok:true")
	check.call(run.deck_ids().size() == before_size, "skipping the reward leaves deck size unchanged (got %d, expected %d)" % [run.deck_ids().size(), before_size])


func _test_choose_reward_invalid_index_rejected(check: Callable) -> void:
	var run := _new_run(18)
	var battle := run.begin_battle()
	_force_win(battle)
	run.settle_battle(battle)
	var result: Dictionary = run.choose_reward(3)
	check.call(result.get("ok", true) == false, "choose_reward(3) (out of the 0..2 range) returns ok:false")
	check.call(result.has("reason"), "choose_reward() rejection carries a reason")


func _test_choose_reward_rejected_when_no_pending_reward(check: Callable) -> void:
	var run := _new_run(19)
	var result: Dictionary = run.choose_reward(0)
	check.call(result.get("ok", true) == false, "choose_reward() with no pending reward (nothing settled yet) returns ok:false")


# ---------------------------------------------------------------------------
# advance()
# ---------------------------------------------------------------------------

func _test_advance_rejected_before_settling(check: Callable) -> void:
	var run := _new_run(20)
	run.begin_battle()
	var before_index := run.encounter_index()
	run.advance()
	check.call(run.encounter_index() == before_index, "advance() before settling the current battle does not change encounter_index()")
	check.call(not run.last_errors().is_empty(), "advance()'s refusal is explained by last_errors()")


func _test_advance_rejected_before_choosing_reward(check: Callable) -> void:
	var run := _new_run(21)
	var battle := run.begin_battle()
	_force_win(battle)
	run.settle_battle(battle)
	var before_index := run.encounter_index()
	run.advance()
	check.call(run.encounter_index() == before_index, "advance() before choosing a pending reward does not change encounter_index()")
	check.call(not run.last_errors().is_empty(), "advance()'s refusal is explained by last_errors()")


## MAJOR fix 1(a): settle+choose then calling advance() twice without an
## intervening begin_battle() must reject the second call and leave
## encounter_index() unchanged — otherwise a double-tapped "next encounter"
## button (reward.gd) could skip an encounter's enemy roll entirely.
func _test_advance_rejects_second_call_without_new_battle(check: Callable) -> void:
	var run := _new_run(22)
	_win_and_clear_reward(run)
	run.advance()
	var index_after_first_advance := run.encounter_index()
	check.call(run.last_errors().is_empty(), "first advance() after settle+choose succeeds (last_errors: %s)" % str(run.last_errors()))

	run.advance()
	check.call(run.encounter_index() == index_after_first_advance, "second advance() call without an intervening begin_battle() does not change encounter_index() (got %d, expected %d)" % [run.encounter_index(), index_after_first_advance])
	check.call(not run.last_errors().is_empty(), "second advance() call's refusal is explained by last_errors()")


## MAJOR fix 1(b): once encounter_index() reaches the boss encounter (9),
## advance() must refuse even if run_outcome() is still "ongoing" (e.g. this
## white-box push simulates being at encounter 9 before the boss battle is
## settled) — there is no encounter 10.
func _test_advance_rejects_past_boss_encounter(check: Callable) -> void:
	var run := _new_run(23)
	run._encounter_index = 9
	check.call(run.is_boss_encounter(), "sanity check: encounter 9 is the boss encounter")
	run.advance()
	check.call(run.encounter_index() == 9, "advance() at encounter 9 (the boss encounter) does not change encounter_index() (got %d)" % run.encounter_index())
	check.call(run.is_boss_encounter(), "is_boss_encounter() is still true after the rejected advance()")
	check.call(not run.last_errors().is_empty(), "advance()'s refusal past the boss encounter is explained by last_errors()")


# ---------------------------------------------------------------------------
# settle_battle() rewards array independence
# ---------------------------------------------------------------------------

## MINOR fix 3: settle_battle()'s returned "rewards" array must be an outer
## copy — a caller (reward.gd) doing remove_at() on it must not shift
## RunState's own _pending_rewards, or choose_reward(index) would resolve
## the wrong card.
func _test_settle_battle_rewards_outer_array_is_a_copy(check: Callable) -> void:
	var run := _new_run(24)
	var battle := run.begin_battle()
	_force_win(battle)
	var settle: Dictionary = run.settle_battle(battle)
	var rewards: Array = settle.get("rewards", [])
	check.call(rewards.size() == 3, "sanity: 3 reward slots produced (got %d)" % rewards.size())

	# Seed 24's 3 reward slots ("quick_thinking", "iron_will", "heavy_blow")
	# are 3 distinct ids — required so remove_at(0) shifting an un-copied
	# internal array would resolve choose_reward(1) to a detectably wrong
	# card, not silently to another copy of the same id already present in
	# the starting deck.
	var expected_id_at_1 := String(rewards[1].get("id", ""))
	var id_that_would_shift_into_slot_1 := String(rewards[2].get("id", ""))
	check.call(expected_id_at_1 != id_that_would_shift_into_slot_1, "sanity: seed 24's reward slots 1 and 2 are distinct ids ('%s' vs '%s') so the mutation is detectable" % [expected_id_at_1, id_that_would_shift_into_slot_1])

	var before_expected: int = run.deck_ids().count(expected_id_at_1)
	var before_shifted: int = run.deck_ids().count(id_that_would_shift_into_slot_1)

	rewards.remove_at(0)
	var result: Dictionary = run.choose_reward(1)
	check.call(result.get("ok", false), "choose_reward(1) still succeeds after the caller mutated its own copy of rewards")

	var after_expected: int = run.deck_ids().count(expected_id_at_1)
	var after_shifted: int = run.deck_ids().count(id_that_would_shift_into_slot_1)
	check.call(after_expected == before_expected + 1, "choose_reward(1) added the original index-1 card ('%s') despite the caller's array having been mutated (count before=%d after=%d)" % [expected_id_at_1, before_expected, after_expected])
	check.call(after_shifted == before_shifted, "choose_reward(1) did not add the index-2 card ('%s') that would have shifted into slot 1 if RunState's internal array had been mutated too (count before=%d after=%d)" % [id_that_would_shift_into_slot_1, before_shifted, after_shifted])


# ---------------------------------------------------------------------------
# Integration — real play through RunState's seam only (no field pokes)
# ---------------------------------------------------------------------------

## Plays every affordable card in hand each turn, then ends the turn. Used
## by both integration tests below as the "win" strategy; the defeat test
## uses no strategy at all (never plays a card).
func _play_all_cards_until_decided(battle: BattleState, max_rounds: int) -> int:
	var rounds := 0
	while battle.outcome() == "ongoing" and rounds < max_rounds:
		var hand_size: int = battle.hand().size()
		for i in range(hand_size - 1, -1, -1):
			if battle.outcome() != "ongoing":
				break
			battle.play_card(i)
		if battle.outcome() == "ongoing":
			battle.end_turn()
			rounds += 1
	return rounds


func _test_integration_full_run_reaches_victory(check: Callable) -> void:
	# Seed 9 re-found by search after Wave 4a's 32-card pool / 9-enemy roster
	# / 10-card starter deck landed (the old seed 568 no longer clears the
	# run against the new, tougher general enemies). With an alternating
	# choose(0)/skip(-1) reward policy and a "spend everything each turn"
	# battle strategy, this seed clears all 9 encounters (including the
	# boss) and picks up 2 relics along the way — exercising choose_reward
	# (both a pick and a skip), relic grants, hp/san carryover, and the
	# boss/victory rule, all through RunState's public seam only.
	var run := _new_run(9)
	var starting_size: int = run.deck_ids().size()
	var reward_pick_next := true

	while run.run_outcome() == "ongoing":
		var battle := run.begin_battle()
		check.call(battle != null, "integration/victory: begin_battle() succeeds at encounter %d (last_errors: %s)" % [run.encounter_index(), str(run.last_errors())])
		if battle == null:
			break
		var rounds := _play_all_cards_until_decided(battle, 20)
		check.call(battle.outcome() == "victory", "integration/victory: encounter %d (enemy '%s') is won within %d rounds (got outcome=%s)" % [run.encounter_index(), run.current_enemy_id(), 20, battle.outcome()])
		if battle.outcome() != "victory":
			break

		var settle: Dictionary = run.settle_battle(battle)
		if run.run_outcome() != "ongoing":
			break

		var rewards: Array = settle.get("rewards", [])
		if not rewards.is_empty():
			if reward_pick_next:
				run.choose_reward(0)
			else:
				run.choose_reward(-1)
			reward_pick_next = not reward_pick_next

		run.advance()

	check.call(run.run_outcome() == "victory", "integration/victory: seed 9 clears the full 9-encounter run (got run_outcome=%s at encounter %d)" % [run.run_outcome(), run.encounter_index()])
	check.call(run.player_hp() > 0, "integration/victory: player survives with hp > 0 (got %d)" % run.player_hp())
	check.call(run.relics().size() == 2, "integration/victory: exactly 2 relics were picked up along the way (got %d: %s)" % [run.relics().size(), str(run.relics())])
	check.call(run.deck_ids().size() > starting_size, "integration/victory: at least one reward was chosen into the deck (deck size %d > starting %d)" % [run.deck_ids().size(), starting_size])


func _test_integration_full_run_reaches_defeat(check: Callable) -> void:
	# Seed 555: never playing a card or blocking drains the player's hp to 0
	# well within 15 rounds against any of the 3 non-boss enemies, so this
	# reliably ends the run in defeat on encounter 1 regardless of which
	# enemy the seed happens to roll.
	var run := _new_run(555)
	var battle := run.begin_battle()
	check.call(battle != null, "integration/defeat: begin_battle() succeeds (last_errors: %s)" % str(run.last_errors()))

	var rounds := _play_no_cards_until_decided(battle, 20)
	check.call(battle.outcome() == "defeat", "integration/defeat: seed 555's encounter 1 (enemy '%s') ends in defeat within %d rounds (got outcome=%s after %d rounds)" % [run.current_enemy_id(), 20, battle.outcome(), rounds])

	var settle: Dictionary = run.settle_battle(battle)
	check.call(run.run_outcome() == "defeat", "integration/defeat: the run ends in defeat (got %s)" % run.run_outcome())
	check.call((settle.get("rewards", []) as Array).is_empty(), "integration/defeat: no rewards on a defeat settle")
	check.call(run.player_hp() <= 0, "integration/defeat: player_hp() <= 0 (got %d)" % run.player_hp())


func _play_no_cards_until_decided(battle: BattleState, max_rounds: int) -> int:
	var rounds := 0
	while battle.outcome() == "ongoing" and rounds < max_rounds:
		battle.end_turn()
		rounds += 1
	return rounds
