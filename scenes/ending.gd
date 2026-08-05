extends Control
## Ending scene (P1) — shown once a run reaches an ending (EventState's
## outcome() != ""). Reads the ending's data straight from the EventDB
## autoload (global singleton access — this scene is reached through the
## normal main_scene tree, not a custom -s entry point, so EventDB resolves
## the same way the old card/enemy registry used to in the pre-pivot battle
## scenes). Clears
## EventState.active on the way back to the main menu so a finished run is
## never reused for a new one. All player-visible strings go through
## tr(key); no hardcoded literals.

const EventState := preload("res://src/events/event_state.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _outcome_label: Label = $Layout/OutcomeLabel
@onready var _back_button: Button = $Layout/BackButton


func _ready() -> void:
	_load_background()

	var ending_id := EventState.active.outcome() if EventState.active != null else ""
	if ending_id == "":
		# Defensive: this scene should only ever be reached via event.gd's
		# hand-off once outcome() != "" — same defense-in-depth as the old
		# the pre-pivot reward scene's active-run null handling.
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return

	var ending: Dictionary = EventDB.get_ending(ending_id)
	_outcome_label.text = tr(String(ending.get("text_key", "")))
	_back_button.text = tr("ui.ending.back")

	var is_good_tone := String(ending.get("tone", "")) == "good"
	SFX.play("victory" if is_good_tone else "defeat")


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Ending background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _on_back_pressed() -> void:
	SFX.play("click")
	EventState.active = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
