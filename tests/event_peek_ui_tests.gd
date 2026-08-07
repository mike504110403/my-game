extends RefCounted
## Scene-level tests for scenes/event.gd's P2b peek UI, run from
## tests/run_tests.gd (same instantiation style as scene_smoke_tests.gd).
##
## P3 test-decouple (see .claude/briefs/p3-test-decouple.md): the entry
## events these tests drive through are a small synthetic fixture graph
## injected directly into the live EventDB autoload singleton
## (_install_fixtures()), never data/events.json's real content — same
## white-box seam event_state_tests.gd uses. Only two fixture events are
## needed here since this file only exercises the peek BUTTON WIRING (does a
## row get one, does its label track the charge count, does pressing it
## update the summary label and rebuild every row) — the actual peek()
## semantics (deltas, redaction, charge accounting) are event_state_tests.gd's
## job. reload() at the end of run() restores real content for whatever test
## file runs next.

const EventState := preload("res://src/events/event_state.gd")


func run(check: Callable) -> void:
	_install_fixtures(_db())

	_test_no_peek_buttons_when_zero_charges(check)
	_test_peek_buttons_appear_for_enabled_choices_only(check)
	_test_peek_button_label_shows_remaining_charges(check)
	_test_pressing_peek_shows_summary_and_updates_all_rows(check)
	_test_peek_buttons_disappear_once_charges_exhausted(check)

	_test_format_peek_summary_hp_and_san(check)
	_test_format_peek_summary_item_gain_and_loss(check)
	_test_format_peek_summary_flag(check)
	_test_format_peek_summary_ending_vs_goto(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


## ev_fx_start: two ungated (always-enabled) choices, for the "no charges ->
## no buttons" / "label reflects charge count" / "pressing peek rebuilds all
## rows" tests, none of which need any gating at all.
## ev_fx_alley: one enabled + one item-gated (disabled) choice, for the
## "only enabled choices get a peek button" test — mirrors the old real
## ev_alley's 'door' (item-gated, the only disabled choice among several).
func _install_fixtures(db) -> void:
	db._events["ev_fx_start"] = {
		"id": "ev_fx_start",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "opt_a", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_start"}},
			{"id": "opt_b", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_start"}},
		],
	}
	db._event_order.append("ev_fx_start")

	db._events["ev_fx_alley"] = {
		"id": "ev_fx_alley",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "open", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_alley"}},
			{"id": "door", "text_key": "fx.choice.text", "requires": {"item": "fx_key"}, "effects": {"goto": "ev_fx_alley"}},
		],
	}
	db._event_order.append("ev_fx_alley")


func _root() -> Node:
	return Engine.get_main_loop().root


func _instantiate_event(state: EventState) -> Node:
	EventState.active = state
	var packed: PackedScene = load("res://scenes/event.tscn")
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	return instance


func _free(instance: Node) -> void:
	_root().remove_child(instance)
	instance.free()
	EventState.active = null


func _new_state(config: Dictionary, seed_value: int = 1) -> EventState:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	state.setup_run(rng, config)
	return state


## Every choice row is an HBoxContainer (see event.gd's _rebuild_choices()
## header note); a row with no peek button has exactly 1 child (the choice
## Button itself), one with a peek button has 2.
func _row_child_counts(choices_container: VBoxContainer) -> Array:
	var counts: Array = []
	for row in choices_container.get_children():
		counts.append((row as HBoxContainer).get_child_count())
	return counts


func _test_no_peek_buttons_when_zero_charges(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start"})
	var instance := _instantiate_event(state)

	var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
	var counts := _row_child_counts(choices_container)
	check.call(counts.size() > 0, "peek UI setup: at least one choice row was built")
	for count in counts:
		check.call(int(count) == 1, "with 0 foresight_charges (default), no row has a peek button (row child count == 1, got %d)" % count)

	_free(instance)


func _test_peek_buttons_appear_for_enabled_choices_only(check: Callable) -> void:
	# ev_fx_alley: 'door' is disabled (requires fx_key, not held); the rest
	# are enabled. With charges available, only enabled choices get a peek
	# button.
	var state := _new_state({"entry_event": "ev_fx_alley", "foresight_charges": 3})
	var instance := _instantiate_event(state)

	var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
	var event: Dictionary = state.current_event()
	var choices: Array = event.get("choices", [])
	var rows := choices_container.get_children()
	check.call(rows.size() == choices.size(), "peek UI: one row built per visible choice (ev_fx_alley has no hidden choices)")

	var door_row_index := -1
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == "door":
			door_row_index = i
	check.call(door_row_index != -1, "peek UI setup: found 'door' among ev_fx_alley's choices")
	check.call((rows[door_row_index] as HBoxContainer).get_child_count() == 1, "the disabled 'door' choice gets no peek button even with charges available")

	var other_index := 0 if door_row_index != 0 else 1
	check.call((rows[other_index] as HBoxContainer).get_child_count() == 2, "an enabled choice gets a peek button when charges are available")

	_free(instance)


func _test_peek_button_label_shows_remaining_charges(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 4})
	var instance := _instantiate_event(state)

	var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
	var row: HBoxContainer = choices_container.get_child(0)
	var peek_button: Button = row.get_child(1)
	check.call(peek_button.text.find("4") != -1, "the peek button's label reflects the current charge count (4) regardless of active locale (got '%s')" % peek_button.text)

	_free(instance)


