extends Control
## Reward scene (Wave 3) — shown after a non-boss victory. Reads the
## pending rewards/relic_granted that battle.gd hands off via this script's
## own static fields (the same static-handoff idea as RunState.active,
## since change_scene_to_file() has no built-in way to carry data into the
## next scene and the brief rules out adding a new autoload). Picking a
## slot (or skipping) resolves RunState's pending reward and advances to
## the next encounter.

const RunState := preload("res://src/run/run_state.gd")

static var pending_rewards: Array = []
static var pending_relic_granted := ""

@onready var _title_label: Label = $Layout/TitleLabel
@onready var _relic_label: Label = $Layout/RelicLabel
@onready var _reward_container: HBoxContainer = $Layout/RewardContainer
@onready var _skip_button: Button = $Layout/SkipButton


func _ready() -> void:
	_title_label.text = tr("ui.reward.title")
	_skip_button.text = tr("ui.reward.skip")

	if pending_relic_granted != "":
		var relic: Dictionary = CardDB.get_relic(pending_relic_granted)
		_relic_label.visible = true
		_relic_label.text = tr("ui.reward.relic_granted") % tr(String(relic.get("name_key", "")))
	else:
		_relic_label.visible = false

	_build_reward_buttons()


func _on_skip_pressed() -> void:
	RunState.active.choose_reward(-1)
	_go_to_next_encounter()


func _on_reward_pressed(index: int) -> void:
	RunState.active.choose_reward(index)
	_go_to_next_encounter()


func _build_reward_buttons() -> void:
	for child in _reward_container.get_children():
		_reward_container.remove_child(child)
		child.queue_free()

	for i in range(pending_rewards.size()):
		var card: Dictionary = pending_rewards[i]
		var box := VBoxContainer.new()

		var name_button := Button.new()
		name_button.text = tr("ui.battle.card_button") % [tr(String(card.get("name_key", ""))), int(card.get("cost", 0))]
		name_button.pressed.connect(_on_reward_pressed.bind(i))
		box.add_child(name_button)

		var desc_label := Label.new()
		desc_label.text = tr(String(card.get("desc_key", "")))
		box.add_child(desc_label)

		_reward_container.add_child(box)


func _go_to_next_encounter() -> void:
	RunState.active.advance()
	get_tree().change_scene_to_file("res://scenes/battle.tscn")
