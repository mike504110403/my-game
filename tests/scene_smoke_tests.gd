extends RefCounted
## Scene smoke tests, run from tests/run_tests.gd (same style as
## event_state_tests.gd: each test calls the shared `check` Callable).
## Rewritten for the P1 event-engine pivot (ADR 0006) — replaces the old
## battle/reward/settlement smoke coverage with main_menu/event/ending.
##
## Instantiates each of the 3 remaining scenes directly under the running
## SceneTree's root and confirms _ready() completes without the instance
## being freed/invalidated — exercising every art-loading code path
## (background TextureRects, the event illustration TextureRect) against
## real EventDB/asset data, the same way `godot --headless --path .
## --quit-after 2` would if it ran through every scene instead of just the
## main one.
##
## `.import` files for every PNG under assets/art/ must be checked into the
## repo — see the (now-deleted) art_wiring_tests.gd's original header for why
## this matters under --headless. P1's placeholder events all ship with
## art="" (assets/art/** is untouched this wave — real event art is a P3
## job), so the EventArt TextureRect stays hidden/texture-less through every
## smoke test below. The layout guard is still asserted on it (measuring
## (0, 0) with no texture assigned) so it activates automatically, with no
## test changes required, the moment P3 assigns real event art.
##
## _ready() timing (measured, not assumed — carried over from the original
## art_wiring/scene_smoke investigation): this file's `-s
## res://tests/run_tests.gd` entry point calls run()/_check() synchronously
## from SceneTree._initialize(), with no `await` anywhere in the call chain
## up to quit(). Godot defers a runtime-added node's _ready() propagation to
## the engine's first real idle-frame flush, which never happens before
## _initialize() returns and quit() fires — so _instantiate() below forces
## _ready() synchronously instead of relying on the engine's own scheduling.
##
## P3 test-decouple (see .claude/briefs/p3-test-decouple.md): only
## _test_ending_smoke() referenced a real events.json chain (entry_event
## "ev_finale" / choice "accept") — it now drives through a single synthetic
## fixture event injected into the live EventDB singleton instead (same
## white-box seam _test_main_menu_start_blocked_when_validate_fails() /
## _test_main_menu_start_survives_translation_only_errors() below already
## used pre-decouple), then reload()s to restore real content for those two
## tests. The other three tests here never referenced specific event/ending
## ids and needed no change — they already work against whatever content is
## loaded.

const EventState := preload("res://src/events/event_state.gd")
const Ending := preload("res://scenes/ending.gd")

## Project viewport (project.godot window/size/viewport_width|height). See
## the top-of-file note above for why the EventArt leaf TextureRect (not the
## parent Layout container, which measures (0,0) under this harness) is what
## gets checked against this.
var VIEWPORT_SIZE := Vector2(
	ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
	ProjectSettings.get_setting("display/window/size/viewport_height", 720)
)


func run(check: Callable) -> void:
	_test_main_menu_smoke(check)
	_test_event_smoke(check)
	_test_ending_smoke(check)
	_test_main_menu_start_blocked_when_validate_fails(check)
	_test_main_menu_start_survives_translation_only_errors(check)


func _root() -> Node:
	return Engine.get_main_loop().root


func _instantiate(check: Callable, scene_path: String, label: String) -> Node:
	var packed: PackedScene = load(scene_path)
	check.call(packed != null, "%s: scene loads" % label)
	if packed == null:
		return null
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	check.call(is_instance_valid(instance), "%s: instantiate + _ready() completes without the instance being freed" % label)
	return instance


func _free(instance: Node) -> void:
	if instance == null:
		return
	_root().remove_child(instance)
	instance.free()


func _test_main_menu_smoke(check: Callable) -> void:
	EventState.active = null
	var instance := _instantiate(check, "res://scenes/main_menu.tscn", "scene smoke: main_menu")
	_free(instance)


