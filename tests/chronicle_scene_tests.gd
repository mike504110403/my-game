extends RefCounted
## Scene-level tests for scenes/chronicle.gd (chronicle-engine wave, ADR
## 0007), run from tests/run_tests.gd. Same instantiation style as
## scene_smoke_tests.gd (instantiate + force-propagate "_ready").
##
## _test_full_chain_run_settle_meta_chronicle_open_chapter is acceptance
## criterion 4: "起一輪 → 結算 → meta → 手記 → 開章" driven end to end
## through real EventState/RunSettlement/SaveStore/ChapterDB/scene code —
## no screenshot, the test assertions ARE the proof. It mutates the real
## "ev_dock" entry (appending one extra fixture choice, never removing the
## real ones) so the run's entry event stays the real id res://data/
## chapters.json's ch_01 unlock condition names, then reload()s at the end
## to restore it untouched for every test file that runs after this one.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const ChapterDB := preload("res://src/data/chapter_db.gd")
const Ending := preload("res://scenes/ending.gd")
const Meta := preload("res://scenes/meta.gd")
const Chronicle := preload("res://scenes/chronicle.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_chronicle_lists_unlocked_and_locked_chapters(check)
	_test_selecting_unlocked_chapter_populates_reading_pane(check)
	_test_selecting_chapter_with_real_art_shows_it(check)
	_test_back_button_returns_to_meta(check)
	_test_full_chain_run_settle_meta_chronicle_open_chapter(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


func _root() -> Node:
	return Engine.get_main_loop().root


func _make_path(label: String) -> String:
	_path_counter += 1
	return "user://test_chronicle_scene_%s_%d_%d.json" % [label, Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _write_json(path: String, content_variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(content_variant))
	f.close()


func _legal_save(visited_events: Array = [], achieved_endings: Array = []) -> Dictionary:
	return {
		"version": 1,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
		"visited_events": visited_events,
		"achieved_endings": achieved_endings,
	}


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


# ---------------------------------------------------------------------------
# List rendering: unlocked vs. locked
# ---------------------------------------------------------------------------

func _test_chronicle_lists_unlocked_and_locked_chapters(check: Callable) -> void:
	var chapters_path := _make_path("chapters")
	_write_json(chapters_path, [
		{"id": "ch_a", "title_key": "chronicle.ch_01.title", "art": "", "unlock": {"type": "events_any", "ids": ["ev_seen"]}, "paragraphs": [{"event_id": "ev_seen", "text_key": "chronicle.ch_01.p1"}]},
		{"id": "ch_b", "title_key": "chronicle.ch_02.title", "art": "", "unlock": {"type": "ending", "id": "ending_never_reached"}, "paragraphs": [{"event_id": "ev_seen", "text_key": "chronicle.ch_02.p1"}]},
	])
	var save_path := _make_path("save")
	_write_json(save_path, _legal_save(["ev_seen"], []))

	Chronicle._test_chapters_path = chapters_path
	Chronicle._test_save_path = save_path
	var instance := _instantiate(check, "res://scenes/chronicle.tscn", "chronicle list")

	if instance != null:
		var list: VBoxContainer = instance.get_node("Layout/ContentRow/ChapterListScroll/ChapterList")
		check.call(list.get_child_count() == 2, "chronicle list: one button per chapter (got %d)" % list.get_child_count())
		if list.get_child_count() == 2:
			var unlocked_button: Button = list.get_child(0)
			var locked_button: Button = list.get_child(1)
			check.call(unlocked_button.text == tr("chronicle.ch_01.title"), "chronicle list: an unlocked chapter's button shows its real translated title (got '%s')" % unlocked_button.text)
			check.call(not unlocked_button.disabled, "chronicle list: an unlocked chapter's button is enabled")
			check.call(locked_button.text == tr("ui.chronicle.locked_title"), "chronicle list: a locked chapter's button shows the '？？？' placeholder (got '%s')" % locked_button.text)
			check.call(locked_button.disabled, "chronicle list: a locked chapter's button is disabled")

	_free(instance)
	Chronicle._test_chapters_path = ""
	Chronicle._test_save_path = ""
	_cleanup(chapters_path)
	_cleanup(save_path)


# ---------------------------------------------------------------------------
# Selecting an unlocked chapter
# ---------------------------------------------------------------------------

func _test_selecting_unlocked_chapter_populates_reading_pane(check: Callable) -> void:
	var chapters_path := _make_path("chapters_select")
	_write_json(chapters_path, [
		{"id": "ch_a", "title_key": "chronicle.ch_01.title", "art": "", "unlock": {"type": "events_any", "ids": ["ev_seen"]}, "paragraphs": [{"event_id": "ev_seen", "text_key": "chronicle.ch_01.p1"}]},
	])
	var save_path := _make_path("save_select")
	_write_json(save_path, _legal_save(["ev_seen"], []))

	Chronicle._test_chapters_path = chapters_path
	Chronicle._test_save_path = save_path
	var instance := _instantiate(check, "res://scenes/chronicle.tscn", "chronicle select")

	if instance != null:
		check.call(instance.has_method("_on_chapter_selected"), "chronicle select setup: _on_chapter_selected exists")
		instance.call("_on_chapter_selected", "ch_a")
		var label: Label = instance.get_node("Layout/ContentRow/ReadingScroll/ReadingColumn/ParagraphsLabel")
		check.call(label.text == tr("chronicle.ch_01.p1"), "chronicle select: choosing an unlocked chapter renders its paragraph text (got '%s')" % label.text)
		var art: TextureRect = instance.get_node("Layout/ContentRow/ReadingScroll/ReadingColumn/ChapterArt")
		check.call(not art.visible, "chronicle select: a chapter with art:\"\" keeps the ChapterArt TextureRect hidden")

	_free(instance)
	Chronicle._test_chapters_path = ""
	Chronicle._test_save_path = ""
	_cleanup(chapters_path)
	_cleanup(save_path)


## Positive counterpart to _test_selecting_unlocked_chapter_populates_reading_pane's
## art:"" (hidden) case: a chapter naming a real art file (ev_dock.png,
## reused from EventDB's real event art) must show the ChapterArt
## TextureRect with a real, non-null texture loaded.
func _test_selecting_chapter_with_real_art_shows_it(check: Callable) -> void:
	var chapters_path := _make_path("chapters_art")
	_write_json(chapters_path, [
		{"id": "ch_a", "title_key": "chronicle.ch_01.title", "art": "ev_dock", "unlock": {"type": "events_any", "ids": ["ev_seen"]}, "paragraphs": [{"event_id": "ev_seen", "text_key": "chronicle.ch_01.p1"}]},
	])
	var save_path := _make_path("save_art")
	_write_json(save_path, _legal_save(["ev_seen"], []))

	Chronicle._test_chapters_path = chapters_path
	Chronicle._test_save_path = save_path
	var instance := _instantiate(check, "res://scenes/chronicle.tscn", "chronicle art select")

	if instance != null:
		instance.call("_on_chapter_selected", "ch_a")
		var art: TextureRect = instance.get_node("Layout/ContentRow/ReadingScroll/ReadingColumn/ChapterArt")
		check.call(art.visible, "chronicle select: a chapter with a real art file shows the ChapterArt TextureRect")
		check.call(art.texture != null, "chronicle select: a chapter with a real art file loads a non-null texture")

	_free(instance)
	Chronicle._test_chapters_path = ""
	Chronicle._test_save_path = ""
	_cleanup(chapters_path)
	_cleanup(save_path)


# ---------------------------------------------------------------------------
# Back button
# ---------------------------------------------------------------------------

## Runtime smoke (calling the handler doesn't crash the instance) PLUS a
## source-text guard (the handler's own code literally targets meta.tscn) —
## same two-pronged technique run_settlement.gd's own tests use, since
## change_scene_to_file()'s actual scene swap is a deferred engine
## operation this synchronous -s test entry point never flushes (see
## scene_smoke_tests.gd's header note on why none of this codebase's
## "redirect" branches are asserted by inspecting the post-navigation
## scene tree).
func _test_back_button_returns_to_meta(check: Callable) -> void:
	var instance := _instantiate(check, "res://scenes/chronicle.tscn", "chronicle back button")
	if instance != null:
		instance.call("_on_back_pressed")
		check.call(is_instance_valid(instance), "chronicle back button: calling _on_back_pressed() does not crash the instance")
	_free(instance)

	var source := FileAccess.get_file_as_string("res://scenes/chronicle.gd")
	var handler_start := source.find("func _on_back_pressed")
	check.call(handler_start != -1, "chronicle.gd source: _on_back_pressed is defined")
	var handler_body := source.substr(handler_start) if handler_start != -1 else ""
	check.call(handler_body.find("res://scenes/meta.tscn") != -1, "chronicle.gd's _on_back_pressed() targets res://scenes/meta.tscn")


# ---------------------------------------------------------------------------
# Acceptance criterion 4: the full chain, no screenshot
# ---------------------------------------------------------------------------

## Appends one fixture choice to the REAL "ev_dock" event (the real
## events.json's entry event, and res://data/chapters.json's ch_01 unlock
## id) — never removes/replaces its real choices — so a run started with no
## entry_event override reaches an ending in one step while still visiting
## the real id the shipped chapters.json cares about. db.reload() at the
## end of run() undoes this.
func _install_dock_shortcut(db) -> void:
	var choices: Array = db._events["ev_dock"]["choices"]
	choices.append({"id": "fixture_chronicle_e2e_finish", "text_key": "fx.choice.text", "effects": {"ending": "ending_calm"}})


## Reads res://data/chapters.json with its own FileAccess+JSON parse —
## never through ChapterDB and never through the scene under test — so the
## e2e assertions below compare the rendered pane against an independent
## reading of the shipped data instead of re-encoding a chapter/paragraph
## count that every content pass changes.
func _shipped_chapters(check: Callable) -> Array:
	var file := FileAccess.open("res://data/chapters.json", FileAccess.READ)
	check.call(file != null, "e2e chronicle: the shipped data/chapters.json is readable")
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	check.call(parsed is Array and not (parsed as Array).is_empty(), "e2e chronicle: the shipped data/chapters.json parses as a non-empty array")
	return parsed as Array if parsed is Array else []


## What scenes/chronicle.gd's reading pane must show for `chapter_id`: every
## paragraph's translated text_key in file order, joined the way the pane
## joins them. Empty when the id is absent, which the caller asserts against.
func _expected_paragraphs(chapters: Array, chapter_id: String) -> String:
	for entry in chapters:
		if not (entry is Dictionary) or String((entry as Dictionary).get("id", "")) != chapter_id:
			continue
		var parts: Array[String] = []
		for p in ((entry as Dictionary).get("paragraphs", []) as Array):
			if p is Dictionary:
				parts.append(tr(String((p as Dictionary).get("text_key", ""))))
		return "\n\n".join(parts)
	return ""


func _test_full_chain_run_settle_meta_chronicle_open_chapter(check: Callable) -> void:
	var db = _db()
	_install_dock_shortcut(db)

	# 起一輪: a real run, no entry_event override -> starts at the real
	# first event (ev_dock), same as main_menu.gd's _on_start_pressed().
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var setup_errors: Array = state.setup_run(rng)
	check.call(setup_errors.is_empty(), "e2e setup: EventState.setup_run() succeeds (errors: %s)" % str(setup_errors))
	check.call((state.visited_events() as Array) == ["ev_dock"], "e2e setup: the run's entry event is the real 'ev_dock' (matches ch_01's real unlock condition)")

	var choices: Array = state.current_event().get("choices", [])
	var finish_index := -1
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == "fixture_chronicle_e2e_finish":
			finish_index = i
	check.call(finish_index != -1, "e2e setup: the injected fixture choice is present on the real ev_dock event")
	var choose_result := state.choose(finish_index)
	check.call(choose_result.get("ok", false) and state.outcome() == "ending_calm", "e2e setup: the run reaches ending_calm")
	EventState.active = state

	# 結算: ending.gd settles + persists on _ready(), same as a real playthrough.
	var save_path := _make_path("e2e_save")
	_cleanup(save_path)
	Ending._test_save_path = save_path
	Ending._last_settled_instance_id = -1
	var ending_instance := _instantiate(check, "res://scenes/ending.tscn", "e2e ending")
	_free(ending_instance)
	EventState.active = null

	var settled := SaveStore.new(save_path).load()
	check.call((settled.get("visited_events", []) as Array).has("ev_dock"), "e2e settlement: the persisted save records 'ev_dock' as visited")
	check.call((settled.get("achieved_endings", []) as Array).has("ending_calm"), "e2e settlement: the persisted save records 'ending_calm' as achieved")

	# meta: the reincarnation screen loads normally against the settled save
	# (proves the chain doesn't stop dead at the meta step).
	Meta._test_save_path = save_path
	var meta_instance := _instantiate(check, "res://scenes/meta.tscn", "e2e meta")
	_free(meta_instance)

	# 手記: the chronicle screen, reading the SAME settled save and the REAL
	# data/chapters.json (default path — ch_01/ch_02's real unlock
	# conditions are what's actually being exercised here).
	Chronicle._test_save_path = save_path
	Chronicle._test_chapters_path = ""
	var chronicle_instance := _instantiate(check, "res://scenes/chronicle.tscn", "e2e chronicle")

	if chronicle_instance != null:
		var shipped := _shipped_chapters(check)
		var list: VBoxContainer = chronicle_instance.get_node("Layout/ContentRow/ChapterListScroll/ChapterList")
		check.call(list.get_child_count() == shipped.size(), "e2e chronicle: every chapter the shipped data/chapters.json defines is listed (expected %d, got %d)" % [shipped.size(), list.get_child_count()])

		var ch01_button: Button = null
		for child in list.get_children():
			var button := child as Button
			if button != null and button.text == tr("chronicle.ch_01.title"):
				ch01_button = button
		check.call(ch01_button != null and not ch01_button.disabled, "e2e chronicle: ch_01 reads as unlocked (its events_any condition names 'ev_dock', which this run visited)")

		# 開章: actually open ch_01 and confirm its real prose renders.
		chronicle_instance.call("_on_chapter_selected", "ch_01")
		var label: Label = chronicle_instance.get_node("Layout/ContentRow/ReadingScroll/ReadingColumn/ParagraphsLabel")
		var expected := _expected_paragraphs(shipped, "ch_01")
		check.call(expected != "", "e2e chronicle: the shipped ch_01 has paragraphs to render")
		check.call(label.text == expected, "e2e chronicle: opening ch_01 renders its real prewritten paragraphs (got '%s')" % label.text)

	_free(chronicle_instance)

	Ending._test_save_path = ""
	Ending._last_settled_instance_id = -1
	Meta._test_save_path = ""
	Chronicle._test_save_path = ""
	Chronicle._test_chapters_path = ""
	_cleanup(save_path)
	db.reload()
