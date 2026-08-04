extends Control
## Reward scene (Wave 3) — shown after a non-boss victory. Reads the
## pending rewards/relic_granted that battle.gd hands off via this script's
## own static fields (the same static-handoff idea as RunState.active,
## since change_scene_to_file() has no built-in way to carry data into the
## next scene and the brief rules out adding a new autoload). Picking a
## slot (or skipping) resolves RunState's pending reward and advances to
## the next encounter.

const RunState := preload("res://src/run/run_state.gd")
const SFX := preload("res://scenes/sfx.gd")

const CARD_ART_DIR := "res://assets/art/cards/"

static var pending_rewards: Array = []
static var pending_relic_granted := ""

@onready var _title_label: Label = $Layout/TitleLabel
@onready var _relic_label: Label = $Layout/RelicLabel
@onready var _reward_container: HBoxContainer = $Layout/RewardContainer
@onready var _skip_button: Button = $Layout/SkipButton

## Re-entrancy guard: prevents a double-tapped skip/reward button from
## calling choose_reward()/advance() twice for the same encounter.
var _advancing := false


func _ready() -> void:
	if RunState.active == null:
		# Defensive: this scene should only ever be reached via battle.gd's
		# hand-off, which always sets RunState.active first. Same defense-
		# in-depth as battle.gd's own RunState.active == null handling.
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return

	_title_label.text = tr("ui.reward.title")
	_skip_button.text = tr("ui.reward.skip")

	if pending_relic_granted != "":
		var relic: Dictionary = CardDB.get_relic(pending_relic_granted)
		_relic_label.visible = true
		_relic_label.text = tr("ui.reward.relic_granted") % tr(String(relic.get("name_key", "")))
		SFX.play("relic_gain")
	else:
		_relic_label.visible = false

	_build_reward_buttons()


func _on_skip_pressed() -> void:
	SFX.play("click")
	if _advancing:
		return
	_advancing = true
	var result: Dictionary = RunState.active.choose_reward(-1)
	if not result.get("ok", false):
		push_error("choose_reward(-1) failed: %s" % str(result.get("reason", "")))
		_advancing = false
		return
	_go_to_next_encounter()


func _on_reward_pressed(index: int) -> void:
	SFX.play("click")
	if _advancing:
		return
	_advancing = true
	var result: Dictionary = RunState.active.choose_reward(index)
	if not result.get("ok", false):
		push_error("choose_reward(%d) failed: %s" % [index, str(result.get("reason", ""))])
		_advancing = false
		return
	_go_to_next_encounter()


func _build_reward_buttons() -> void:
	for child in _reward_container.get_children():
		_reward_container.remove_child(child)
		child.queue_free()

	for i in range(pending_rewards.size()):
		var card: Dictionary = pending_rewards[i]
		var box := VBoxContainer.new()

		var art := TextureRect.new()
		art.custom_minimum_size = Vector2(96, 128)
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_load_card_art(art, String(card.get("id", "")))
		box.add_child(art)

		var name_button := Button.new()
		name_button.text = tr("ui.battle.card_button") % [tr(String(card.get("name_key", ""))), int(card.get("cost", 0))]
		name_button.pressed.connect(_on_reward_pressed.bind(i))
		box.add_child(name_button)

		var desc_label := Label.new()
		desc_label.text = tr(String(card.get("desc_key", "")))
		box.add_child(desc_label)

		_reward_container.add_child(box)


## Missing art (e.g. a future card added without a matching PNG yet) hides
## the TextureRect and logs a push_error instead of crashing — same
## defensive pattern as battle.gd's enemy sprite loading.
func _load_card_art(art: TextureRect, card_id: String) -> void:
	var path := CARD_ART_DIR + card_id + ".png"
	if ResourceLoader.exists(path):
		art.texture = load(path)
		art.visible = true
	else:
		push_error("Card art missing for '%s': %s" % [card_id, path])
		art.visible = false


func _go_to_next_encounter() -> void:
	RunState.active.advance()
	# Clear the hand-off static fields so a stray future read of them (e.g.
	# a bug that re-shows this scene without battle.gd re-populating first)
	# can never surface this encounter's already-resolved reward data.
	pending_rewards = []
	pending_relic_granted = ""
	get_tree().change_scene_to_file("res://scenes/battle.tscn")
