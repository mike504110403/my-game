extends RefCounted
## Black-box tests for main_menu.gd's P2b three-way start gate (debt #3):
## EventDB.validate_data() + MemoryTree.validate_data() +
## HeirloomVault.validate_data(). Run from tests/run_tests.gd.
##
## EventDB's own gate coverage already exists in scene_smoke_tests.gd (T1
## soft-lock + translations-only-survives), fixture-injected directly into
## the live EventDB autoload singleton. MemoryTree/HeirloomVault aren't
## autoloads — main_menu.gd constructs fresh instances internally — so this
## file drives them through main_menu.gd's `_test_skill_tree_path`/
## `_test_heirlooms_path` injection seam instead, pointing at a scratch
## fixture file with deliberately broken schema, and presses the real
## Start button through the real scene the same way scene_smoke_tests.gd's
## T1 tests do.

const EventState := preload("res://src/events/event_state.gd")
const MainMenu := preload("res://scenes/main_menu.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_gate_blocks_start_on_broken_skill_tree_data(check)
	_test_gate_blocks_start_on_broken_heirlooms_data(check)
	_test_gate_allows_start_when_all_three_are_clean(check)


func _make_path(label: String) -> String:
	_path_counter += 1
	return "user://test_main_menu_gate_%s_%d_%d.json" % [label, Time.get_ticks_usec(), _path_counter]


func _write_json(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(path):
		dir.remove(path)


func _root() -> Node:
	return Engine.get_main_loop().root


func _press_start() -> void:
	EventState.active = null
	var packed: PackedScene = load("res://scenes/main_menu.tscn")
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	instance.call("_on_start_pressed")
	_root().remove_child(instance)
	instance.free()


## A skill_tree.json entry missing name_key fails MemoryTree.validate_data()
## (schema check, not a translation check) — the gate must block Start even
## though EventDB's and HeirloomVault's data are both perfectly healthy.
func _test_gate_blocks_start_on_broken_skill_tree_data(check: Callable) -> void:
	var path := _make_path("skill_tree")
	_write_json(path, JSON.stringify([
		{"id": "fixture_broken", "desc_key": "x", "cost": 5, "requires": [], "effect": {"op": "max_hp", "value": 1}},
	]))

	MainMenu._test_skill_tree_path = path
	_press_start()
	check.call(EventState.active == null, "three-way gate: Start is blocked when MemoryTree's data fails validate_data() (missing name_key), even though EventDB/HeirloomVault are healthy")

	MainMenu._test_skill_tree_path = ""
	EventState.active = null
	_cleanup(path)


## A heirlooms.json entry missing name_key fails HeirloomVault.validate_data().
func _test_gate_blocks_start_on_broken_heirlooms_data(check: Callable) -> void:
	var path := _make_path("heirlooms")
	_write_json(path, JSON.stringify([
		{"id": "fixture_broken", "desc_key": "x", "source_ending": "ending_calm", "effects": [{"op": "max_hp", "value": 1}]},
	]))

	MainMenu._test_heirlooms_path = path
	_press_start()
	check.call(EventState.active == null, "three-way gate: Start is blocked when HeirloomVault's data fails validate_data() (missing name_key), even though EventDB/MemoryTree are healthy")

	MainMenu._test_heirlooms_path = ""
	EventState.active = null
	_cleanup(path)


## Sanity: with no injected fixtures (every module reading its real, legal
## on-disk data), the three-way gate still lets Start through — this is
## what every other scene test in this branch already relies on implicitly,
## made explicit here as the gate's own positive case.
func _test_gate_allows_start_when_all_three_are_clean(check: Callable) -> void:
	_press_start()
	check.call(EventState.active != null, "three-way gate: Start succeeds when EventDB/MemoryTree/HeirloomVault's real data all pass validate_data()")
	EventState.active = null
