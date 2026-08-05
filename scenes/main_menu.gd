extends Control
## Main menu — wires "Start" to a fresh EventState and the first event.
## All player-visible strings go through tr(key); no hardcoded literals.

const EventState := preload("res://src/events/event_state.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _title_label: Label = $VBoxContainer/TitleLabel
@onready var _start_button: Button = $VBoxContainer/StartButton
@onready var _quit_button: Button = $VBoxContainer/QuitButton


func _ready() -> void:
	_load_background()
	_title_label.text = tr("ui.main_menu.title")
	_start_button.text = tr("ui.main_menu.start")
	_quit_button.text = tr("ui.main_menu.quit")


## Loads the menu background art. Guarded by ResourceLoader.exists() per the
## brief's art-loading rule; a missing file hides the TextureRect rather
## than crashing (same defensive pattern as battle.gd's enemy sprite and
## reward.gd's card art).
func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Main menu background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _on_start_pressed() -> void:
	SFX.play("click")
	# validate_data() specifically, NOT validate() — validate() also checks
	# translations/strings.csv against the compiled .translation resources,
	# and strings.csv is a dev-only import source file that never ships in
	# an exported .pck. Gating on the wider validate() here soft-locked
	# every exported build's "Start" button permanently (P1 fix-round
	# BLOCKER) since the CSV read fails outright post-export. See
	# EventDB.validate_data()'s doc comment and tools/export_smoke.gd.
	var validation_errors: Array = EventDB.validate_data()
	if not validation_errors.is_empty():
		# Soft lock: refuse to start a run against known-bad data instead of
		# handing the player a broken/unreachable event chain. See fix
		# brief item T1.
		push_error("EventDB.validate_data() found errors, refusing to start a run: %s" % str(validation_errors))
		return

	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var errors: Array = state.setup_run(rng)
	if not errors.is_empty():
		push_error("EventState.setup_run() failed: %s" % str(errors))
		return

	EventState.active = state
	get_tree().change_scene_to_file("res://scenes/event.tscn")


func _on_quit_pressed() -> void:
	SFX.play("click")
	get_tree().quit()
