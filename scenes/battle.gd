extends Control
## Battle placeholder — no gameplay yet, just proves scene switching works.
## Wave 2 replaces the body of this scene with the real battle loop.

@onready var _placeholder_label: Label = $VBoxContainer/PlaceholderLabel
@onready var _back_button: Button = $VBoxContainer/BackButton


func _ready() -> void:
	_placeholder_label.text = tr("ui.battle.placeholder")
	_back_button.text = tr("ui.battle.back")


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
