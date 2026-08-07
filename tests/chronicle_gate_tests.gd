extends RefCounted
## Black-box tests for main_menu.gd's fourth start-gate check (chronicle-
## engine wave, ADR 0007): ChapterDB.validate_data(known_event_ids,
## known_ending_ids). Run from tests/run_tests.gd. Same technique
## tests/main_menu_gate_tests.gd already uses for MemoryTree/HeirloomVault —
## point main_menu.gd's `_test_chapters_path` injection seam at a scratch
## fixture file with deliberately broken schema, and press the real Start
## button through the real scene.

const EventState := preload("res://src/events/event_state.gd")
const MainMenu := preload("res://scenes/main_menu.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_gate_blocks_start_on_broken_chapters_data(check)
	_test_gate_allows_start_when_chapters_data_is_clean(check)


func _make_path(label: String) -> String:
	_path_counter += 1
	return "user://test_chronicle_gate_%s_%d_%d.json" % [label, Time.get_ticks_usec(), _path_counter]


func _write_json(path: String, content_variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(content_variant))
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


## A chapters.json entry whose unlock condition names a nonexistent event id
## fails ChapterDB.validate_data() — the gate must block Start even though
## EventDB/MemoryTree/HeirloomVault are all healthy.
func _test_gate_blocks_start_on_broken_chapters_data(check: Callable) -> void:
	var path := _make_path("broken")
	_write_json(path, [
		{"id": "ch_fixture_broken", "title_key": "chronicle.ch_01.title", "art": "", "unlock": {"type": "events_any", "ids": ["ev_does_not_exist"]}, "paragraphs": [{"event_id": "ev_dock", "text_key": "chronicle.ch_01.p1"}]},
	])

	MainMenu._test_chapters_path = path
	_press_start()
	check.call(EventState.active == null, "four-way gate: Start is blocked when ChapterDB's data fails validate_data() (unlock references a nonexistent event id), even though the other three sources are healthy")

	MainMenu._test_chapters_path = ""
	EventState.active = null
	_cleanup(path)


## Sanity: with no injected chapters fixture (real, legal data/chapters.json
## on disk), the four-way gate still lets Start through.
func _test_gate_allows_start_when_chapters_data_is_clean(check: Callable) -> void:
	_press_start()
	check.call(EventState.active != null, "four-way gate: Start succeeds when EventDB/MemoryTree/HeirloomVault/ChapterDB's real data all pass validate_data()")
	EventState.active = null
