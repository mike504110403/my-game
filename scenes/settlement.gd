extends Control
## Settlement scene — shown once a run is decided (victory or defeat).
## Clears RunState.active on the way back to the main menu so a finished
## run is never reused for a new one. All player-visible strings go
## through tr(key); no hardcoded literals.

const RunState := preload("res://src/run/run_state.gd")
const SFX := preload("res://scenes/sfx.gd")

## Reuses the main menu's background, per the brief — settlement bookends
## the run at the same visual "home base" the player started from.
const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _outcome_label: Label = $Layout/OutcomeLabel
@onready var _back_button: Button = $Layout/BackButton


func _ready() -> void:
	_load_background()
	var outcome := RunState.active.run_outcome() if RunState.active != null else RunState.OUTCOME_DEFEAT
	_outcome_label.text = tr("ui.settlement.victory") if outcome == RunState.OUTCOME_VICTORY else tr("ui.settlement.defeat")
	_back_button.text = tr("ui.battle.back")


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Settlement background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _on_back_pressed() -> void:
	SFX.play("click")
	RunState.active = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
