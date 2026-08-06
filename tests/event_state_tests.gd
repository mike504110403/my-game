extends RefCounted
## Unit + integration tests for src/events/event_state.gd, run from
## tests/run_tests.gd (single test entry point, no separate `-s` target).
##
## Style matches the old battle_state_tests.gd: each test calls the shared
## `check` Callable (bound to the runner's _check) with (condition, message).
##
## P3 test-decouple (see .claude/briefs/p3-test-decouple.md): every event/
## ending id below is a SYNTHETIC fixture graph injected directly into the
## live EventDB autoload singleton (db._events / db._event_order — the same
## white-box seam run_tests.gd's own EventDB section and this file's
## gating-priority test already used pre-decouple), never data/events.json's
## real P1 placeholder or P3 content. _install_fixtures() builds the whole
## graph once at the top of run(); _db().reload() restores the real on-disk
## data once at the very bottom, so every test file that runs after this one
## still sees real content. No individual test below calls reload() itself
## anymore (that used to happen mid-file in the gating-priority test — moved
## to the single end-of-run() call so it can't wipe the fixture graph out
## from under a later test in this same file).
##
## The synthetic chain mirrors the shape of the old real-content chain (not
## its ids):
##   ev_fx_start   -> run_to_light (hp-loss) / search (add_item+set_flag) -> ev_fx_alley
##   ev_fx_alley   -> search_again (set_flag, loops) / door (item gate,
##                 remove_item) / wait (flag gate) / avoid (not_flag gate,
##                 san-loss) / listen (san-loss, loops) / pry_door (hp-loss,
##                 loops) -> ev_fx_ritual (listen/pry_door loop back to
##                 ev_fx_alley itself, mirroring the real graph's resource-
##                 draining loop)
##   ev_fx_ritual  -> insight (san_max gate) / pray (san_min gate, san heal) /
##                 scrape (hp-loss) -> ev_fx_finale
##   ev_fx_finale  -> rest (hp heal, loops) / accept -> ending "ending_fx_calm" /
##                 grapple (hp+san-loss, declares ending_fx_calm — the S3
##                 priority-interleave regression peg)
##   ev_madness_onset -> succumb -> ending "ending_fx_madness"
## ev_madness_onset / ending_death are EventState's hardcoded forced-
## transition target ids (MADNESS_ONSET_EVENT_ID / DEATH_ENDING_ID) — engine-
## fixed vocabulary, not narrative content, so _install_fixtures() injects/
## overwrites them itself rather than relying on whatever's on disk (which
## may not even define them under the acceptance-criterion-3 minimal-
## events.json swap).
## setup_run()'s entry_event config lets every test jump straight to the
## event under test instead of always walking the chain from ev_fx_start.

const EventState := preload("res://src/events/event_state.gd")


func run(check: Callable) -> void:
	_install_fixtures(_db())

	_test_setup_defaults(check)
	_test_setup_custom_config(check)
	_test_setup_unknown_key_rejected(check)
	_test_setup_max_hp_not_positive_rejected(check)
	_test_setup_start_hp_exceeds_max_hp_rejected(check)
	_test_setup_max_san_not_positive_rejected(check)
	_test_setup_start_san_exceeds_max_san_rejected(check)
	_test_setup_start_san_negative_rejected(check)
	_test_setup_start_items_non_array_rejected(check)
	_test_setup_start_items_non_string_entry_rejected(check)
	_test_setup_entry_event_unknown_rejected(check)
	_test_setup_reentry_fully_resets(check)

	_test_gate_san_max_hides_choice(check)
	_test_gate_san_min_disables_choice(check)
	_test_gate_item_disables_choice(check)
	_test_gate_flag_disables_choice(check)
	_test_gate_not_flag_disables_choice(check)

	_test_effect_hp_loss_clamped_at_zero(check)
	_test_effect_hp_heal_clamped_at_max(check)
	_test_effect_san_loss_clamped_at_zero(check)
	_test_effect_san_heal_clamped_at_max(check)
	_test_effect_add_item(check)
	_test_effect_remove_item(check)
	_test_effect_set_flag(check)
	_test_effect_goto_advances_current_event(check)
	_test_effect_ending_sets_outcome(check)

	_test_forced_death_on_hp_zero_overrides_declared_goto(check)
	_test_forced_madness_on_san_zero_overrides_declared_goto(check)
	_test_in_madness_flag_prevents_retrigger(check)

	_test_encounter_count_increments_on_success_only(check)
	_test_choose_rejects_after_already_ended(check)
	_test_choose_rejects_disabled_choice_state_unchanged(check)
	_test_choose_rejects_negative_index(check)
	_test_choose_rejects_out_of_range_index(check)

	_test_current_event_deep_copy_independence(check)
	_test_current_event_empty_once_ended(check)
	_test_items_returns_copy_not_internal_state(check)
	_test_flags_returns_copy_not_internal_state(check)

	_test_priority_hp_before_san_when_both_hit_zero(check)
	_test_priority_forced_death_overrides_declared_ending(check)
	_test_priority_forced_madness_overrides_declared_ending(check)

	_test_add_item_deduplicates_existing_item(check)
	_test_setup_run_failure_does_not_pollute_existing_state(check)
	_test_choose_rejects_hidden_choice_state_unchanged(check)
	_test_gate_priority_order_san_then_item_then_flag_then_not_flag(check)

	_test_integration_walkthrough_normal_ending(check)
	_test_integration_walkthrough_death_ending(check)
	_test_integration_walkthrough_madness_ending(check)

	_test_setup_insight_always_rejects_non_bool(check)
	_test_setup_foresight_charges_rejects_negative(check)
	_test_setup_foresight_charges_rejects_non_int(check)
	_test_setup_defaults_insight_always_false_and_no_charges(check)
	_test_insight_always_lifts_san_max_hiding(check)
	_test_insight_always_false_does_not_change_existing_gate_behavior(check)

	_test_peek_no_charges_rejected(check)
	_test_peek_success_returns_summary_and_consumes_charge(check)
	_test_peek_repeated_on_same_choice_each_consumes_its_own_charge(check)
	_test_peek_zero_charges_after_exhausted_rejected(check)
	_test_peek_does_not_mutate_state(check)
	_test_peek_invalid_index_rejected_charge_unchanged(check)
	_test_peek_disabled_choice_rejected_charge_unchanged(check)
	_test_peek_hidden_choice_rejected_charge_unchanged(check)
	_test_peek_summary_never_reveals_transition_target(check)
	_test_peek_rejected_after_run_ended(check)

	_db().reload()


