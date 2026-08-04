extends Control
## Settlement scene — shown once a run is decided (victory or defeat).
## Clears RunState.active on the way back to the main menu so a finished
## run is never reused for a new one. All player-visible strings go
## through tr(key); no hardcoded literals.

const RunState := preload("res://src/run/run_state.gd")

@onready var _outcome_label: Label = $Layout/OutcomeLabel
@onready var _back_button: Button = $Layout/BackButton


func _ready() -> void:
	var outcome := RunState.active.run_outcome() if RunState.active != null else RunState.OUTCOME_DEFEAT
	_outcome_label.text = tr("ui.settlement.victory") if outcome == RunState.OUTCOME_VICTORY else tr("ui.settlement.defeat")
	_back_button.text = tr("ui.battle.back")


func _on_back_pressed() -> void:
	RunState.active = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
