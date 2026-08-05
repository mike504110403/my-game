extends Control
## Battle scene (Wave 3) — thin UI over src/battle/battle_state.gd, driven
## by the current run (RunState.active). All game rules live in
## BattleState/RunState; this script only renders state, forwards button
## presses, and — once the battle is decided — settles it through RunState
## and transitions to the reward or settlement scene. All player-visible
## strings go through tr(key); no hardcoded literals.

const BattleState := preload("res://src/battle/battle_state.gd")
const RunState := preload("res://src/run/run_state.gd")
const RewardScreen := preload("res://scenes/reward.gd")

const BACKGROUND_PATH := "res://assets/art/bg/battle.png"
const ENEMY_ART_DIR := "res://assets/art/enemies/"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _enemy_sprite: TextureRect = $Layout/EnemyRow/EnemySprite
@onready var _progress_label: Label = $Layout/RunProgressLabel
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
var _run: RunState
var _enemy_max_hp := 0
var _setup_failed := false
var _setup_errors: Array = []
var _settled := false


func _ready() -> void:
	_load_background()
	_run = RunState.active

	if _run == null:
		_setup_failed = true
		_setup_errors = ["RunState.active not set — start a run from the main menu"]
	else:
		var battle := _run.begin_battle()
		if battle == null:
			_setup_failed = true
			_setup_errors = _run.last_errors()
		else:
			_battle = battle
			var enemy_data: Dictionary = CardDB.get_enemy(_run.current_enemy_id())
			_enemy_max_hp = int(enemy_data.get("max_hp", 0))
			_progress_label.text = tr("ui.battle.run_progress") % [_run.encounter_index(), _run.total_encounters()]
			_load_enemy_sprite(_run.current_enemy_id())
			# Opening hand (5 cards) is dealt as part of begin_battle() with no
			# event dict of its own to read a "drawn" count off of — unlike
			# end_turn()'s new_turn.drawn — so this one card_draw play is a
			# one-time exception to the "read events, don't infer" rule below.
			SFX.play("card_draw")

	if _setup_failed:
		push_error("Battle setup failed: %s" % str(_setup_errors))
		_enemy_sprite.visible = false

	_end_turn_button.text = tr("ui.battle.end_turn")
	_back_button.text = tr("ui.battle.back")
	_refresh()


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Battle background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


## Loads this encounter's enemy sprite. A missing file (e.g. a future enemy
## added to data/enemies.json without matching art yet) hides the sprite and
## logs a push_error instead of crashing — the battle is fully playable
## without it, just missing the illustration.
func _load_enemy_sprite(enemy_id: String) -> void:
	var path := ENEMY_ART_DIR + enemy_id + ".png"
	if ResourceLoader.exists(path):
		_enemy_sprite.texture = load(path)
		_enemy_sprite.visible = true
	else:
		push_error("Enemy sprite missing for '%s': %s" % [enemy_id, path])
		_enemy_sprite.visible = false


func _on_end_turn_pressed() -> void:
	SFX.play("click")
	var result: Dictionary = _battle.end_turn()
	_play_end_turn_sfx(result)
	_refresh()


func _on_back_pressed() -> void:
	SFX.play("click")
	RunState.active = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _on_card_pressed(hand_index: int) -> void:
	SFX.play("click")
	# san_cost is read directly off the card about to be played, not
	# inferred from a before/after SAN diff — play_card()'s returned
	# "events" only covers this card's *effects* array (see
	# _execute_player_effect()); the implicit blasphemous san_cost
	# deduction (SAN rule 1) happens before that loop and never becomes
	# an event of its own, so it has no other seam to read from.
	var hand: Array = _battle.hand()
	var card: Dictionary = hand[hand_index] if hand_index >= 0 and hand_index < hand.size() else {}
	var san_cost: int = int(card.get("san_cost", 0))
	# Read before play_card(): SAN already at 0 means a blasphemous card
	# can't lose any more, so no san_loss sting plays for it.
	var san_before: int = _battle.player_san()

	var result: Dictionary = _battle.play_card(hand_index)
	if result.get("ok", false):
		SFX.play("card_play")
		# san_cost and this card's effects (an OP_SAN_DAMAGE effect, e.g. a
		# madness card's self-inflicted san_damage) can both cost SAN on the
		# same card play — share one flag so san_loss.wav plays at most once
		# per press instead of twice in the same frame.
		var san_loss_triggered: bool = san_cost > 0 and san_before > 0
		if _card_effects_cause_san_loss(result.get("events", [])):
			san_loss_triggered = true
		if san_loss_triggered:
			SFX.play("san_loss")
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

	_hp_label.text = tr("ui.battle.hp") % [_battle.player_hp(), _battle.player_max_hp()]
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
	if over:
		_outcome_label.text = tr("ui.battle.victory") if _battle.outcome() == BattleState.OUTCOME_VICTORY else tr("ui.battle.defeat")
		# settle_battle() must run exactly once per decided battle — _refresh()
		# is called from both play_card() and end_turn() handlers, and a
		# lethal card play followed immediately by _refresh() must not race a
		# second call before the scene transition takes effect. The same
		# _settled guard also makes victory/defeat.wav fire exactly once.
		if not _settled:
			_settled = true
			SFX.play("victory" if _battle.outcome() == BattleState.OUTCOME_VICTORY else "defeat")
			_handle_battle_over()