func _db() -> Node:
	# Untyped return on purpose — see the matching fixture-access helpers in
	# run_tests.gd / event_peek_ui_tests.gd for why a static type can't be
	# inferred for the EventDB singleton fetched this way from a non-main
	# entry script.
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


## Injects the synthetic fixture graph described in this file's header
## directly into the live EventDB singleton's loaded dictionaries — same
## technique run_tests.gd's own EventDB section and the (pre-decouple)
## gating-priority test used. Only ADDS new fixture ids (never clears/
## replaces the real content already loaded), except for ev_madness_onset /
## ending_death which it deliberately overwrites since EventState hardcodes
## those two ids as its forced-transition targets and this file's tests must
## not depend on whatever real content happens to define them as.
func _install_fixtures(db) -> void:
	db._events["ev_fx_start"] = {
		"id": "ev_fx_start",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "run_to_light", "text_key": "fx.choice.text", "effects": {"hp": -15, "goto": "ev_fx_alley"}},
			{"id": "search", "text_key": "fx.choice.text", "effects": {"add_item": "fx_key", "set_flag": "fx_searched", "goto": "ev_fx_alley"}},
		],
	}
	# Prepended, not appended (same technique main_menu_open_apply_tests.gd's
	# _install_fixtures() uses) — makes ev_fx_start EventDB.all_events()[0],
	# so "no entry_event config defaults to the first loaded event" is a rule
	# THIS file's own fixture graph proves, not something borrowed from
	# whatever real content happens to load first. Review fix F1: the
	# previous version computed the expected default-entry id via
	# _db().all_events()[0] at assertion time too — the same formula the
	# production code itself uses (event_state.gd's setup_run(), which reads
	# all_events()[0] when entry_event is absent) — so a reversed-order
	# mutation of all_events() was invisible to this file (both sides of the
	# assertion flipped together) and only caught by content tests. Hardcoding
	# "ev_fx_start" below restores this file's own coverage of that rule.
	db._event_order.insert(0, "ev_fx_start")

	db._events["ev_fx_alley"] = {
		"id": "ev_fx_alley",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "search_again", "text_key": "fx.choice.text", "effects": {"set_flag": "fx_searched", "goto": "ev_fx_alley"}},
			{"id": "door", "text_key": "fx.choice.text", "requires": {"item": "fx_key"}, "effects": {"remove_item": "fx_key", "goto": "ev_fx_ritual"}},
			{"id": "wait", "text_key": "fx.choice.text", "requires": {"flag": "fx_searched"}, "effects": {"goto": "ev_fx_ritual"}},
			{"id": "avoid", "text_key": "fx.choice.text", "requires": {"not_flag": "fx_searched"}, "effects": {"san": -10, "goto": "ev_fx_ritual"}},
			{"id": "listen", "text_key": "fx.choice.text", "effects": {"san": -5, "goto": "ev_fx_alley"}},
			{"id": "pry_door", "text_key": "fx.choice.text", "effects": {"hp": -5, "goto": "ev_fx_alley"}},
		],
	}
	db._event_order.append("ev_fx_alley")

	db._events["ev_fx_ritual"] = {
		"id": "ev_fx_ritual",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "insight", "text_key": "fx.choice.text", "requires": {"san_max": 20}, "effects": {"goto": "ev_fx_finale"}},
			{"id": "pray", "text_key": "fx.choice.text", "requires": {"san_min": 25}, "effects": {"san": 5, "goto": "ev_fx_finale"}},
			{"id": "scrape", "text_key": "fx.choice.text", "effects": {"hp": -20, "goto": "ev_fx_finale"}},
		],
	}
	db._event_order.append("ev_fx_ritual")

	db._events["ev_fx_finale"] = {
		"id": "ev_fx_finale",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "rest", "text_key": "fx.choice.text", "effects": {"hp": 999, "goto": "ev_fx_finale"}},
			{"id": "accept", "text_key": "fx.choice.text", "effects": {"ending": "ending_fx_calm"}},
			{"id": "grapple", "text_key": "fx.choice.text", "effects": {"hp": -30, "san": -30, "ending": "ending_fx_calm"}},
		],
	}
	db._event_order.append("ev_fx_finale")

	# Required engine id (EventState.MADNESS_ONSET_EVENT_ID) — overwritten
	# regardless of what's on disk so the forced-madness transition target
	# always resolves under this file's synthetic graph, even against a
	# swapped minimal events.json (acceptance criterion 3).
	db._events["ev_madness_onset"] = {
		"id": "ev_madness_onset",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "succumb", "text_key": "fx.choice.text", "effects": {"ending": "ending_fx_madness"}},
		],
	}
	if not db._event_order.has("ev_madness_onset"):
		db._event_order.append("ev_madness_onset")


func _new_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _new_state(config: Dictionary = {}, seed_value: int = 1) -> EventState:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(seed_value), config)
	if not errors.is_empty():
		push_error("test helper: setup_run() failed unexpectedly: %s" % str(errors))
	return state


func _choice_index(event: Dictionary, choice_id: String) -> int:
	var choices: Array = event.get("choices", [])
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == choice_id:
			return i
	return -1


# ---------------------------------------------------------------------------
# setup_run()
# ---------------------------------------------------------------------------

func _test_setup_defaults(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1))
	check.call(errors.is_empty(), "setup_run() with no config returns no errors (got: %s)" % str(errors))
	check.call(state.hp() == 70 and state.max_hp() == 70, "default hp/max_hp is 70/70")
	check.call(state.san() == 50 and state.max_san() == 50, "default san/max_san is 50/50")
	check.call(state.items().is_empty(), "default items() is empty")
	check.call(state.flags().is_empty(), "default flags() is empty")
	check.call(state.outcome() == "", "default outcome() is empty (ongoing)")
	check.call(state.encounter_count() == 0, "default encounter_count() is 0")
	# Hardcoded to the fixture id (review fix F1) rather than computed via
	# _db().all_events()[0] — _install_fixtures() prepends ev_fx_start to
	# db._event_order so it IS all_events()[0] here, and asserting the same
	# formula the production code (event_state.gd's setup_run()) uses to
	# compute this value would make the assertion self-referential: a
	# regression that reverses all_events()'s order would flip both sides of
	# the check together and stay invisible to this file.
	check.call(String(state.current_event().get("id", "")) == "ev_fx_start", "default entry event is the first event in EventDB.all_events() ('ev_fx_start')")


