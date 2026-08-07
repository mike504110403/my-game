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
	_test_format_feedback_item_segments_use_translated_names(check)
	_test_peek_summary_item_lines_use_translated_names(check)

	_test_clamp_fact_san_delta_reported_not_declared(check)

	_test_ui_feedback_visible_and_nonempty_after_choose(check)
	_test_ui_feedback_hidden_on_first_event(check)
	_test_ui_no_item_feedback_when_item_already_held(check)
	_test_ui_item_feedback_shown_when_item_newly_gained(check)
	_test_ui_feedback_hidden_after_noop_following_a_delta_choice(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


## ev_fx_fb_start: three ungated choices — 'san_hit' declares a big san loss
## (-7) for the clamp-fact test, 'noop' declares no resource effect at all
## for the "first event / no-op choice hides the label" tests, and
## 'add_brass_key' declares add_item:brass_key for the F3 already-held-item
## suppression test (real item id, since F1's item.<id>.name translation
## lookup needs a registered key to resolve through).
func _install_fixtures(db) -> void:
	db._events["ev_fx_fb_start"] = {
		"id": "ev_fx_fb_start",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "san_hit", "text_key": "fx.choice.text", "effects": {"san": -7, "goto": "ev_fx_fb_start"}},
			{"id": "noop", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_fb_start"}},
			{"id": "add_brass_key", "text_key": "fx.choice.text", "effects": {"add_item": "brass_key", "goto": "ev_fx_fb_start"}},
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
	# locale-independent (the old "HP"/"hp" substring check was vacuously true
	# under zh_TW, whose feedback strings never contain the Latin letters
	# "HP"/"hp" in the first place — see F2 review finding): a san-only
	# applied dict must assemble to exactly one " · "-joined segment, and
	# that segment must carry no item text either.
	check.call(text.split(" · ").size() == 1, "feedback: san-only applied assembles to exactly one segment (no hp segment tagging along)")
	var item_gained_marker := tr("ui.event.feedback.item_gained").replace("%s", "")
	var item_lost_marker := tr("ui.event.feedback.item_lost").replace("%s", "")
	check.call(text.find(item_gained_marker) == -1 and text.find(item_lost_marker) == -1, "feedback: san-only applied has no item segment (item_gained/item_lost templates absent, checked locale-independently)")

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


## F1: item_gained/item_lost segments must show the item's translated
## display name (item.<id>.name), never the raw item id — locale-
## independent because it compares against tr() itself, resolved through
## whatever locale the test runtime is actually using, rather than a
## hardcoded English/Chinese string.
func _test_format_feedback_item_segments_use_translated_names(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var gained_text: String = instance.call("_format_feedback", {"hp_delta": 0, "san_delta": 0, "added_item": "brass_key", "removed_item": ""})
	check.call(gained_text.find(tr("item.brass_key.name")) != -1, "F1: item_gained segment shows the translated name for item.brass_key.name")
	check.call(gained_text.find("brass_key") == -1, "F1: item_gained segment does not leak the raw item id 'brass_key'")

	var lost_text: String = instance.call("_format_feedback", {"hp_delta": 0, "san_delta": 0, "added_item": "", "removed_item": "whiskey"})
	check.call(lost_text.find(tr("item.whiskey.name")) != -1, "F1: item_lost segment shows the translated name for item.whiskey.name")
	check.call(lost_text.find("whiskey") == -1, "F1: item_lost segment does not leak the raw item id 'whiskey'")

	_free(instance)


## F1: the peek summary's item-gain/item-loss lines must likewise show the
## translated item name, not the raw id — same locale-independent shape as
## the feedback-segment test above, exercising _format_peek_summary()
## instead of _format_feedback().
func _test_peek_summary_item_lines_use_translated_names(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	var gain_text: String = instance.call("_format_peek_summary", {"add_item": "diary", "transition_type": "goto"})
	check.call(gain_text.find(tr("item.diary.name")) != -1, "F1: peek summary item-gain line shows the translated name for item.diary.name")
	check.call(gain_text.find("diary") == -1, "F1: peek summary item-gain line does not leak the raw item id 'diary'")

	var loss_text: String = instance.call("_format_peek_summary", {"remove_item": "salt_charm", "transition_type": "goto"})
	check.call(loss_text.find(tr("item.salt_charm.name")) != -1, "F1: peek summary item-loss line shows the translated name for item.salt_charm.name")
	check.call(loss_text.find("salt_charm") == -1, "F1: peek summary item-loss line does not leak the raw item id 'salt_charm'")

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


## F3 (real EventState seam, not mocked): the player already holds
## brass_key going into the choice, then picks 'add_brass_key' (declares
## add_item:brass_key). EventState.choose()'s applied dict always reports
## added_item on an add_item effect regardless of whether the item was
## already held (see EventState._apply_effects()) — event.gd's
## _on_choice_pressed() must snapshot items() before choose() and suppress
## the already-held add_item from what reaches the feedback label.
func _test_ui_no_item_feedback_when_item_already_held(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start", "start_items": ["brass_key"]})
	var instance := _instantiate_event(state)

	instance.call("_on_choice_pressed", 2)  # 'add_brass_key': item already held

	var feedback_label: RichTextLabel = instance.get_node("Card/Layout/FeedbackLabel")
	check.call(not feedback_label.visible, "F3: no visible feedback when add_item targets an item the player already holds")
	check.call(String(feedback_label.text) == "", "F3: feedback label text stays empty when add_item targets an already-held item")

	var last_applied: Dictionary = instance.get("_last_applied")
	check.call(String(last_applied.get("added_item", "")) == "", "F3: _last_applied's added_item is suppressed (not just hidden) when the item was already held")

	_free(instance)


## Positive counterpart to the already-held suppression test above: without
## it, breaking the suppression logic the other way (e.g. snapshotting items
## AFTER choose(), which makes every pickup look "already held") would hide
## all item feedback while the suite stays green — the one-sided-guard shape
## this repo has been bitten by before.
func _test_ui_item_feedback_shown_when_item_newly_gained(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	instance.call("_on_choice_pressed", 2)  # 'add_brass_key': not held yet

	var feedback_label: RichTextLabel = instance.get_node("Card/Layout/FeedbackLabel")
	check.call(feedback_label.visible, "F3 positive: feedback label is visible after gaining a new item")
	var item_name := tr("item.brass_key.name")
	check.call(String(feedback_label.text).find(item_name) != -1, "F3 positive: feedback text contains the translated item name ('%s')" % item_name)

	_free(instance)


## F6: class doc (event.gd:24-26) claims the feedback label clears once the
## NEXT choice has no delta of its own. Drives a delta choice ('san_hit') to
## make the label visible, then the fixture's never-exercised 'noop' choice
## (index 1) — the label must return to hidden, not keep showing the prior
## choice's feedback.
func _test_ui_feedback_hidden_after_noop_following_a_delta_choice(check: Callable) -> void:
	var state := _new_state({"entry_event": "ev_fx_fb_start"})
	var instance := _instantiate_event(state)

	instance.call("_on_choice_pressed", 0)  # 'san_hit': real san delta
	var feedback_label: RichTextLabel = instance.get_node("Card/Layout/FeedbackLabel")
	check.call(feedback_label.visible, "F6 setup: label is visible after the delta choice")

	instance.call("_on_choice_pressed", 1)  # 'noop': no delta at all
	check.call(not feedback_label.visible, "F6: label returns to hidden after a subsequent no-op choice")
	check.call(String(feedback_label.text) == "", "F6: feedback label text is cleared (empty), not just hidden, after the no-op choice")

	_free(instance)
