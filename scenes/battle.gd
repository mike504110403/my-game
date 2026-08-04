extends Control
## Battle scene (Wave 2) — thin UI over src/battle/battle_state.gd.
## All game rules live in BattleState; this script only renders its state
## and forwards button presses into play_card()/end_turn(). All player-
## visible strings go through tr(key); no hardcoded literals.

const BattleState := preload("res://src/battle/battle_state.gd")

@onready var _hp_label: Label = $Layout/PlayerRow/HPLabel
@onready var _san_label: Label = $Layout/PlayerRow/SANLabel
@onready var _energy_label: Label = $Layout/PlayerRow/EnergyLabel
@onready var _block_label: Label = $Layout/PlayerRow/BlockLabel
@onready var _enemy_hp_label: Label = $Layout/EnemyRow/EnemyHPLabel
@onready var _intent_label: Label = $Layout/EnemyRow/IntentLabel
@onready var _deck_discard_label: Label = $Layout/DeckDiscardLabel
@onready var _hand_container: HBoxContainer = $Layout/HandContainer
@onready var _end_turn_button: Button = $Layout/EndTurnButton
@onready var _outcome_label: Label = $Layout/OutcomeLabel
@onready var _back_button: Button = $Layout/BackButton

var _battle: BattleState
var _enemy_id := ""
var _enemy_max_hp := 0
var _setup_failed := false
var _setup_errors: Array = []


func _ready() -> void:
	_battle = BattleState.new()

	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var enemies: Array = CardDB.all_enemies()
	if not enemies.is_empty():
		_enemy_id = String(enemies[rng.randi_range(0, enemies.size() - 1)].get("id", ""))

	var errors: Array = _battle.setup(_enemy_id, rng)
	if not errors.is_empty():
		push_error("BattleState.setup() failed: %s" % str(errors))
		_setup_failed = true
		_setup_errors = errors
	else:
		# Cache max_hp once — _refresh() runs every button press and has no
		# reason to round-trip through CardDB on each call for a value that
		# never changes during a battle.
		var enemy_data: Dictionary = CardDB.get_enemy(_enemy_id)
		_enemy_max_hp = int(enemy_data.get("max_hp", 0))

	_end_turn_button.text = tr("ui.battle.end_turn")
	_back_button.text = tr("ui.battle.back")
	_refresh()


func _on_end_turn_pressed() -> void:
	_battle.end_turn()
	_refresh()


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _on_card_pressed(hand_index: int) -> void:
	_battle.play_card(hand_index)
	_refresh()


func _refresh() -> void:
	if _setup_failed:
		_hand_container.visible = false
		_end_turn_button.visible = false
		_outcome_label.visible = true
		# Detailed diagnostics stay in push_error (see _ready); players only see a generic message.
		_outcome_label.text = tr("ui.battle.setup_failed")
		_back_button.visible = true
		return

	_hp_label.text = tr("ui.battle.hp") % [_battle.player_hp(), BattleState.PLAYER_MAX_HP]
	_san_label.text = tr("ui.battle.san") % [_battle.player_san(), BattleState.PLAYER_MAX_SAN]
	_energy_label.text = tr("ui.battle.energy") % [_battle.energy(), BattleState.PLAYER_MAX_ENERGY]
	_block_label.text = tr("ui.battle.block") % _battle.player_block()

	_enemy_hp_label.text = tr("ui.battle.enemy_hp") % [_battle.enemy_hp(), _enemy_max_hp]
	_intent_label.text = _intent_text(_battle.enemy_intent())

	_deck_discard_label.text = tr("ui.battle.deck_discard") % [_battle.deck_count(), _battle.discard_count()]

	_rebuild_hand_buttons()

	var over := _battle.outcome() != BattleState.OUTCOME_ONGOING
	_end_turn_button.visible = not over
	_hand_container.visible = not over
	_outcome_label.visible = over
	_back_button.visible = over
	if over:
		_outcome_label.text = tr("ui.battle.victory") if _battle.outcome() == BattleState.OUTCOME_VICTORY else tr("ui.battle.defeat")


func _intent_text(intent: Dictionary) -> String:
	if intent.is_empty():
		return ""
	var op := String(intent.get("op", ""))
	var value := int(intent.get("value", 0))
	match op:
		BattleState.OP_DAMAGE:
			return tr("ui.battle.intent_damage") % value
		BattleState.OP_SAN_DAMAGE:
			return tr("ui.battle.intent_san") % value
		_:
			return tr("ui.battle.intent_unknown")


func _rebuild_hand_buttons() -> void:
	for child in _hand_container.get_children():
		_hand_container.remove_child(child)
		child.queue_free()

	var hand: Array = _battle.hand()
	var energy: int = _battle.energy()
	for i in range(hand.size()):
		var card: Dictionary = hand[i]
		var cost: int = int(card.get("cost", 0))
		var button := Button.new()
		button.text = tr("ui.battle.card_button") % [tr(String(card.get("name_key", ""))), cost]
		button.disabled = cost > energy
		button.pressed.connect(_on_card_pressed.bind(i))
		_hand_container.add_child(button)
