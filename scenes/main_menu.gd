extends Control
## Main menu — placeholder scene, wires to the battle placeholder scene.
## All player-visible strings go through tr(key); no hardcoded literals.

@onready var _title_label: Label = $VBoxContainer/TitleLabel
@onready var _start_button: Button = $VBoxContainer/StartButton
@onready var _quit_button: Button = $VBoxContainer/QuitButton


func _ready() -> void:
	_title_label.text = tr("ui.main_menu.title")
	_start_button.text = tr("ui.main_menu.start")
	_quit_button.text = tr("ui.main_menu.quit")


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()
