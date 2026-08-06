extends RefCounted
## Tests for scenes/event.gd's ui-card-redesign resource-change feedback:
## the pure _format_feedback() assembly function, the SAN-clamp fact (the
## label must show the actual clamped delta, never the choice's raw
## declared effect), and the FeedbackLabel visibility wiring. Run from
## tests/run_tests.gd (same instantiation style as event_peek_ui_tests.gd /
## scene_smoke_tests.gd).
##
## Same P3 test-decouple white-box seam as event_peek_ui_tests.gd
## (.claude/briefs/p3-test-decouple.md): fixture events are injected
## directly into the live EventDB autoload singleton, never data/events.json's
## real content. reload() at the end restores real content for whatever test
## file runs next.

const EventState := preload("res://src/events/event_state.gd")


func run(check: Callable) -> void:
	_install_fixtures(_db())

	_test_format_feedback_san_only(check)
	_test_format_feedback_hp_and_san_together(check)
	_test_format_feedback_empty_applied(check)
	_test_format_feedback_loss_wrapped_in_red(check)

	_test_clamp_fact_san_delta_reported_not_declared(check)

	_test_ui_feedback_visible_and_nonempty_after_choose(check)
	_test_ui_feedback_hidden_on_first_event(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


## ev_fx_fb_start: two ungated choices — 'san_hit' declares a big san loss
## (-7) for the clamp-fact test, 'noop' declares no resource effect at all
## for the "first event / no-op choice hides the label" tests.
func _install_fixtures(db) -> void:
	db._events["ev_fx_fb_start"] = {
		"id": "ev_fx_fb_start",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "san_hit", "text_key": "fx.choice.text", "effects": {"san": -7, "goto": "ev_fx_fb_start"}},
			{"id": "noop", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_fb_start"}},
		],
	}
	db._event_order.append("ev_fx_fb_start")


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


# ---------------------------------------------------------------------------
# _format_feedback() — pure text assembly (acceptance 2a)
# ---------------------------------------------------------------------------

func _test_format_feedback_san_only(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var text: String = instance.call("_format_feedback", {"hp_delta": 0, "san_delta": -7, "added_item": "", "removed_item": ""})
	check.call(text.find("7") != -1, "feedback: san-only applied includes the san magnitude (7)")
	check.call(text.find("HP") == -1 and text.find("hp") == -1, "feedback: san-only applied has no hp segment (no 'HP'/'hp' marker)")

	_free(instance)


func _test_format_feedback_hp_and_san_together(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var text: String = instance.call("_format_feedback", {"hp_delta": -5, "san_delta": -3, "added_item": "", "removed_item": ""})
	check.call(text.find("5") != -1, "feedback: hp+san applied includes the hp magnitude (5)")
	check.call(text.find("3") != -1, "feedback: hp+san applied includes the san magnitude (3)")
	check.call(text.find(" · ") != -1, "feedback: two non-empty segments are joined with ' · '")

	_free(instance)


func _test_format_feedback_empty_applied(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var text_missing_keys: String = instance.call("_format_feedback", {})
	check.call(text_missing_keys == "", "feedback: applied with no delta keys at all assembles to an empty string")

	var text_zero_keys: String = instance.call("_format_feedback", {"hp_delta": 0, "san_delta": 0, "added_item": "", "removed_item": ""})
	check.call(text_zero_keys == "", "feedback: applied with every delta key present but zero/empty also assembles to an empty string")

	_free(instance)


func _test_format_feedback_loss_wrapped_in_red(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var loss_text: String = instance.call("_format_feedback", {"hp_delta": -4, "san_delta": 0, "added_item": "", "removed_item": ""})
	var gain_text: String = instance.call("_format_feedback", {"hp_delta": 4, "san_delta": 0, "added_item": "", "removed_item": ""})
	check.call(loss_text.find("[color=") != -1, "feedback: a loss segment is wrapped in a BBCode [color=...] tag (blood-red accent)")
	check.call(gain_text.find("[color=") == -1, "feedback: a gain segment stays in the default theme color (no [color=...] wrap)")

	_free(instance)


# ---------------------------------------------------------------------------
# Clamp fact (acceptance 2b) — real EventState seam, not mocked
# ---------------------------------------------------------------------------

## SAN sitting at 2, choice declares san:-7 — the ACTUAL clamped delta must
## be -2 (san floors at 0), never the declared -7. Drives the real
## EventState.choose() (src/events/event_state.gd:435-459's clamp), then
## confirms the feedback line reflects that clamped value.
func _test_clamp_fact_san_delta_reported_not_declared(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start", "start_san": 2, "max_san": 50})
	var instance := _instantiate_event(state)

	var result: Dictionary = state.choose(0)  # 'san_hit': effects.san == -7
	check.call(result.get("ok", false), "clamp fact setup: choosing 'san_hit' succeeds")
	var applied: Dictionary = result.get("applied", {})
	check.call(int(applied.get("san_delta", 0)) == -2, "clamp fact: EventState.choose()'s applied san_delta is -2 (clamped from -7 against 2 remaining SAN), got %d" % int(applied.get("san_delta", 0)))

	var text: String = instance.call("_format_feedback", applied)
	check.call(text.find("2") != -1, "clamp fact: feedback text shows the clamped magnitude (2)")
	check.call(text.find("7") == -1, "clamp fact: feedback text does NOT show the raw declared magnitude (7)")

	_free(instance)


# ---------------------------------------------------------------------------
# UI wiring (acceptance 2c)
# ---------------------------------------------------------------------------

func _test_ui_feedback_visible_and_nonempty_after_choose(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var feedback_label: RichTextLabel = instance.get_node("Card/Layout/FeedbackLabel")
	check.call(not feedback_label.visible, "UI feedback setup: label starts hidden before any choice")

	instance.call("_on_choice_pressed", 0)  # 'san_hit': real san delta

	check.call(feedback_label.visible, "UI feedback: label becomes visible after a choice with a real delta")
	check.call(feedback_label.text != "", "UI feedback: label text is non-empty after a choice with a real delta")

	_free(instance)


func _test_ui_feedback_hidden_on_first_event(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var feedback_label: RichTextLabel = instance.get_node("Card/Layout/FeedbackLabel")
	check.call(not feedback_label.visible, "UI feedback: label is not visible on the run's first event")

	_free(instance)
