extends SceneTree
## Headless CLI test entry point.
##
##   godot --headless --path . -s res://tests/run_tests.gd
##
## Prints "ALL TESTS PASSED" and exits 0 on success; otherwise prints the
## failing assertions and exits 1.
##
## Rewritten for the P1 event-engine pivot (ADR 0006): the old card/battle/
## run registries and state machines are gone; EventDB is the new autoload
## and this file's own inline tests exercise its public API (get_event /
## get_ending / all_events / all_endings / validate / reload), the same
## role the old inline data-registry tests played here.
##
## No `--import` step is required before this: validate()'s translation
## check reads translations/strings.csv directly off disk.

const TranslationCheck := preload("res://src/data/translation_check.gd")

var _failures: Array[String] = []

# Untyped on purpose: autoload globals are not resolvable as a static
# identifier from a custom -s SceneTree entry script (they only exist as
# global constants once the *normal* main scene compiles). Fetching the
# singleton node by path and calling through a Variant sidesteps that,
# while still exercising the real EventDB autoload instance.
var _event_db


func _initialize() -> void:
	_event_db = root.get_node_or_null("EventDB")
	if _event_db == null:
		print("TESTS FAILED: EventDB autoload not found at /root/EventDB")
		quit(1)
		return

	_test_get_event_returns_known_event()
	_test_get_event_unknown_returns_empty()
	_test_get_ending_returns_known_ending()
	_test_get_ending_unknown_returns_empty()
	_test_all_events_composition()
	_test_all_endings_composition()
	_test_get_event_returns_independent_copy()
	_test_all_events_returns_independent_copies()
	_test_get_ending_returns_independent_copy()
	_test_all_endings_returns_independent_copies()
	_test_reload_smoke()
	_test_validate_real_data_passes()
	_test_validate_data_and_translations_split_both_pass_on_real_data()
	_test_validate_rejects_goto_target_missing()
	_test_validate_rejects_requires_unknown_key()
	_test_validate_rejects_goto_and_ending_both_present()
	_test_validate_rejects_missing_required_madness_event()
	_test_validate_rejects_missing_required_death_ending()
	_test_validate_rejects_empty_choices_array()
	_test_validate_rejects_duplicate_event_id()
	_test_validate_rejects_duplicate_choice_id()
	_test_validate_rejects_event_missing_text_key()
	_test_validate_rejects_choice_missing_text_key()
	_test_validate_rejects_ending_missing_text_key()
	_test_validate_rejects_effects_unknown_key()
	_test_validate_rejects_ending_target_missing()
	_test_validate_rejects_effects_missing_goto_and_ending()
	_test_validate_rejects_ending_tone_missing()
	_test_validate_rejects_ending_tone_unknown_value()
	_test_format_specifier_counts_counts_both_kinds()
	_test_format_specifier_counts_ignores_literal_percent_pairs()
	_test_validate_format_specifiers_flags_mismatch()
	_test_validate_format_specifiers_allows_matching_counts()

	var event_state_tests = load("res://tests/event_state_tests.gd").new()
	event_state_tests.run(Callable(self, "_check"))

	var reachability_tests = load("res://tests/reachability_tests.gd").new()
	reachability_tests.run(Callable(self, "_check"))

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

	var meta_translation_check_tests = load("res://tests/meta_translation_check_tests.gd").new()
	meta_translation_check_tests.run(Callable(self, "_check"))

	var meta_run_settlement_tests = load("res://tests/meta_run_settlement_tests.gd").new()
	meta_run_settlement_tests.run(Callable(self, "_check"))

	var ending_settlement_tests = load("res://tests/ending_settlement_tests.gd").new()
	ending_settlement_tests.run(Callable(self, "_check"))

	var main_menu_open_apply_tests = load("res://tests/main_menu_open_apply_tests.gd").new()
	main_menu_open_apply_tests.run(Callable(self, "_check"))

	var event_peek_ui_tests = load("res://tests/event_peek_ui_tests.gd").new()
	event_peek_ui_tests.run(Callable(self, "_check"))

	var meta_screen_tests = load("res://tests/meta_screen_tests.gd").new()
	meta_screen_tests.run(Callable(self, "_check"))

	var main_menu_gate_tests = load("res://tests/main_menu_gate_tests.gd").new()
	main_menu_gate_tests.run(Callable(self, "_check"))

	var sfx_wiring_tests = load("res://tests/sfx_wiring_tests.gd").new()
	sfx_wiring_tests.run(Callable(self, "_check"))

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
# EventDB tests
#
# Shape/composition on the real res://data/events.json + endings.json (the
# 5-event / 3-ending P1 placeholder set — see event_state_tests.gd's header
# for the full chain diagram). Schema-error cases are exercised by directly
# injecting a malformed fixture entry into the live singleton's loaded
# dictionaries (the same white-box technique the old card_db-era tests used
# for _validate_card_starter_count) and calling the real validate() through
# it — each such test restores clean state via reload() before returning.
# ---------------------------------------------------------------------------