func _test_setup_custom_config(check: Callable) -> void:
	var state := _new_state({
		"start_hp": 30, "max_hp": 40,
		"start_san": 10, "max_san": 20,
		"start_items": ["brass_key"],
		"entry_event": "ev_fx_ritual",
	})
	check.call(state.hp() == 30 and state.max_hp() == 40, "custom start_hp/max_hp applied")
	check.call(state.san() == 10 and state.max_san() == 20, "custom start_san/max_san applied")
	check.call(state.items() == ["brass_key"], "custom start_items applied")
	check.call(String(state.current_event().get("id", "")) == "ev_fx_ritual", "custom entry_event applied")


func _test_setup_unknown_key_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"bogus_key": 1})
	check.call(not errors.is_empty(), "setup_run() with an unknown config key returns a non-empty error list")


func _test_setup_max_hp_not_positive_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"max_hp": 0})
	check.call(not errors.is_empty(), "setup_run() config: max_hp <= 0 is rejected")


func _test_setup_start_hp_exceeds_max_hp_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"max_hp": 10, "start_hp": 20})
	check.call(not errors.is_empty(), "setup_run() config: start_hp > max_hp is rejected")


func _test_setup_max_san_not_positive_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"max_san": -1})
	check.call(not errors.is_empty(), "setup_run() config: max_san <= 0 is rejected")


func _test_setup_start_san_exceeds_max_san_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"max_san": 10, "start_san": 20})
	check.call(not errors.is_empty(), "setup_run() config: start_san > max_san is rejected")


func _test_setup_start_san_negative_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"start_san": -5})
	check.call(not errors.is_empty(), "setup_run() config: negative start_san is rejected")


func _test_setup_start_items_non_array_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"start_items": "brass_key"})
	check.call(not errors.is_empty(), "setup_run() config: non-Array start_items is rejected")


func _test_setup_start_items_non_string_entry_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"start_items": [1, 2]})
	check.call(not errors.is_empty(), "setup_run() config: non-String start_items entries are rejected")


func _test_setup_entry_event_unknown_rejected(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"entry_event": "does_not_exist"})
	check.call(not errors.is_empty(), "setup_run() config: unknown entry_event is rejected")


## setup_run() called again on an already-used instance must be a complete
## reset, not a merge with leftover state from the first run.
func _test_setup_reentry_fully_resets(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var search_index := _choice_index(state.current_event(), "search")
	state.choose(search_index)
	check.call(state.items().size() == 1 and state.encounter_count() == 1, "setup: first run advanced state before re-entry (sanity check on the test itself)")

	var errors: Array = state.setup_run(_new_rng(2), {"start_hp": 50})
	check.call(errors.is_empty(), "second setup_run() call succeeds")
	check.call(state.items().is_empty(), "setup_run() re-entry clears items()")
	check.call(state.flags().is_empty(), "setup_run() re-entry clears flags()")
	check.call(state.encounter_count() == 0, "setup_run() re-entry resets encounter_count() to 0")
	check.call(state.outcome() == "", "setup_run() re-entry resets outcome() to empty")
	check.call(state.hp() == 50, "setup_run() re-entry applies the new config's start_hp")
	# Hardcoded (review fix F1, same rationale as _test_setup_defaults()
	# above) — the second setup_run() call above doesn't pass entry_event
	# either, so it resets to all_events()[0], which _install_fixtures()'s
	# db._event_order.insert(0, "ev_fx_start") guarantees is "ev_fx_start".
	check.call(String(state.current_event().get("id", "")) == "ev_fx_start", "setup_run() re-entry resets current event back to the default entry event ('ev_fx_start')")


# ---------------------------------------------------------------------------
# Gating (current_event()'s visible/enabled/locked_reason)
# ---------------------------------------------------------------------------

## MAJOR mutation target (brief acceptance criterion 3, ★1): removing the
## san_max hide-check in EventState._evaluate_choice() turns this red — the
## 'insight' choice on ev_fx_ritual would then also show up (visible=true) at
## high SAN, when it must only ever be visible at san <= 20.
func _test_gate_san_max_hides_choice(check: Callable) -> void:
	var low_san := _new_state({"entry_event": "ev_fx_ritual", "start_san": 10})
	var insight_low: Dictionary = low_san.current_event().get("choices", [])[_choice_index(low_san.current_event(), "insight")]
	check.call(bool(insight_low.get("visible", false)), "gate san_max: 'insight' is visible at san (10) <= san_max (20)")

	var high_san := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30})
	var insight_high: Dictionary = high_san.current_event().get("choices", [])[_choice_index(high_san.current_event(), "insight")]
	check.call(not bool(insight_high.get("visible", true)), "gate san_max: 'insight' is hidden at san (30) > san_max (20)")


func _test_gate_san_min_disables_choice(check: Callable) -> void:
	var low_san := _new_state({"entry_event": "ev_fx_ritual", "start_san": 10})
	var pray_low: Dictionary = low_san.current_event().get("choices", [])[_choice_index(low_san.current_event(), "pray")]
	check.call(bool(pray_low.get("visible", false)) and not bool(pray_low.get("enabled", true)), "gate san_min: 'pray' is visible but disabled at san (10) < san_min (25)")
	check.call(String(pray_low.get("locked_reason", "")) == "ui.event.locked_san", "gate san_min: locked_reason is ui.event.locked_san")

	var high_san := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30})
	var pray_high: Dictionary = high_san.current_event().get("choices", [])[_choice_index(high_san.current_event(), "pray")]
	check.call(bool(pray_high.get("enabled", false)), "gate san_min: 'pray' is enabled at san (30) >= san_min (25)")


func _test_gate_item_disables_choice(check: Callable) -> void:
	var without_key := _new_state({"entry_event": "ev_fx_alley"})
	var door_without: Dictionary = without_key.current_event().get("choices", [])[_choice_index(without_key.current_event(), "door")]
	check.call(bool(door_without.get("visible", false)) and not bool(door_without.get("enabled", true)), "gate item: 'door' is visible but disabled without fx_key")
	check.call(String(door_without.get("locked_reason", "")) == "ui.event.locked_item", "gate item: locked_reason is ui.event.locked_item")

	var with_key := _new_state({"entry_event": "ev_fx_alley", "start_items": ["fx_key"]})
	var door_with: Dictionary = with_key.current_event().get("choices", [])[_choice_index(with_key.current_event(), "door")]
	check.call(bool(door_with.get("enabled", false)), "gate item: 'door' is enabled with fx_key")