func _test_pressing_peek_shows_summary_and_updates_all_rows(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 2})
	var instance := _instantiate_event(state)

	var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
	var summary_label: Label = instance.get_node("Card/Layout/PeekSummaryLabel")
	check.call(summary_label.text == "", "peek summary label starts empty before any peek")

	instance.call("_on_peek_pressed", 0)

	check.call(summary_label.text != "", "pressing peek populates the summary label")
	check.call(state.foresight_charges() == 1, "pressing peek consumes a charge (2 -> 1)")

	for row in choices_container.get_children():
		var count: int = (row as HBoxContainer).get_child_count()
		if count == 2:
			var peek_button: Button = (row as HBoxContainer).get_child(1)
			check.call(peek_button.text.find("1") != -1, "after peeking, every remaining peek button's label reflects the new charge count (1)")

	_free(instance)


func _test_peek_buttons_disappear_once_charges_exhausted(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var instance := _instantiate_event(state)

	instance.call("_on_peek_pressed", 0)
	check.call(state.foresight_charges() == 0, "peek UI setup: charges exhausted (1 -> 0)")

	var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
	for row in choices_container.get_children():
		check.call((row as HBoxContainer).get_child_count() == 1, "once charges are exhausted, no row shows a peek button anymore")

	_free(instance)


# ---------------------------------------------------------------------------
# _format_peek_summary() — pure text assembly
# ---------------------------------------------------------------------------

func _test_format_peek_summary_hp_and_san(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var instance := _instantiate_event(state)

	var text: String = instance.call("_format_peek_summary", {"hp_delta": -15, "san_delta": 5, "add_item": "", "remove_item": "", "sets_flag": false, "transition_type": "goto"})
	check.call(text.find("-15") != -1, "peek summary includes the hp delta with its sign (-15)")
	check.call(text.find("+5") != -1, "peek summary includes a positive san delta with an explicit '+' sign")

	_free(instance)


func _test_format_peek_summary_item_gain_and_loss(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var instance := _instantiate_event(state)

	var text: String = instance.call("_format_peek_summary", {"hp_delta": 0, "san_delta": 0, "add_item": "fx_item_gained", "remove_item": "fx_item_lost", "sets_flag": false, "transition_type": "goto"})
	check.call(text.find("fx_item_gained") != -1, "peek summary mentions a gained item's id")
	check.call(text.find("fx_item_lost") != -1, "peek summary mentions a lost item's id")

	_free(instance)


func _test_format_peek_summary_flag(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var instance := _instantiate_event(state)

	var with_flag: String = instance.call("_format_peek_summary", {"hp_delta": 0, "san_delta": 0, "add_item": "", "remove_item": "", "sets_flag": true, "transition_type": "goto"})
	var without_flag: String = instance.call("_format_peek_summary", {"hp_delta": 0, "san_delta": 0, "add_item": "", "remove_item": "", "sets_flag": false, "transition_type": "goto"})
	check.call(with_flag != without_flag, "peek summary text differs depending on sets_flag")

	_free(instance)


func _test_format_peek_summary_ending_vs_goto(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_start", "foresight_charges": 1})
	var instance := _instantiate_event(state)

	var ending_text: String = instance.call("_format_peek_summary", {"hp_delta": 0, "san_delta": 0, "add_item": "", "remove_item": "", "sets_flag": false, "transition_type": "ending"})
	var goto_text: String = instance.call("_format_peek_summary", {"hp_delta": 0, "san_delta": 0, "add_item": "", "remove_item": "", "sets_flag": false, "transition_type": "goto"})
	check.call(ending_text != goto_text, "peek summary distinguishes an 'ending' transition from a 'goto' one")

	_free(instance)