func _test_event_smoke(check: Callable) -> void:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var errors: Array = state.setup_run(rng)
	check.call(errors.is_empty(), "scene smoke: event — EventState.setup_run() succeeds (errors: %s)" % str(errors))
	EventState.active = state

	var instance := _instantiate(check, "res://scenes/event.tscn", "scene smoke: event")
	if instance != null:
		var art: TextureRect = instance.get_node("Card/Layout/EventArt")
		var min_size: Vector2 = art.get_combined_minimum_size()
		check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y,
			"scene smoke: event — layout guard: EventArt combined_minimum_size %s fits viewport %s" % [min_size, VIEWPORT_SIZE])

		var choices_container: VBoxContainer = instance.get_node("Card/Layout/ChoicesContainer")
		check.call(choices_container.get_child_count() > 0, "scene smoke: event — at least one choice button was built for the entry event")
	_free(instance)
	EventState.active = null


## P3 test-decouple: drives the run through a single synthetic fixture event
## injected into the live EventDB singleton (same white-box seam this file's
## T1/translations-only tests below already use), not the real events.json
## chain — this test only needs to REACH the ending scene, not exercise
## EventState's transition rules (event_state_tests.gd's job). The declared
## "ending" target is deliberately still the real "ending_calm" id: endings/
## heirlooms content isn't part of this decouple (only events.json — the
## acceptance-criterion-3 swap never touches endings.json/heirlooms.json),
## so ending.gd's real EventDB.get_ending()/HeirloomVault.grant_for_ending()
## lookups keep resolving normally. db.reload() at the end restores real
## events.json content before the T1/translations-only tests below run.
func _test_ending_smoke(check: Callable) -> void:
	var db = _root().get_node_or_null("EventDB")
	db._events["ev_fixture_smoke_finale"] = {
		"id": "ev_fixture_smoke_finale",
		"text_key": "fx.event.text",
		"choices": [{"id": "accept", "text_key": "fx.choice.text", "effects": {"ending": "ending_calm"}}],
	}
	db._event_order.append("ev_fixture_smoke_finale")

	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 888
	var errors: Array = state.setup_run(rng, {"entry_event": "ev_fixture_smoke_finale"})
	check.call(errors.is_empty(), "scene smoke: ending — EventState.setup_run() succeeds (errors: %s)" % str(errors))
	var choices: Array = state.current_event().get("choices", [])
	var accept_index := -1
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == "accept":
			accept_index = i
	var choose_result: Dictionary = state.choose(accept_index)
	check.call(choose_result.get("ok", false) and state.outcome() == "ending_calm", "scene smoke: ending — setup drove the run to the 'ending_calm' ending")
	EventState.active = state

	# ending.gd settles the run on _ready() (P2b) — route it at a scratch
	# user:// path per this repo's "存檔測試走路徑注入，不碰真存檔"
	# discipline (see meta_save_store_tests.gd's header), never the real
	# save file, even in this pre-existing smoke test.
	var test_save_path := "user://test_scene_smoke_ending_%d.json" % Time.get_ticks_usec()
	Ending._test_save_path = test_save_path
	Ending._last_settled_instance_id = -1

	var instance := _instantiate(check, "res://scenes/ending.tscn", "scene smoke: ending")
	_free(instance)
	EventState.active = null

	Ending._test_save_path = ""
	Ending._last_settled_instance_id = -1
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(test_save_path):
		dir.remove(test_save_path)
	db.reload()


## T1 soft lock (fix brief item T1, part 1): main_menu must not start a run
## against known-bad data. Breaks validate_data() via a fixture ending
## missing its required tone field (same white-box technique the EventDB/
## EventState tests use), calls the real _on_start_pressed() method
## directly on an instantiated scene, and checks EventState.active was
## never assigned. Deliberately asserts validate_data() specifically in the
## setup step (not the wider validate()) — that's the exact call
## main_menu.gd's gate makes post-BLOCKER-fix (see EventDB.validate_data()'s
## doc comment and tools/export_smoke.gd for why the wider validate() must
## never be what gates the "Start" button).
func _test_main_menu_start_blocked_when_validate_fails(check: Callable) -> void:
	EventState.active = null
	# Untyped on purpose — see event_state_tests.gd's matching fixture-access
	# helper for why a static type can't be inferred here.
	var db = _root().get_node_or_null("EventDB")
	db._endings["ending_fixture_soft_lock"] = {"id": "ending_fixture_soft_lock", "text_key": "ending_calm.text"}
	db._ending_order.append("ending_fixture_soft_lock")
	check.call(not db.validate_data().is_empty(), "T1 soft lock setup: the fixture ending (missing tone) makes EventDB.validate_data() report errors")

	var instance := _instantiate(check, "res://scenes/main_menu.tscn", "scene smoke: main_menu soft lock")
	if instance != null:
		instance.call("_on_start_pressed")
		check.call(EventState.active == null, "T1 soft lock: main_menu's _on_start_pressed() does not start a run when EventDB.validate_data() reports errors")
	_free(instance)

	db.reload()
	EventState.active = null