## Writes this battle's result back into the run and moves on: to the
## settlement scene if the run itself is decided (any defeat, or a boss
## victory), otherwise to the reward scene for this encounter's 3 reward
## slots (handed off via RewardScreen's static fields — see reward.gd).
func _handle_battle_over() -> void:
	var settle: Dictionary = _run.settle_battle(_battle)
	if not settle.get("ok", false):
		# Defensive: _settled already guards against calling this twice for
		# the same battle, so this should be unreachable — but if RunState
		# ever refuses (state-machine mismatch), fall back to the setup-failed
		# UI (generic message + back button) so the player is never stuck on
		# a screen with no exit.
		push_error("settle_battle() failed: %s" % str(settle.get("reason", "")))
		_setup_failed = true
		_refresh()
		return
	if _run.run_outcome() != RunState.OUTCOME_ONGOING:
		get_tree().change_scene_to_file("res://scenes/settlement.tscn")
		return

	RewardScreen.pending_rewards = settle.get("rewards", [])
	RewardScreen.pending_relic_granted = String(settle.get("relic_granted", ""))
	get_tree().change_scene_to_file("res://scenes/reward.tscn")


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
		BattleState.OP_BLOCK:
			return tr("ui.battle.intent_block") % value
		BattleState.OP_APPLY_STATUS:
			return tr("ui.battle.intent_buff") % value
		_:
			return tr("ui.battle.intent_unknown")


## Reads play_card()'s "events" array (one dict per effect the played card
## executed — see BattleState._execute_player_effect()) for an OP_SAN_DAMAGE
## effect (a card whose *effect*, not its san_cost, costs SAN — e.g. a
## madness card's self-inflicted san_damage). Returns whether one fired,
## rather than playing san_loss.wav directly, so the caller can fold this
## into the same one-play-per-press flag as the san_cost check.
func _card_effects_cause_san_loss(events: Array) -> bool:
	for event in events:
		if not (event is Dictionary):
			continue
		var op := String((event as Dictionary).get("op", ""))
		if op == BattleState.OP_SAN_DAMAGE and int((event as Dictionary).get("san_lost", 0)) > 0:
			return true
	return false


## Reads end_turn()'s enemy_events (the resolved enemy intent, see
## BattleState._execute_enemy_intent()) and new_turn (the following player
## turn's setup, see BattleState._start_player_turn()) dictionaries for the
## sounds their outcomes imply — never a before/after stat diff computed
## here.
func _play_end_turn_sfx(result: Dictionary) -> void:
	if not result.get("ok", false):
		return
	for event in (result.get("enemy_events", []) as Array):
		if not (event is Dictionary):
			continue
		var op := String((event as Dictionary).get("op", ""))
		match op:
			BattleState.OP_DAMAGE:
				if int((event as Dictionary).get("hp_lost", 0)) > 0:
					SFX.play("hit")
				if int((event as Dictionary).get("block_absorbed", 0)) > 0:
					SFX.play("block")
			BattleState.OP_SAN_DAMAGE:
				if int((event as Dictionary).get("san_lost", 0)) > 0:
					SFX.play("san_loss")

	var new_turn: Dictionary = result.get("new_turn", {})
	if int(new_turn.get("drawn", 0)) > 0:
		SFX.play("card_draw")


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