func _test_get_event_returns_known_event() -> void:
	var event: Dictionary = _event_db.get_event("ev_start")
	_check(not event.is_empty(), "get_event('ev_start') returns non-empty dict")
	_check(event.has("id") and event["id"] is String, "event has string id")
	_check(event.has("text_key") and event["text_key"] is String, "event has string text_key")
	_check(event.has("choices") and event["choices"] is Array, "event has choices array")


func _test_get_event_unknown_returns_empty() -> void:
	var event: Dictionary = _event_db.get_event("does_not_exist")
	_check(event.is_empty(), "get_event('does_not_exist') returns empty dict")


func _test_get_ending_returns_known_ending() -> void:
	var ending: Dictionary = _event_db.get_ending("ending_calm")
	_check(not ending.is_empty(), "get_ending('ending_calm') returns non-empty dict")
	_check(ending.has("id") and ending["id"] is String, "ending has string id")
	_check(ending.has("text_key") and ending["text_key"] is String, "ending has string text_key")


func _test_get_ending_unknown_returns_empty() -> void:
	var ending: Dictionary = _event_db.get_ending("does_not_exist")
	_check(ending.is_empty(), "get_ending('does_not_exist') returns empty dict")


func _test_all_events_composition() -> void:
	var events: Array = _event_db.all_events()
	_check(events.size() == 5, "all_events().size() == 5 (got %d)" % events.size())
	var ids: Array = []
	for event in events:
		ids.append(String(event.get("id", "")))
		_check(not (event.get("choices", []) as Array).is_empty(), "event '%s' has at least one choice" % event.get("id", "?"))
	_check(ids.has("ev_madness_onset"), "all_events() includes the required 'ev_madness_onset' event")


func _test_all_endings_composition() -> void:
	var endings: Array = _event_db.all_endings()
	_check(endings.size() == 3, "all_endings().size() == 3 (got %d)" % endings.size())
	var ids: Array = []
	for ending in endings:
		ids.append(String(ending.get("id", "")))
	_check(ids.has("ending_death"), "all_endings() includes the required 'ending_death' ending")


func _test_get_event_returns_independent_copy() -> void:
	var event: Dictionary = _event_db.get_event("ev_start")
	var original_choice_count: int = (event.get("choices", []) as Array).size()

	event["id"] = "polluted"
	event["choices"] = []

	var refetched: Dictionary = _event_db.get_event("ev_start")
	_check(String(refetched.get("id", "")) == "ev_start", "mutating a get_event() result's id does not affect the next get_event() call")
	_check((refetched.get("choices", []) as Array).size() == original_choice_count, "mutating a get_event() result's choices array does not affect the next get_event() call")


func _test_all_events_returns_independent_copies() -> void:
	var events: Array = _event_db.all_events()
	_check(events.size() > 0, "all_events() returns at least one event to mutate for the pollution check")
	if events.size() > 0:
		var first: Dictionary = events[0]
		first["id"] = "polluted"
		var choices: Variant = first.get("choices", null)
		if choices is Array and (choices as Array).size() > 0:
			(choices as Array)[0]["id"] = "polluted"

	var events_again: Array = _event_db.all_events()
	var polluted := false
	for event in events_again:
		if String(event.get("id", "")) == "polluted":
			polluted = true
		for choice in (event.get("choices", []) as Array):
			if String(choice.get("id", "")) == "polluted":
				polluted = true
	_check(not polluted, "mutating an all_events() result (including nested choices) does not affect the next all_events() call")


func _test_get_ending_returns_independent_copy() -> void:
	var ending: Dictionary = _event_db.get_ending("ending_calm")
	ending["text_key"] = "polluted"

	var refetched: Dictionary = _event_db.get_ending("ending_calm")
	_check(String(refetched.get("text_key", "")) != "polluted", "mutating a get_ending() result does not change text_key on the next get_ending() call")