## Kills the "gate calls the wide validate() again" regression (the exported-
## build BLOCKER's true mechanism): a schema-legal event with no CSV row makes
## validate_data() stay clean while validate_translations() reports — the gate
## must still open. Reviewer-prescribed and double-tested both directions.
func _test_main_menu_start_survives_translation_only_errors(check: Callable) -> void:
	EventState.active = null
	var db = _root().get_node_or_null("EventDB")
	db._events["ev_fixture_untranslated"] = {
		"id": "ev_fixture_untranslated",
		"text_key": "fixture.key.with.no.csv.row",
		# goto targets itself rather than a real placeholder id (e.g. the old
		# "ev_start") — validate_data() checks goto-target existence too
		# (_validate_transition_targets(), called from _validate_endings()),
		# so this must resolve regardless of what real content is loaded,
		# including under the acceptance-criterion-3 minimal-events.json swap.
		"choices": [{"id": "c", "text_key": "ev_start.text", "effects": {"goto": "ev_fixture_untranslated"}}],
	}
	db._event_order.append("ev_fixture_untranslated")

	# Required engine id (EventDB.REQUIRED_MADNESS_EVENT_ID) — this test's
	# instantiated main_menu.tscn calls the real _on_start_pressed(), which
	# gates on the real global EventDB.validate_data(); that fails without
	# this id regardless of whether real content defines it (proven by the
	# acceptance-criterion-3 swap, which doesn't). Review fix F4:
	# unconditional overwrite (same convention event_state_tests.gd's
	# _install_fixtures() uses) rather than "if not already present" — the
	# conditional version meant this test ran against a DIFFERENT event body
	# depending on whether real content or the minimal swap was loaded,
	# which is exactly the content-coupling this file exists to remove. Only
	# the db._event_order append below stays guarded, since that guard's job
	# is avoiding a duplicate entry in the order array, not gating whether
	# the fixture applies.
	db._events["ev_madness_onset"] = {
		"id": "ev_madness_onset",
		"text_key": "fx.event.text",
		"choices": [{"id": "succumb", "text_key": "fx.choice.text", "effects": {"ending": "ending_calm"}}],
	}
	if not db._event_order.has("ev_madness_onset"):
		db._event_order.append("ev_madness_onset")

	check.call(db.validate_data().is_empty(), "translations-only setup: validate_data() stays clean")
	check.call(not db.validate_translations().is_empty(), "translations-only setup: validate_translations() reports the untranslated key")

	var instance := _instantiate(check, "res://scenes/main_menu.tscn", "scene smoke: main_menu translations-only")
	if instance != null:
		instance.call("_on_start_pressed")
		check.call(EventState.active != null, "main_menu starts a run despite translations-only errors (the gate must call validate_data(), not validate())")
	_free(instance)

	db.reload()
	EventState.active = null


# Note: event.gd's matching defensive branch (_refresh() redirecting to the
# main menu when current_event() is empty but outcome() isn't) is not
# covered by an equivalent scene-instantiation test here. get_tree() is
# unavailable on a node whose _ready() is force-propagated synchronously by
# this file's _instantiate() helper (see its header comment on why _ready()
# is forced at all) — the same reason none of event.gd's/ending.gd's other
# pre-existing "redirect to main menu" defensive branches (EventState.active
# == null, outcome() == "") are exercised through scene instantiation
# either. That two-line branch is reviewed by inspection instead.
