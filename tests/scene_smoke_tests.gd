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

const EventState := preload("res://src/events/event_state.gd")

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
		var art: TextureRect = instance.get_node("Layout/EventArt")
		var min_size: Vector2 = art.get_combined_minimum_size()
		check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y,
			"scene smoke: event — layout guard: EventArt combined_minimum_size %s fits viewport %s" % [min_size, VIEWPORT_SIZE])

		var choices_container: VBoxContainer = instance.get_node("Layout/ChoicesContainer")
		check.call(choices_container.get_child_count() > 0, "scene smoke: event — at least one choice button was built for the entry event")
	_free(instance)
	EventState.active = null


func _test_ending_smoke(check: Callable) -> void:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 888
	var errors: Array = state.setup_run(rng, {"entry_event": "ev_finale"})
	check.call(errors.is_empty(), "scene smoke: ending — EventState.setup_run() succeeds (errors: %s)" % str(errors))
	var choices: Array = state.current_event().get("choices", [])
	var accept_index := -1
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == "accept":
			accept_index = i
	var choose_result: Dictionary = state.choose(accept_index)
	check.call(choose_result.get("ok", false) and state.outcome() == "ending_calm", "scene smoke: ending — setup drove the run to the 'ending_calm' ending")
	EventState.active = state

	var instance := _instantiate(check, "res://scenes/ending.tscn", "scene smoke: ending")
	_free(instance)
	EventState.active = null