func _test_all_endings_returns_independent_copies() -> void:
	var endings: Array = _event_db.all_endings()
	_check(endings.size() > 0, "all_endings() returns at least one ending to mutate for the pollution check")
	if endings.size() > 0:
		var first: Dictionary = endings[0]
		first["text_key"] = "polluted"

	var endings_again: Array = _event_db.all_endings()
	var polluted := false
	for ending in endings_again:
		if String(ending.get("text_key", "")) == "polluted":
			polluted = true
	_check(not polluted, "mutating an all_endings() result does not affect the next all_endings() call")


func _test_reload_smoke() -> void:
	# Smoke only: reload() doesn't crash and data still resolves afterwards.
	# The public API has no way to observe whether the cache was actually
	# cleared (getters return deep copies), so cache-clearing is NOT proven here.
	var before: Dictionary = _event_db.get_event("ev_start")
	_event_db.reload()
	var after: Dictionary = _event_db.get_event("ev_start")
	_check(not after.is_empty(), "get_event('ev_start') still resolves after reload()")
	_check(after.get("id") == before.get("id"), "reload() re-derives the same event data for get_event('ev_start')")


func _test_validate_real_data_passes() -> void:
	# Real assembled path: _event_db.validate() reads the actual
	# res://data/events.json, res://data/endings.json and
	# res://translations/strings.csv on disk — no hardcoded fixture stands
	# in for them here. This is what the mutation drills (CSV row deletion,
	# injected malformed schema entries) turn red, with no `--import` step
	# required.
	var errors: Array = _event_db.validate()
	if not errors.is_empty():
		for e in errors:
			print("  validate() error: %s" % e)
	_check(errors.is_empty(), "_event_db.validate() returns no errors against real data files")


## Regression guard for the P1 fix-round BLOCKER: validate() was split into
## validate_data() (schema/required-ids, safe against an exported build —
## see EventDB's doc comment and tools/export_smoke.gd) and
## validate_translations() (the strings.csv cross-check, dev-time only).
## This can't prove validate_data() is actually export-safe from inside the
## source-tree test suite (that needs a real .pck — see
## tools/export_smoke.gd) but it does guard the split itself: if someone
## re-merges the two, or validate_data() picks up a translation-only check
## by accident, this still passes on real data and gives no signal, so the
## real teeth are the mutation drill (main_menu.gd calling validate()
## again) exercised against a real export.
func _test_validate_data_and_translations_split_both_pass_on_real_data() -> void:
	var data_errors: Array = _event_db.validate_data()
	_check(data_errors.is_empty(), "validate_data() returns no errors against real data files (got: %s)" % str(data_errors))

	var translation_errors: Array = _event_db.validate_translations()
	_check(translation_errors.is_empty(), "validate_translations() returns no errors against real data files (got: %s)" % str(translation_errors))

	var combined: Array = _event_db.validate()
	_check(combined.size() == data_errors.size() + translation_errors.size(), "validate() is exactly the union of validate_data() and validate_translations()")


## Injects an event whose only choice's effects.goto points at a nonexistent
## event id, directly into the live singleton's loaded dictionaries (GDScript
## has no real field privacy — same technique the card_db-era tests used).
## reload() at the end restores the real on-disk data for every test after
## this one.
func _test_validate_rejects_goto_target_missing() -> void:
	_event_db._events["ev_fixture_bad_goto"] = {
		"id": "ev_fixture_bad_goto",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "does_not_exist"}}],
	}
	_event_db._event_order.append("ev_fixture_bad_goto")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("does_not_exist") != -1:
			found = true
	_check(found, "validate() flags a choice's goto target that does not exist")

	_event_db.reload()


func _test_validate_rejects_requires_unknown_key() -> void:
	_event_db._events["ev_fixture_bad_requires"] = {
		"id": "ev_fixture_bad_requires",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "requires": {"bogus_key": 1}, "effects": {"goto": "ev_start"}}],
	}
	_event_db._event_order.append("ev_fixture_bad_requires")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("bogus_key") != -1:
			found = true
	_check(found, "validate() flags a requires key outside the whitelist")

	_event_db.reload()


func _test_validate_rejects_goto_and_ending_both_present() -> void:
	_event_db._events["ev_fixture_goto_and_ending"] = {
		"id": "ev_fixture_goto_and_ending",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start", "ending": "ending_death"}}],
	}
	_event_db._event_order.append("ev_fixture_goto_and_ending")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("mutually exclusive") != -1:
			found = true
	_check(found, "validate() flags a choice whose effects declare both 'goto' and 'ending'")

	_event_db.reload()