func _test_gate_flag_disables_choice(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley"})
	var wait_before: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "wait")]
	check.call(not bool(wait_before.get("enabled", true)), "gate flag: 'wait' is disabled before the 'fx_searched' flag is set")
	check.call(String(wait_before.get("locked_reason", "")) == "ui.event.locked_flag", "gate flag: locked_reason is ui.event.locked_flag")

	state.choose(_choice_index(state.current_event(), "search_again"))
	check.call(state.flags().has("fx_searched"), "gate flag: 'search_again' set the 'fx_searched' flag (loops back to ev_fx_alley)")
	var wait_after: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "wait")]
	check.call(bool(wait_after.get("enabled", false)), "gate flag: 'wait' is enabled once the 'fx_searched' flag is set")


func _test_gate_not_flag_disables_choice(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley"})
	var avoid_before: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "avoid")]
	check.call(bool(avoid_before.get("enabled", false)), "gate not_flag: 'avoid' is enabled before the 'fx_searched' flag is set")

	state.choose(_choice_index(state.current_event(), "search_again"))
	var avoid_after: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "avoid")]
	check.call(not bool(avoid_after.get("enabled", true)), "gate not_flag: 'avoid' is disabled once the 'fx_searched' flag is set")
	check.call(String(avoid_after.get("locked_reason", "")) == "ui.event.locked_flag", "gate not_flag: locked_reason is ui.event.locked_flag")


# ---------------------------------------------------------------------------
# Effects
# ---------------------------------------------------------------------------

func _test_effect_hp_loss_clamped_at_zero(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "start_hp": 10, "max_hp": 70})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "run_to_light"))
	check.call(result.get("ok", false), "effect hp: choosing 'run_to_light' succeeds")
	check.call(state.hp() == 0, "effect hp: loss of 15 from start_hp 10 clamps at 0, not negative")
	check.call(int(result.get("applied", {}).get("hp_delta", 1)) == -10, "effect hp: applied.hp_delta reports the actual clamped delta (-10, not -15)")


func _test_effect_hp_heal_clamped_at_max(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale", "start_hp": 65, "max_hp": 70})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "rest"))
	check.call(state.hp() == 70, "effect hp: heal of 999 clamps at max_hp (70), not overshooting")
	check.call(int(result.get("applied", {}).get("hp_delta", -1)) == 5, "effect hp: applied.hp_delta reports the actual clamped delta (+5, not +999)")


func _test_effect_san_loss_clamped_at_zero(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "start_san": 5, "max_san": 50})
	# 'avoid' requires not_flag('fx_searched'), which holds by default at entry.
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "avoid"))
	check.call(result.get("ok", false), "effect san: choosing 'avoid' succeeds")
	check.call(state.san() == 0, "effect san: loss of 10 from start_san 5 clamps at 0, not negative")


func _test_effect_san_heal_clamped_at_max(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_san": 48, "max_san": 50})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "pray"))
	check.call(state.san() == 50, "effect san: heal of 5 from san 48 clamps at max_san (50), not overshooting")
	check.call(int(result.get("applied", {}).get("san_delta", -1)) == 2, "effect san: applied.san_delta reports the actual clamped delta (+2, not +5)")


func _test_effect_add_item(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "search"))
	check.call(state.items().has("fx_key"), "effect add_item: 'search' adds fx_key to items()")
	check.call(String(result.get("applied", {}).get("added_item", "")) == "fx_key", "effect add_item: applied.added_item reports 'fx_key'")


func _test_effect_remove_item(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "start_items": ["fx_key"]})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "door"))
	check.call(not state.items().has("fx_key"), "effect remove_item: 'door' removes fx_key from items()")
	check.call(String(result.get("applied", {}).get("removed_item", "")) == "fx_key", "effect remove_item: applied.removed_item reports 'fx_key'")


func _test_effect_set_flag(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "search"))
	check.call(state.flags().has("fx_searched"), "effect set_flag: 'search' sets the 'fx_searched' flag")
	check.call(String(result.get("applied", {}).get("set_flag", "")) == "fx_searched", "effect set_flag: applied.set_flag reports 'fx_searched'")


func _test_effect_goto_advances_current_event(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	state.choose(_choice_index(state.current_event(), "run_to_light"))
	check.call(String(state.current_event().get("id", "")) == "ev_fx_alley", "effect goto: 'run_to_light' advances current_event() to 'ev_fx_alley'")


func _test_effect_ending_sets_outcome(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale"})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "accept"))
	check.call(state.outcome() == "ending_fx_calm", "effect ending: 'accept' sets outcome() to 'ending_fx_calm'")
	check.call(String(result.get("outcome", "")) == "ending_fx_calm", "effect ending: choose()'s returned outcome matches state.outcome()")


# ---------------------------------------------------------------------------
# Forced transitions (settlement order: hp/san adjust -> item/flag ->
# forced transition check -> declared transition, only if no forced one fired)
# ---------------------------------------------------------------------------

## MAJOR mutation target (brief acceptance criterion 3, ★2): removing the
## hp<=0 forced-death check in EventState._resolve_transition() turns this
## red — the run would instead follow 'scrape's declared goto to ev_fx_finale
## with outcome() still empty, instead of ending at "ending_death".
func _test_forced_death_on_hp_zero_overrides_declared_goto(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_hp": 15, "max_hp": 70})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "scrape"))
	check.call(state.hp() == 0, "forced death: hp clamps to 0 from the -20 hp effect")
	check.call(state.outcome() == "ending_death", "forced death: outcome() becomes 'ending_death', not 'ev_fx_finale' (scrape's declared goto)")
	check.call(String(result.get("applied", {}).get("transition", "")) == "forced_death", "forced death: applied.transition reports 'forced_death'")
	check.call(state.current_event().is_empty(), "forced death: current_event() is empty once the run has ended")


func _test_forced_madness_on_san_zero_overrides_declared_goto(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "start_san": 5, "max_san": 50})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "avoid"))
	check.call(state.san() == 0, "forced madness: san clamps to 0 from the -10 san effect")
	check.call(state.outcome() == "", "forced madness: run is not yet ended (madness is an event, not an ending)")
	check.call(String(state.current_event().get("id", "")) == "ev_madness_onset", "forced madness: current_event() becomes 'ev_madness_onset', not 'ev_fx_ritual' (avoid's declared goto)")
	check.call(state.flags().has("in_madness"), "forced madness: 'in_madness' flag is set")
	check.call(String(result.get("applied", {}).get("transition", "")) == "forced_madness", "forced madness: applied.transition reports 'forced_madness'")


