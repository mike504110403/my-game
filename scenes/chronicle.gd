extends Control
## Chronicle ("手記") reading screen (chronicle-engine wave, ADR 0007:
## docs/adr/0007-prewritten-chronicle.md) — lists every chapter from
## data/chapters.json via ChapterDB, showing unlocked ones by their real
## title and locked ones behind a "？？？" placeholder
## (ui.chronicle.locked_title), and renders the selected chapter's art +
## paragraphs in a reading column. Reached from scenes/meta.gd's "手記"
## entry button; Back returns there. All player-visible strings go through
## tr(key); no hardcoded literals.
##
## Unlock is judged against SaveStore's visited_events/achieved_endings
## fields (see that class's schema doc comment) — this scene never mutates
## either; only RunSettlement.settle() (at run end) writes them.

const SaveStore := preload("res://src/meta/save_store.gd")
const ChapterDB := preload("res://src/data/chapter_db.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"
## Chapter art shares events' art directory — see the brief's "沿用
## assets/art/events/ 的檔名字串" and ChapterDB.ART_DIR.
const ART_DIR := "res://assets/art/events/"

## Test-only path injection, same discipline as scenes/meta.gd's
## `_test_save_path` / scenes/main_menu.gd's `_test_skill_tree_path`.
static var _test_save_path := ""
static var _test_chapters_path := ""

@onready var _background: TextureRect = $BackgroundTexture
@onready var _title_label: Label = $Layout/TitleLabel
@onready var _chapter_list: VBoxContainer = $Layout/ContentRow/ChapterListScroll/ChapterList
@onready var _chapter_art: TextureRect = $Layout/ContentRow/ReadingScroll/ReadingColumn/ChapterArt
@onready var _paragraphs_label: Label = $Layout/ContentRow/ReadingScroll/ReadingColumn/ParagraphsLabel
@onready var _back_button: Button = $Layout/BackButton

var _db: ChapterDB
var _save: Dictionary


func _ready() -> void:
	_load_background()
	_title_label.text = tr("ui.chronicle.title")
	_back_button.text = tr("ui.chronicle.back")

	var store := SaveStore.new() if _test_save_path == "" else SaveStore.new(_test_save_path)
	_save = store.load()
	_db = ChapterDB.new() if _test_chapters_path == "" else ChapterDB.new(_test_chapters_path)

	_rebuild_chapter_list()
	_clear_reading_pane()


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Chronicle background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


## save.get(key, []) rather than assuming the key exists — see SaveStore's
## schema doc comment: visited_events/achieved_endings are optional fields,
## absent == empty set, for backward compatibility with pre-chronicle-engine
## save files.
func _visited_events() -> Array:
	return _save.get("visited_events", [])


func _achieved_endings() -> Array:
	return _save.get("achieved_endings", [])


## One button per chapter (file order) — unlocked ones show the real title
## and open on press; locked ones show ui.chronicle.locked_title and are
## disabled, matching meta.gd's "one row regardless of status" listing
## convention (_rebuild_tree_list()/_rebuild_vault_list()).
func _rebuild_chapter_list() -> void:
	for child in _chapter_list.get_children():
		_chapter_list.remove_child(child)
		child.queue_free()

	for chapter in _db.all_chapters():
		var id := String(chapter.get("id", ""))
		var unlocked := ChapterDB.is_unlocked(chapter, _visited_events(), _achieved_endings())

		var button := Button.new()
		if unlocked:
			button.text = tr(String(chapter.get("title_key", "")))
			button.pressed.connect(_on_chapter_selected.bind(id))
		else:
			button.text = tr("ui.chronicle.locked_title")
			button.disabled = true
		_chapter_list.add_child(button)


func _clear_reading_pane() -> void:
	_chapter_art.visible = false
	_paragraphs_label.text = ""


## Only reachable for an unlocked chapter's button (locked buttons are
## disabled and never wired to this handler — see _rebuild_chapter_list()).
func _on_chapter_selected(id: String) -> void:
	SFX.play("click")
	var chapter := _db.get_chapter(id)
	if chapter.is_empty():
		return

	_load_art(String(chapter.get("art", "")))

	var lines: Array[String] = []
	for paragraph in (chapter.get("paragraphs", []) as Array):
		lines.append(tr(String((paragraph as Dictionary).get("text_key", ""))))
	_paragraphs_label.text = "\n\n".join(lines)


## art empty or the file missing hides the TextureRect and logs a
## push_error instead of crashing — same defensive pattern as
## scenes/event.gd's _load_art().
func _load_art(art_name: String) -> void:
	if art_name == "":
		_chapter_art.visible = false
		return
	var path := ART_DIR + art_name + ".png"
	if ResourceLoader.exists(path):
		_chapter_art.texture = load(path)
		_chapter_art.visible = true
	else:
		push_error("Chronicle chapter art missing for '%s': %s" % [art_name, path])
		_chapter_art.visible = false


func _on_back_pressed() -> void:
	SFX.play("click")
	get_tree().change_scene_to_file("res://scenes/meta.tscn")