# ---------------------------------------------------------------------------
# validate() coverage added in the P1 fix round (review MAJOR 2): one
# red-capable test per validate() check category. All but the duplicate-id
# ones use the same fixture-injection technique as the three tests above
# (mutate the live singleton's loaded dictionaries directly, call the real
# validate(), then reload() to restore the on-disk data for every test
# after). Duplicate-id detection is exercised by calling the real
# _reject_duplicate_id() helper directly — see that test's comment for why.
# ---------------------------------------------------------------------------

func _test_validate_rejects_missing_required_madness_event() -> void:
	_event_db._events.erase("ev_madness_onset")
	_event_db._event_order.erase("ev_madness_onset")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ev_madness_onset") != -1 and String(e).find("missing") != -1:
			found = true
	_check(found, "validate() flags a missing required event ('ev_madness_onset')")

	_event_db.reload()


func _test_validate_rejects_missing_required_death_ending() -> void:
	_event_db._endings.erase("ending_death")
	_event_db._ending_order.erase("ending_death")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("'ending_death'") != -1 and String(e).find("missing") != -1:
			found = true
	_check(found, "validate() flags a missing required ending ('ending_death')")

	_event_db.reload()


func _test_validate_rejects_empty_choices_array() -> void:
	_event_db._events["ev_fixture_empty_choices"] = {
		"id": "ev_fixture_empty_choices",
		"text_key": "ev_start.text",
		"choices": [],
	}
	_event_db._event_order.append("ev_fixture_empty_choices")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("choices must be a non-empty array") != -1:
			found = true
	_check(found, "validate() flags an event whose choices array is empty")

	_event_db.reload()


## Duplicate event ids never survive into the loaded _events Dictionary (it's
## keyed by id) — the real detection happens during _load(), logged via the
## same _reject_duplicate_id() helper this test calls directly against the
## live singleton's real _events container, so it's exercising the actual
## production function on real data rather than reimplementing the check.
func _test_validate_rejects_duplicate_event_id() -> void:
	var was_duplicate: bool = _event_db._reject_duplicate_id(_event_db._events, "ev_start", "events[test]")
	_check(was_duplicate, "_reject_duplicate_id() reports true for an id that's already loaded ('ev_start')")

	var found := false
	for e in _event_db._load_errors:
		if String(e).find("duplicate id 'ev_start'") != -1:
			found = true
	_check(found, "_reject_duplicate_id() records a 'duplicate id' load error, which validate() surfaces via _load_errors")

	_event_db.reload()


func _test_validate_rejects_duplicate_choice_id() -> void:
	_event_db._events["ev_fixture_dup_choice"] = {
		"id": "ev_fixture_dup_choice",
		"text_key": "ev_start.text",
		"choices": [
			{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start"}},
			{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start"}},
		],
	}
	_event_db._event_order.append("ev_fixture_dup_choice")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("duplicate choice id 'c'") != -1:
			found = true
	_check(found, "validate() flags a duplicate choice id within the same event")

	_event_db.reload()


func _test_validate_rejects_event_missing_text_key() -> void:
	_event_db._events["ev_fixture_no_text_key"] = {
		"id": "ev_fixture_no_text_key",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start"}}],
	}
	_event_db._event_order.append("ev_fixture_no_text_key")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ev_fixture_no_text_key") != -1 and String(e).find("missing text_key") != -1:
			found = true
	_check(found, "validate() flags an event missing text_key")

	_event_db.reload()


func _test_validate_rejects_choice_missing_text_key() -> void:
	_event_db._events["ev_fixture_choice_no_text_key"] = {
		"id": "ev_fixture_choice_no_text_key",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "effects": {"goto": "ev_start"}}],
	}
	_event_db._event_order.append("ev_fixture_choice_no_text_key")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("choices[0]: missing text_key") != -1:
			found = true
	_check(found, "validate() flags a choice missing text_key")

	_event_db.reload()


func _test_validate_rejects_ending_missing_text_key() -> void:
	_event_db._endings["ending_fixture_no_text_key"] = {
		"id": "ending_fixture_no_text_key",
		"tone": "good",
	}
	_event_db._ending_order.append("ending_fixture_no_text_key")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ending_fixture_no_text_key") != -1 and String(e).find("missing text_key") != -1:
			found = true
	_check(found, "validate() flags an ending missing text_key")

	_event_db.reload()


