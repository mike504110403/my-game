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
	_test_validate_rejects_goto_target_missing()
	_test_validate_rejects_requires_unknown_key()
	_test_validate_rejects_goto_and_ending_both_present()

	var event_state_tests = load("res://tests/event_state_tests.gd").new()
	event_state_tests.run(Callable(self, "_check"))

	var scene_smoke_tests = load("res://tests/scene_smoke_tests.gd").new()
	scene_smoke_tests.run(Callable(self, "_check"))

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
	_check(ids.has("death"), "all_endings() includes the required 'death' ending")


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
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_start", "ending": "death"}}],
	}
	_event_db._event_order.append("ev_fixture_goto_and_ending")

	var errors: Array = _event_db.validate()
	var found := false
	for e in errors:
		if String(e).find("mutually exclusive") != -1:
			found = true
	_check(found, "validate() flags a choice whose effects declare both 'goto' and 'ending'")

	_event_db.reload()