## Once in_madness is set, staying at san==0 must not keep re-forcing a goto
## back to ev_madness_onset — the choice's own declared transition
## (ev_madness_onset's only choice, 'succumb', declares ending_fx_madness) must
## fire normally instead of looping forever.
func _test_in_madness_flag_prevents_retrigger(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "start_san": 5, "max_san": 50})
	state.choose(_choice_index(state.current_event(), "avoid"))
	check.call(String(state.current_event().get("id", "")) == "ev_madness_onset", "in_madness guard: setup — run is at ev_madness_onset with san 0")

	var result: Dictionary = state.choose(_choice_index(state.current_event(), "succumb"))
	check.call(state.outcome() == "ending_fx_madness", "in_madness guard: 'succumb' reaches its declared ending 'ending_fx_madness' instead of re-forcing madness")
	check.call(String(result.get("applied", {}).get("transition", "")) == "ending", "in_madness guard: applied.transition reports a normal 'ending', not another 'forced_madness'")


# ---------------------------------------------------------------------------
# encounter_count / reject paths
# ---------------------------------------------------------------------------

func _test_encounter_count_increments_on_success_only(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	check.call(state.encounter_count() == 0, "encounter_count: starts at 0")
	state.choose(_choice_index(state.current_event(), "run_to_light"))
	check.call(state.encounter_count() == 1, "encounter_count: +1 after one successful choose()")
	state.choose(999)
	check.call(state.encounter_count() == 1, "encounter_count: unaffected by a rejected (invalid index) choose() call")


func _test_choose_rejects_after_already_ended(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale"})
	state.choose(_choice_index(state.current_event(), "accept"))
	check.call(state.outcome() == "ending_fx_calm", "already-ended: setup — run has ended at ending_fx_calm")

	var count_before := state.encounter_count()
	var result: Dictionary = state.choose(0)
	check.call(not result.get("ok", true), "already-ended: choose() after the run ended returns ok:false")
	check.call(String(result.get("reason", "")) == "already_ended", "already-ended: reason is 'already_ended'")
	check.call(state.outcome() == "ending_fx_calm", "already-ended: outcome() is unchanged by the rejected call")
	check.call(state.encounter_count() == count_before, "already-ended: encounter_count() is unchanged by the rejected call")


## MAJOR mutation target (brief acceptance criterion 3, ★3): removing the
## "not enabled -> reject" check at the top of EventState.choose() turns
## this red — a disabled/locked choice (here 'door' without fx_key)
## would then silently execute its effects instead of being refused.
func _test_choose_rejects_disabled_choice_state_unchanged(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley"})
	var door_index := _choice_index(state.current_event(), "door")
	var items_before := state.items()
	var event_before := String(state.current_event().get("id", ""))
	var count_before := state.encounter_count()

	var result: Dictionary = state.choose(door_index)
	check.call(not result.get("ok", true), "disabled choice: choosing a locked choice ('door' without fx_key) returns ok:false")
	check.call(String(result.get("reason", "")) == "choice_unavailable", "disabled choice: reason is 'choice_unavailable'")
	check.call(state.items() == items_before, "disabled choice: items() is unchanged by the rejected call")
	check.call(String(state.current_event().get("id", "")) == event_before, "disabled choice: current_event() is unchanged by the rejected call")
	check.call(state.encounter_count() == count_before, "disabled choice: encounter_count() is unchanged by the rejected call")


func _test_choose_rejects_negative_index(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var result: Dictionary = state.choose(-1)
	check.call(not result.get("ok", true), "invalid index: choose(-1) returns ok:false")
	check.call(String(result.get("reason", "")) == "invalid_index", "invalid index: reason is 'invalid_index' for a negative index")
	check.call(state.encounter_count() == 0, "invalid index: encounter_count() unaffected by choose(-1)")


func _test_choose_rejects_out_of_range_index(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var result: Dictionary = state.choose(999)
	check.call(not result.get("ok", true), "invalid index: choose(999) returns ok:false")
	check.call(String(result.get("reason", "")) == "invalid_index", "invalid index: reason is 'invalid_index' for an out-of-range index")


# ---------------------------------------------------------------------------
# Deep copy / current_event() lifecycle
# ---------------------------------------------------------------------------

func _test_current_event_deep_copy_independence(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var event: Dictionary = state.current_event()
	event["id"] = "polluted"
	(event["choices"] as Array).clear()

	var refetched: Dictionary = state.current_event()
	check.call(String(refetched.get("id", "")) == "ev_fx_start", "current_event(): mutating a returned dict's id does not affect the next call")
	check.call(not (refetched.get("choices", []) as Array).is_empty(), "current_event(): clearing a returned dict's choices array does not affect the next call")


func _test_current_event_empty_once_ended(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale"})
	state.choose(_choice_index(state.current_event(), "accept"))
	check.call(state.current_event().is_empty(), "current_event() returns {} once the run has ended")


## MAJOR mutation target (review MAJOR 2): items() must return a copy, not
## the internal _items array — reverting items() to `return _items` turns
## this red.
func _test_items_returns_copy_not_internal_state(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "start_items": ["fx_key"]})
	var items := state.items()
	items.append("polluted")
	items.clear()
	check.call(state.items() == ["fx_key"], "items(): mutating the returned array does not affect the next items() call")


## Companion to the above for flags(). flags() already builds a fresh array
## every call (see its implementation), so this is a regression guard
## against that changing to `return _flags.keys()` directly in the future.
func _test_flags_returns_copy_not_internal_state(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley"})
	state.choose(_choice_index(state.current_event(), "search_again"))
	check.call(state.flags().has("fx_searched"), "flags(): setup — 'fx_searched' flag is set before the mutation attempt")

	var flags := state.flags()
	flags.append("polluted")
	flags.clear()
	check.call(state.flags().has("fx_searched") and not state.flags().has("polluted"), "flags(): mutating the returned array does not affect the next flags() call")


# ---------------------------------------------------------------------------
# S3: forced-transition / declared-transition interleave priority (fix
# brief item 3). All three use ev_fx_finale's 'grapple' choice (effects: hp
# -30, san -30, ending: "ending_fx_calm") as the shared regression peg — its
# declared "ending" only fires when NEITHER resource hits zero, so tuning
# start_hp/start_san/max_hp/max_san around the -30 deltas isolates each of
# the three priority rules below in turn. entry_event jumps straight to
# ev_fx_finale (setup_run()'s config seam, not a graph shortcut — see
# reachability_tests.gd for the real shortest-path guard) purely so these
# unit tests don't need to walk the whole chain first.
# ---------------------------------------------------------------------------

## hp==0 must win over san==0 when a single choice's effects zero both at
## once — mirrors _resolve_transition()'s documented tie-break (hp checked
## first).
func _test_priority_hp_before_san_when_both_hit_zero(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale", "start_hp": 25, "start_san": 25})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "grapple"))
	check.call(state.hp() == 0 and state.san() == 0, "priority setup: 'grapple' clamps both hp and san to 0 from start 25")
	check.call(state.outcome() == "ending_death", "priority: hp==0 wins over san==0 when both hit zero on the same choice")
	check.call(String(result.get("applied", {}).get("transition", "")) == "forced_death", "priority: applied.transition reports 'forced_death', not 'forced_madness'")


## A forced transition must override a declared "ending", not just a
## declared "goto" (the Forced transitions section above only proves the
## goto case) — forced death specifically must beat 'grapple's declared
## ending_fx_calm.
func _test_priority_forced_death_overrides_declared_ending(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale", "start_hp": 25, "start_san": 80, "max_san": 100})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "grapple"))
	check.call(state.hp() == 0, "priority setup: hp clamps to 0 from start 25")
	check.call(state.san() == 50, "priority setup: san (80 - 30) stays above 0, so only hp forces a transition")
	check.call(state.outcome() == "ending_death", "priority: forced death overrides 'grapple's declared ending 'ending_fx_calm'")
	check.call(String(result.get("applied", {}).get("transition", "")) == "forced_death", "priority: applied.transition reports 'forced_death'")


## Same rule, the madness side: forced madness must beat a declared ending
## too, not just a declared goto.
func _test_priority_forced_madness_overrides_declared_ending(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale", "start_hp": 100, "max_hp": 100, "start_san": 25})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "grapple"))
	check.call(state.hp() == 70, "priority setup: hp (100 - 30) stays above 0, so only san forces a transition")
	check.call(state.san() == 0, "priority setup: san clamps to 0 from start 25")
	check.call(state.outcome() == "", "priority: run is not ended — forced madness is an event, not 'grapple's declared ending")
	check.call(String(state.current_event().get("id", "")) == "ev_madness_onset", "priority: forced madness overrides 'grapple's declared ending 'ending_fx_calm'")
	check.call(String(result.get("applied", {}).get("transition", "")) == "forced_madness", "priority: applied.transition reports 'forced_madness'")


# ---------------------------------------------------------------------------
# Hardening batch (fix brief item 12)
# ---------------------------------------------------------------------------

func _test_add_item_deduplicates_existing_item(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "start_items": ["fx_key"]})
	var result: Dictionary = state.choose(_choice_index(state.current_event(), "search"))
	check.call(result.get("ok", false), "add_item dedup: choosing 'search' succeeds")
	check.call(state.items() == ["fx_key"], "add_item dedup: adding an already-held item does not duplicate it (items() still size 1)")


## setup_run()'s error return must leave a previously-successful run
## completely untouched — the same "state left unchanged on any illegal
## call" contract choose() already gets tested for above.
func _test_setup_run_failure_does_not_pollute_existing_state(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	state.choose(_choice_index(state.current_event(), "search"))

	var hp_before := state.hp()
	var san_before := state.san()
	var items_before := state.items()
	var flags_before := state.flags()
	var event_before := String(state.current_event().get("id", ""))
	var outcome_before := state.outcome()
	var count_before := state.encounter_count()

	var errors: Array = state.setup_run(_new_rng(99), {"bogus_key": 1})
	check.call(not errors.is_empty(), "setup_run() failure setup: an unknown config key is rejected")

	check.call(state.hp() == hp_before, "setup_run() failure: hp() is unchanged")
	check.call(state.san() == san_before, "setup_run() failure: san() is unchanged")
	check.call(state.items() == items_before, "setup_run() failure: items() is unchanged")
	check.call(state.flags() == flags_before, "setup_run() failure: flags() is unchanged")
	check.call(String(state.current_event().get("id", "")) == event_before, "setup_run() failure: current_event() is unchanged")
	check.call(state.outcome() == outcome_before, "setup_run() failure: outcome() is unchanged")
	check.call(state.encounter_count() == count_before, "setup_run() failure: encounter_count() is unchanged")


## MAJOR mutation target companion: a hidden choice (san_max gate) must be
## rejected the same way choose() rejects any other disabled choice — see
## EventState's gating design note (hidden implies enabled=false too).
func _test_choose_rejects_hidden_choice_state_unchanged(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30})
	var insight_index := _choice_index(state.current_event(), "insight")
	var insight: Dictionary = state.current_event().get("choices", [])[insight_index]
	check.call(not bool(insight.get("visible", true)), "hidden choice setup: 'insight' is hidden at san (30) > san_max (20)")

	var san_before := state.san()
	var count_before := state.encounter_count()
	var result: Dictionary = state.choose(insight_index)
	check.call(not result.get("ok", true), "hidden choice: choosing a hidden choice ('insight' at high san) returns ok:false")
	check.call(String(result.get("reason", "")) == "choice_unavailable", "hidden choice: reason is 'choice_unavailable'")
	check.call(state.san() == san_before, "hidden choice: san() is unchanged by the rejected call")
	check.call(state.encounter_count() == count_before, "hidden choice: encounter_count() is unchanged by the rejected call")


## Gating priority order (san_min > item > flag > not_flag, see EventState's
## design note) is only observable when multiple requires conditions fail
## at once — no fixture event/choice above needs that many gates together,
## so this white-box-injects a throwaway fixture event via the live EventDB
## singleton (same technique the rest of this file's _install_fixtures()
## uses) and pokes EventState's private _flags directly to fail not_flag too
## (setup_run()'s config has no way to pre-seed flags). No reload() here —
## restoring real data is _db().reload()'s job at the very end of run(), once
## every test in this file has run.
func _test_gate_priority_order_san_then_item_then_flag_then_not_flag(check: Callable) -> void:
	var db = _db()
	db._events["ev_fixture_gating_priority"] = {
		"id": "ev_fixture_gating_priority",
		"text_key": "fx.event.text",
		"choices": [{
			"id": "c",
			"text_key": "fx.choice.text",
			"requires": {"san_min": 40, "item": "missing_item", "flag": "missing_flag", "not_flag": "blocked_flag"},
			"effects": {"goto": "ev_fx_start"},
		}],
	}
	db._event_order.append("ev_fixture_gating_priority")

	# All four conditions fail -> san_min (checked first) wins.
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 1
	var state_a := EventState.new()
	var errors_a: Array = state_a.setup_run(rng_a, {"entry_event": "ev_fixture_gating_priority", "start_san": 10})
	state_a._flags["blocked_flag"] = true
	var choice_a: Array = state_a.current_event().get("choices", [])
	check.call(errors_a.is_empty() and choice_a.size() == 1, "gating priority setup (a): fixture state set up correctly")
	if choice_a.size() == 1:
		check.call(String(choice_a[0].get("locked_reason", "")) == EventState.LOCKED_SAN, "gating priority: san_min wins when san_min/item/flag/not_flag all fail")

	# san_min now satisfied (within default max_san 50) -> item (checked next) wins.
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 1
	var state_b := EventState.new()
	var errors_b: Array = state_b.setup_run(rng_b, {"entry_event": "ev_fixture_gating_priority", "start_san": 40})
	state_b._flags["blocked_flag"] = true
	var choice_b: Array = state_b.current_event().get("choices", [])
	check.call(errors_b.is_empty() and choice_b.size() == 1, "gating priority setup (b): fixture state set up correctly")
	if choice_b.size() == 1:
		check.call(String(choice_b[0].get("locked_reason", "")) == EventState.LOCKED_ITEM, "gating priority: item wins over flag/not_flag once san_min is satisfied")

	# san_min and item now satisfied -> flag (checked next, before not_flag) wins.
	var rng_c := RandomNumberGenerator.new()
	rng_c.seed = 1
	var state_c := EventState.new()
	var errors_c: Array = state_c.setup_run(rng_c, {"entry_event": "ev_fixture_gating_priority", "start_san": 40, "start_items": ["missing_item"]})
	state_c._flags["blocked_flag"] = true
	var choice_c: Array = state_c.current_event().get("choices", [])
	check.call(errors_c.is_empty() and choice_c.size() == 1, "gating priority setup (c): fixture state set up correctly")
	if choice_c.size() == 1:
		check.call(String(choice_c[0].get("locked_reason", "")) == EventState.LOCKED_FLAG, "gating priority: flag wins over not_flag once san_min and item are satisfied")


# ---------------------------------------------------------------------------
# Integration: full walkthroughs, one per ending, all through the real seam
# ---------------------------------------------------------------------------

func _test_integration_walkthrough_normal_ending(check: Callable) -> void:
	# entry_event is explicit here (unlike the pre-decouple version, which
	# relied on setup_run()'s no-config default) — the "defaults to the
	# first loaded event" rule is already covered content-agnostically by
	# _test_setup_defaults above; this test's own job is the full chain
	# walk, so it shouldn't re-couple to "whichever event happens to load
	# first" to get there.
	var state := _new_state({"entry_event": "ev_fx_start"}, 42)
	check.call(String(state.current_event().get("id", "")) == "ev_fx_start", "walkthrough (calm): starts at ev_fx_start")

	state.choose(_choice_index(state.current_event(), "search"))
	check.call(state.items().has("fx_key") and state.flags().has("fx_searched"), "walkthrough (calm): 'search' grants fx_key and sets 'fx_searched'")
	check.call(String(state.current_event().get("id", "")) == "ev_fx_alley", "walkthrough (calm): advances to ev_fx_alley")

	state.choose(_choice_index(state.current_event(), "door"))
	check.call(not state.items().has("fx_key"), "walkthrough (calm): 'door' consumes fx_key")
	check.call(String(state.current_event().get("id", "")) == "ev_fx_ritual", "walkthrough (calm): advances to ev_fx_ritual")

	var hp_before := state.hp()
	state.choose(_choice_index(state.current_event(), "scrape"))
	check.call(state.hp() == max(0, hp_before - 20), "walkthrough (calm): 'scrape' costs 20 hp")
	check.call(String(state.current_event().get("id", "")) == "ev_fx_finale", "walkthrough (calm): advances to ev_fx_finale")

	state.choose(_choice_index(state.current_event(), "accept"))
	check.call(state.outcome() == "ending_fx_calm", "walkthrough (calm): ends at 'ending_fx_calm'")
	check.call(state.encounter_count() == 4, "walkthrough (calm): encounter_count() is 4 after 4 successful choices")


func _test_integration_walkthrough_death_ending(check: Callable) -> void:
	var state := _new_state({"start_hp": 12, "entry_event": "ev_fx_ritual"}, 7)
	state.choose(_choice_index(state.current_event(), "scrape"))
	check.call(state.outcome() == "ending_death", "walkthrough (death): a low-hp 'scrape' ends the run at 'ending_death'")
	check.call(state.hp() == 0, "walkthrough (death): hp is 0 at the death ending")


func _test_integration_walkthrough_madness_ending(check: Callable) -> void:
	var state := _new_state({"start_san": 8, "entry_event": "ev_fx_alley"}, 13)
	state.choose(_choice_index(state.current_event(), "avoid"))
	check.call(String(state.current_event().get("id", "")) == "ev_madness_onset", "walkthrough (madness): a low-san 'avoid' forces the run to ev_madness_onset")

	state.choose(_choice_index(state.current_event(), "succumb"))
	check.call(state.outcome() == "ending_fx_madness", "walkthrough (madness): 'succumb' ends the run at 'ending_fx_madness'")


# ---------------------------------------------------------------------------
# P2b: insight_always / foresight_charges config + peek()
# ---------------------------------------------------------------------------

func _test_setup_insight_always_rejects_non_bool(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"insight_always": "yes"})
	check.call(not errors.is_empty(), "setup_run() rejects a non-bool 'insight_always'")


func _test_setup_foresight_charges_rejects_negative(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"foresight_charges": -1})
	check.call(not errors.is_empty(), "setup_run() rejects a negative 'foresight_charges'")


func _test_setup_foresight_charges_rejects_non_int(check: Callable) -> void:
	var state := EventState.new()
	var errors: Array = state.setup_run(_new_rng(1), {"foresight_charges": 1.5})
	check.call(not errors.is_empty(), "setup_run() rejects a non-integer 'foresight_charges'")


func _test_setup_defaults_insight_always_false_and_no_charges(check: Callable) -> void:
	var state := _new_state()
	check.call(state.foresight_charges() == 0, "default foresight_charges() is 0")
	var result: Dictionary = state.peek(0)
	check.call(not result.get("ok", true) and String(result.get("reason", "")) == "no_charges", "default run (no config) has no foresight charges to peek with")


## ★ acceptance criterion: removing insight_always's effect should turn this
## red — with it on, a choice hidden by san_max at high SAN becomes visible.
func _test_insight_always_lifts_san_max_hiding(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30, "insight_always": true})
	var insight: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "insight")]
	check.call(bool(insight.get("visible", false)), "insight_always=true: 'insight' (san_max=20) is visible even at san=30")
	check.call(bool(insight.get("enabled", false)), "insight_always=true: 'insight' is also enabled (no other requires block it)")


func _test_insight_always_false_does_not_change_existing_gate_behavior(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30, "insight_always": false})
	var insight: Dictionary = state.current_event().get("choices", [])[_choice_index(state.current_event(), "insight")]
	check.call(not bool(insight.get("visible", true)), "insight_always=false (explicit): 'insight' is still hidden at san=30 > san_max=20, same as the pre-P2b default")


func _test_peek_no_charges_rejected(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley"})
	var result: Dictionary = state.peek(0)
	check.call(not result.get("ok", true), "peek() with 0 foresight_charges is rejected")
	check.call(String(result.get("reason", "")) == "no_charges", "peek() rejection reason for 0 charges is 'no_charges'")


func _test_peek_success_returns_summary_and_consumes_charge(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 3})
	var index := _choice_index(state.current_event(), "run_to_light")
	var result: Dictionary = state.peek(index)
	check.call(result.get("ok", false), "peek() succeeds with charges remaining")
	var summary: Dictionary = result.get("summary", {})
	check.call(int(summary.get("hp_delta", 0)) == -15, "peek() summary reports 'run_to_light's hp_delta (-15) without applying it")
	check.call(String(summary.get("transition_type", "")) == "goto", "peek() summary reports transition_type 'goto' for a choice that declares goto")
	check.call(state.foresight_charges() == 2, "peek() consumes exactly one charge (3 -> 2)")
	check.call(state.hp() == 70, "peek() never applies the effect — hp is still the default 70, not 55")


## "同選項重複 peek（各扣各的）" — repeated peeks on the SAME choice each
## consume their own charge; nothing is cached or free after the first.
func _test_peek_repeated_on_same_choice_each_consumes_its_own_charge(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 3})
	var index := _choice_index(state.current_event(), "search")
	state.peek(index)
	state.peek(index)
	var third: Dictionary = state.peek(index)
	check.call(third.get("ok", false), "a third peek() on the same choice still succeeds while charges remain")
	check.call(state.foresight_charges() == 0, "three peeks on the same choice consume three separate charges (3 -> 0)")


func _test_peek_zero_charges_after_exhausted_rejected(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var index := _choice_index(state.current_event(), "search")
	state.peek(index)
	var second: Dictionary = state.peek(index)
	check.call(not second.get("ok", true), "peek() is rejected once charges are exhausted (run out mid-run, not just at 0 by default)")
	check.call(String(second.get("reason", "")) == "no_charges", "post-exhaustion peek() reason is 'no_charges'")


func _test_peek_does_not_mutate_state(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 5})
	var index := _choice_index(state.current_event(), "search")
	state.peek(index)
	check.call(state.hp() == 70 and state.san() == 50, "peek() never changes hp/san")
	check.call(state.items().is_empty(), "peek() never adds items ('search' would add fx_key if actually chosen)")
	check.call(state.flags().is_empty(), "peek() never sets flags ('search' would set 'fx_searched' if actually chosen)")
	check.call(String(state.current_event().get("id", "")) == "ev_fx_start", "peek() never advances current_event()")
	check.call(state.outcome() == "", "peek() never sets outcome()")
	check.call(state.encounter_count() == 0, "peek() never increments encounter_count() (only choose() does)")


func _test_peek_invalid_index_rejected_charge_unchanged(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 2})
	var result: Dictionary = state.peek(99)
	check.call(not result.get("ok", true) and String(result.get("reason", "")) == "invalid_index", "peek() with an out-of-range index is rejected with reason 'invalid_index'")
	check.call(state.foresight_charges() == 2, "a rejected out-of-range peek() does not consume a charge")


func _test_peek_disabled_choice_rejected_charge_unchanged(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_alley", "foresight_charges": 2})
	var index := _choice_index(state.current_event(), "door")  # requires fx_key, not held
	var result: Dictionary = state.peek(index)
	check.call(not result.get("ok", true) and String(result.get("reason", "")) == "choice_unavailable", "peek() on a disabled (item-gated) choice is rejected with reason 'choice_unavailable'")
	check.call(state.foresight_charges() == 2, "a rejected disabled-choice peek() does not consume a charge")


func _test_peek_hidden_choice_rejected_charge_unchanged(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_ritual", "start_san": 30, "foresight_charges": 2})
	var index := _choice_index(state.current_event(), "insight")  # san_max=20, hidden at san=30
	var result: Dictionary = state.peek(index)
	check.call(not result.get("ok", true) and String(result.get("reason", "")) == "choice_unavailable", "peek() on a hidden (san_max-gated) choice is rejected with reason 'choice_unavailable'")
	check.call(state.foresight_charges() == 2, "a rejected hidden-choice peek() does not consume a charge")


## ★ acceptance criterion: peek()'s summary must never reveal a transition's
## TARGET id (only its kind, "goto"/"ending") — foresight is "a sense of the
## cost", not a walkthrough. Removing the redaction would leak 'ev_fx_alley'
## here, which this test would then have to positively assert against.
func _test_peek_summary_never_reveals_transition_target(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var index := _choice_index(state.current_event(), "run_to_light")  # declares goto: "ev_fx_alley"
	var result: Dictionary = state.peek(index)
	var summary: Dictionary = result.get("summary", {})
	check.call(not summary.has("target"), "peek() summary carries no 'target' key at all")
	for value in summary.values():
		check.call(str(value) != "ev_fx_alley", "peek() summary never leaks the actual goto target id ('ev_fx_alley') through any field")


func _test_peek_rejected_after_run_ended(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_finale", "foresight_charges": 2})
	state.choose(_choice_index(state.current_event(), "accept"))
	check.call(state.outcome() == "ending_fx_calm", "peek-after-end setup: the run has ended at 'ending_fx_calm'")

	var result: Dictionary = state.peek(0)
	check.call(not result.get("ok", true) and String(result.get("reason", "")) == "already_ended", "peek() after the run has ended is rejected with reason 'already_ended'")
	check.call(state.foresight_charges() == 2, "a rejected post-end peek() does not consume a charge")