func _test_validate_rejects_effects_unknown_key() -> void:
	_event_db._events["ev_fixture_bad_effects_key"] = {
		"id": "ev_fixture_bad_effects_key",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start", "bogus_effect": 1}}],
	}
	_event_db._event_order.append("ev_fixture_bad_effects_key")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("unknown key 'bogus_effect'") != -1:
			found = true
	_check(found, "validate() flags an effects key outside the whitelist")

	_event_db.reload()


func _test_validate_rejects_ending_target_missing() -> void:
	_event_db._events["ev_fixture_bad_ending_target"] = {
		"id": "ev_fixture_bad_ending_target",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"ending": "does_not_exist_ending"}}],
	}
	_event_db._event_order.append("ev_fixture_bad_ending_target")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ending target 'does_not_exist_ending' does not exist") != -1:
			found = true
	_check(found, "validate() flags a choice's ending target that does not exist")

	_event_db.reload()


func _test_validate_rejects_effects_missing_goto_and_ending() -> void:
	_event_db._events["ev_fixture_no_transition"] = {
		"id": "ev_fixture_no_transition",
		"text_key": "ev_start.text",
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"hp": -5}}],
	}
	_event_db._event_order.append("ev_fixture_no_transition")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("exactly one of 'goto'/'ending' is required") != -1:
			found = true
	_check(found, "validate() flags effects with neither 'goto' nor 'ending' present")

	_event_db.reload()


func _test_validate_rejects_ending_tone_missing() -> void:
	_event_db._endings["ending_fixture_no_tone"] = {
		"id": "ending_fixture_no_tone",
		"text_key": "ending_calm.text",
	}
	_event_db._ending_order.append("ending_fixture_no_tone")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ending_fixture_no_tone") != -1 and String(e).find("missing tone") != -1:
			found = true
	_check(found, "validate() flags an ending missing the tone field")

	_event_db.reload()


func _test_validate_rejects_ending_tone_unknown_value() -> void:
	_event_db._endings["ending_fixture_bad_tone"] = {
		"id": "ending_fixture_bad_tone",
		"text_key": "ending_calm.text",
		"tone": "neutral",
	}
	_event_db._ending_order.append("ending_fixture_bad_tone")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("ending_fixture_bad_tone") != -1 and String(e).find("tone must be one of") != -1:
			found = true
	_check(found, "validate() flags an ending tone value outside ('good'/'bad')")

	_event_db.reload()


func _test_format_specifier_counts_counts_both_kinds() -> void:
	var counts: Dictionary = TranslationCheck._format_specifier_counts("%d apples and %s things, %d more")
	_check(counts.get("%d", 0) == 2 and counts.get("%s", 0) == 1, "TranslationCheck._format_specifier_counts() counts %%d and %%s independently (got %s)" % str(counts))


## Fix brief item M2: "%%" (literal percent, GDScript's/Python-style "%"
## string formatting) must be consumed as a pair and never miscounted as —
## or bled into — a real specifier. Naively pairing every "%" with
## whatever follows would misread "%%d" (a literal "%" followed by a
## literal "d", zero specifiers) as one %d specifier, by treating the
## second "%" as the start of a new pair with the trailing "d".
func _test_format_specifier_counts_ignores_literal_percent_pairs() -> void:
	var counts: Dictionary = TranslationCheck._format_specifier_counts("%%d %s%%s %d")
	_check(counts.get("%d", 0) == 1 and counts.get("%s", 0) == 1, "TranslationCheck._format_specifier_counts() does not miscount '%%d'/'%%s' literal-percent pairs as specifiers (got %s)" % str(counts))


func _test_validate_format_specifiers_flags_mismatch() -> void:
	var errors: Array = []
	TranslationCheck._validate_format_specifiers(errors, "fixture.mismatch", {"en": "%d apples", "zh_TW": "顆蘋果%d%d"})
	var found := false
	for e in errors:
		if String(e).find("fixture.mismatch") != -1 and String(e).find("format specifier mismatch") != -1:
			found = true
	_check(found, "TranslationCheck._validate_format_specifiers() flags an en/zh_TW %%d count mismatch (1 vs 2)")


func _test_validate_format_specifiers_allows_matching_counts() -> void:
	var errors: Array = []
	TranslationCheck._validate_format_specifiers(errors, "fixture.match", {"en": "%d apples, %s here", "zh_TW": "這裡有%s，%d顆蘋果"})
	_check(errors.is_empty(), "TranslationCheck._validate_format_specifiers() reports nothing when specifier counts match (order may differ)")
