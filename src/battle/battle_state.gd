extends RefCounted
class_name BattleState
## BattleState — headless battle loop logic (Wave 2).
##
## Pure logic, no scene-tree dependency beyond reaching the CardDB autoload
## for card/enemy data. All randomness (shuffling, SAN-rule-3 discard) goes
## through an externally injected RandomNumberGenerator so battles are
## reproducible from a seed — no bare randi()/randf() anywhere in this file.
##
## Public seam (what tests and scenes/battle.gd depend on):
##   setup(enemy_id, rng) -> Array[String]   error list, empty == success
##   play_card(hand_index) -> Dictionary     {ok:false, reason} on illegal input
##   end_turn() -> Dictionary                enemy action + new-turn summary
##   hand() / energy() / player_hp() / player_san() / player_block()
##   enemy_hp() / enemy_intent() / deck_count() / discard_count() / outcome()
##
## Everything else (effect execution, status bookkeeping, deck/discard
## management) is an implementation detail.
##
## Design note on apply_status: which status an apply_status effect grants
## is carried explicitly by an optional "status" key on the effect/intent
## dictionary (whitelisted against KNOWN_STATUSES). There is no inference
## from "target" — target only decides *who* receives the status (self vs.
## enemy), not *which* status it is. An effect with no "status" key, or one
## outside the whitelist, is flagged by setup()'s pre-flight scan
## (_scan_card_statuses / _scan_enemy_statuses) and never crashes at
## execution time.

const PLAYER_MAX_HP := 70
const PLAYER_MAX_SAN := 50
const PLAYER_MAX_ENERGY := 3
const CARDS_PER_TURN := 5

const TARGET_SELF := "self"

const OP_DAMAGE := "damage"
const OP_BLOCK := "block"
const OP_DRAW := "draw"
const OP_ENERGY := "energy"
const OP_SAN_DAMAGE := "san_damage"
const OP_HEAL := "heal"
const OP_APPLY_STATUS := "apply_status"

const STATUS_STRENGTH := "strength"
const STATUS_VULNERABLE := "vulnerable"
const KNOWN_STATUSES: Array[String] = [STATUS_STRENGTH, STATUS_VULNERABLE]

## Vulnerable damage multiplier, floored to the nearest integer. Not
## specified further by the brief; fixed here as a single documented
## definition rather than left ambiguous per call site.
const VULNERABLE_MULTIPLIER := 1.5

const OUTCOME_ONGOING := "ongoing"
const OUTCOME_VICTORY := "victory"
const OUTCOME_DEFEAT := "defeat"

var _player_hp := PLAYER_MAX_HP
var _player_san := PLAYER_MAX_SAN
var _player_energy := PLAYER_MAX_ENERGY
var _player_block := 0
var _player_strength := 0
var _player_vulnerable_turns := 0

var _enemy_id := ""
var _enemy_hp := 0
var _enemy_max_hp := 0
var _enemy_block := 0
var _enemy_strength := 0
var _enemy_vulnerable_turns := 0
var _enemy_pattern: Array = []
var _enemy_pattern_index := 0

var _deck: Array[String] = []
var _hand: Array[String] = []
var _discard: Array[String] = []

var _outcome := OUTCOME_ONGOING
var _rng: RandomNumberGenerator


# ---------------------------------------------------------------------------
# Public seam
# ---------------------------------------------------------------------------

## Initializes a fresh battle against enemy_id, drawing the opening hand.
## Returns an error list (empty == success); on any error, state is left
## untouched (caller should not proceed to play_card()/end_turn()).
func setup(enemy_id: String, rng: RandomNumberGenerator) -> Array[String]:
	var errors: Array[String] = []
	if rng == null:
		errors.append("rng must not be null")
		return errors

	var db := _card_db()
	if db == null:
		errors.append("CardDB autoload not found")
		return errors

	var enemy: Dictionary = db.get_enemy(enemy_id)
	if enemy.is_empty():
		errors.append("unknown enemy_id '%s'" % enemy_id)
		return errors

	var deck_ids: Array[String] = []
	for card in db.all_cards():
		# Scan ALL cards (madness included) — madness cards stay out of the
		# starting deck but can still enter play later (SAN rule 2, Wave 3),
		# so their statuses must pass the whitelist too.
		_scan_card_statuses(card, errors)
		if String(card.get("type", "")) == "madness":
			continue
		deck_ids.append(String(card.get("id", "")))

	_scan_enemy_statuses(enemy, errors)

	if not errors.is_empty():
		return errors

	_rng = rng

	_player_hp = PLAYER_MAX_HP
	_player_san = PLAYER_MAX_SAN
	_player_energy = PLAYER_MAX_ENERGY
	_player_block = 0
	_player_strength = 0
	_player_vulnerable_turns = 0

	_enemy_id = enemy_id
	_enemy_max_hp = int(enemy.get("max_hp", 0))
	_enemy_hp = _enemy_max_hp
	_enemy_block = 0
	_enemy_strength = 0
	_enemy_vulnerable_turns = 0
	_enemy_pattern = enemy.get("intent_pattern", []) as Array
	_enemy_pattern_index = 0

	_deck = deck_ids
	_shuffle(_deck)
	_hand.clear()
	_discard.clear()

	_outcome = OUTCOME_ONGOING
	_draw_cards(CARDS_PER_TURN)

	return errors


## Plays the card at hand_index. Illegal actions (bad index, insufficient
## energy) return {ok:false, reason:String} and never crash or mutate state.
func play_card(hand_index: int) -> Dictionary:
	if _outcome != OUTCOME_ONGOING:
		return {"ok": false, "reason": "battle_over"}
	if hand_index < 0 or hand_index >= _hand.size():
		return {"ok": false, "reason": "invalid_index"}

	var card_id: String = _hand[hand_index]
	var card: Dictionary = _get_card(card_id)
	if card.is_empty():
		# Trust boundary: a hand id that no longer resolves in CardDB must not
		# become a dead card stuck in hand forever — discard it like any other
		# played card and report the failure.
		_hand.remove_at(hand_index)
		_discard.append(card_id)
		return {"ok": false, "reason": "unknown_card"}

	var cost: int = int(card.get("cost", 0))
	if _player_energy < cost:
		return {"ok": false, "reason": "insufficient_energy"}

	_player_energy -= cost
	_hand.remove_at(hand_index)
	_discard.append(card_id)

	# SAN rule 1: blasphemous cards cost SAN regardless of current SAN,
	# clamped at 0 rather than blocking the play.
	var san_cost: int = int(card.get("san_cost", 0))
	if san_cost > 0:
		_player_san = max(0, _player_san - san_cost)

	var events: Array = []
	for effect in (card.get("effects", []) as Array):
		if not (effect is Dictionary):
			continue
		events.append(_execute_player_effect(effect))
		_update_outcome()
		if _outcome != OUTCOME_ONGOING:
			break

	return {"ok": true, "card_id": card_id, "events": events, "outcome": _outcome}


## Resolves the enemy's turn (its current intent) and, if the battle is
## still ongoing, starts the player's next turn (block reset, energy
## refill, draw-to-5, SAN-rule-3 discard).
func end_turn() -> Dictionary:
	if _outcome != OUTCOME_ONGOING:
		return {"ok": false, "reason": "battle_over"}

	_discard.append_array(_hand)
	_hand.clear()

	var enemy_events: Array = []
	if not _enemy_pattern.is_empty():
		var intent: Dictionary = _enemy_pattern[_enemy_pattern_index % _enemy_pattern.size()]
		enemy_events.append(_execute_enemy_intent(intent))
		_enemy_pattern_index = (_enemy_pattern_index + 1) % _enemy_pattern.size()
		_update_outcome()

	var new_turn: Dictionary = {}
	if _outcome == OUTCOME_ONGOING:
		new_turn = _start_player_turn()

	return {"ok": true, "enemy_events": enemy_events, "new_turn": new_turn, "outcome": _outcome}


func hand() -> Array:
	var out: Array = []
	for id in _hand:
		out.append(_get_card(id))
	return out


func energy() -> int:
	return _player_energy


func player_hp() -> int:
	return _player_hp


func player_san() -> int:
	return _player_san


func player_block() -> int:
	return _player_block


func enemy_hp() -> int:
	return _enemy_hp


func enemy_intent() -> Dictionary:
	if _enemy_pattern.is_empty():
		return {}
	return (_enemy_pattern[_enemy_pattern_index % _enemy_pattern.size()] as Dictionary).duplicate(true)


func deck_count() -> int:
	return _deck.size()


func discard_count() -> int:
	return _discard.size()


func outcome() -> String:
	return _outcome


# ---------------------------------------------------------------------------
# Internal: effect execution (player side)
# ---------------------------------------------------------------------------

func _execute_player_effect(effect: Dictionary) -> Dictionary:
	var op := String(effect.get("op", ""))
	var value := int(effect.get("value", 0))
	var target := String(effect.get("target", TARGET_SELF))

	match op:
		OP_DAMAGE:
			return _resolve_card_damage(value, target)
		OP_BLOCK:
			return _apply_block(value, target)
		OP_DRAW:
			return {"op": op, "drawn": _draw_cards(value)}
		OP_ENERGY:
			_player_energy += value
			return {"op": op, "energy": _player_energy}
		OP_SAN_DAMAGE:
			var before := _player_san
			_player_san = max(0, _player_san - value)
			return {"op": op, "san_lost": before - _player_san}
		OP_HEAL:
			var before_hp := _player_hp
			_player_hp = min(PLAYER_MAX_HP, _player_hp + value)
			return {"op": op, "healed": _player_hp - before_hp}
		OP_APPLY_STATUS:
			return _apply_status(effect, target)
		_:
			return {"op": op, "ignored": true}


func _resolve_card_damage(value: int, target: String) -> Dictionary:
	if target == TARGET_SELF:
		# Self-inflicted damage goes through the same block-then-hp order as
		# incoming enemy damage — a stacked block should absorb a self-damage
		# card exactly like it absorbs an enemy hit. By design it is NOT
		# modified by vulnerable or strength (those only scale attacks).
		var block_absorbed: int = min(_player_block, value)
		_player_block -= block_absorbed
		var hp_lost: int = value - block_absorbed
		_player_hp = max(0, _player_hp - hp_lost)
		return {"op": OP_DAMAGE, "target": "self", "amount": value, "block_absorbed": block_absorbed, "hp_lost": hp_lost}

	# "enemy" and "all_enemies" are equivalent in Wave 2 (single enemy).
	var amount := value + _player_strength
	if _enemy_vulnerable_turns > 0:
		amount = int(floor(amount * VULNERABLE_MULTIPLIER))
	var block_absorbed: int = min(_enemy_block, amount)
	_enemy_block -= block_absorbed
	var hp_lost: int = amount - block_absorbed
	_enemy_hp = max(0, _enemy_hp - hp_lost)
	return {"op": OP_DAMAGE, "target": "enemy", "amount": amount, "block_absorbed": block_absorbed, "hp_lost": hp_lost}


func _apply_block(value: int, target: String) -> Dictionary:
	if target == TARGET_SELF:
		_player_block += value
		return {"op": OP_BLOCK, "target": "self", "amount": value}
	_enemy_block += value
	return {"op": OP_BLOCK, "target": "enemy", "amount": value}


func _apply_status(effect: Dictionary, target: String) -> Dictionary:
	var status_name := _resolve_status_name(effect)
	if not _is_known_status(status_name):
		return {"op": OP_APPLY_STATUS, "ignored": true, "reason": "unknown_status"}

	var value := int(effect.get("value", 0))
	if target == TARGET_SELF:
		if status_name == STATUS_STRENGTH:
			_player_strength += value
		else:
			_player_vulnerable_turns += value
	else:
		if status_name == STATUS_STRENGTH:
			_enemy_strength += value
		else:
			_enemy_vulnerable_turns += value
	return {"op": OP_APPLY_STATUS, "status": status_name, "target": target, "value": value}


# ---------------------------------------------------------------------------
# Internal: effect execution (enemy side)
#
# Only damage and san_damage are dispatched, per spec — other intent ops
# (e.g. deep_one's "block" step) are recognized-but-not-yet-supported and
# intentionally no-op rather than crash.
# ---------------------------------------------------------------------------

func _execute_enemy_intent(intent: Dictionary) -> Dictionary:
	var op := String(intent.get("op", ""))
	var value := int(intent.get("value", 0))

	match op:
		OP_DAMAGE:
			var amount := value + _enemy_strength
			if _player_vulnerable_turns > 0:
				amount = int(floor(amount * VULNERABLE_MULTIPLIER))
			var block_absorbed: int = min(_player_block, amount)
			_player_block -= block_absorbed
			var hp_lost: int = amount - block_absorbed
			_player_hp = max(0, _player_hp - hp_lost)
			return {"op": op, "amount": amount, "block_absorbed": block_absorbed, "hp_lost": hp_lost}
		OP_SAN_DAMAGE:
			var before := _player_san
			_player_san = max(0, _player_san - value)
			return {"op": op, "san_lost": before - _player_san}
		_:
			return {"op": op, "ignored": true}


## Enemy check is intentionally first: if both hp values reach 0 on the same
## resolution (e.g. a lethal counter-hit lands the instant enemy_hp drops to
## 0), the outcome is decided as the player's victory, not a defeat.
func _update_outcome() -> void:
	if _enemy_hp <= 0:
		_outcome = OUTCOME_VICTORY
	elif _player_hp <= 0:
		_outcome = OUTCOME_DEFEAT


func _start_player_turn() -> Dictionary:
	_player_block = 0
	if _player_vulnerable_turns > 0:
		_player_vulnerable_turns -= 1
	if _enemy_vulnerable_turns > 0:
		_enemy_vulnerable_turns -= 1
	_player_energy = PLAYER_MAX_ENERGY

	var to_draw: int = max(0, CARDS_PER_TURN - _hand.size())
	var drawn := _draw_cards(to_draw)

	# SAN rule 3: SAN==0 discards one random hand card at the start of turn.
	var madness_discard := ""
	if _player_san <= 0 and not _hand.is_empty():
		var idx: int = _rng.randi_range(0, _hand.size() - 1)
		madness_discard = _hand[idx]
		_hand.remove_at(idx)
		_discard.append(madness_discard)

	return {"drawn": drawn, "block_reset": true, "madness_discard": madness_discard}


# ---------------------------------------------------------------------------
# Internal: deck/discard/draw
# ---------------------------------------------------------------------------

func _draw_cards(n: int) -> int:
	var drawn := 0
	for i in range(n):
		if _deck.is_empty():
			if _discard.is_empty():
				break
			_deck = _discard.duplicate()
			_discard.clear()
			_shuffle(_deck)
		var id: String = _deck.pop_back()
		_hand.append(id)
		drawn += 1
	return drawn


func _shuffle(arr: Array[String]) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: String = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# ---------------------------------------------------------------------------
# Internal: status name resolution + whitelist (BattleState's own semantic
# validation — CardDB only validates schema shape, not status semantics).
# ---------------------------------------------------------------------------

func _resolve_status_name(effect: Dictionary) -> String:
	return String(effect.get("status", ""))


func _is_known_status(name: String) -> bool:
	return KNOWN_STATUSES.has(name)


func _scan_card_statuses(card: Dictionary, errors: Array[String]) -> void:
	for effect in (card.get("effects", []) as Array):
		if not (effect is Dictionary):
			continue
		if String(effect.get("op", "")) != OP_APPLY_STATUS:
			continue
		var status_name := _resolve_status_name(effect)
		if not _is_known_status(status_name):
			errors.append("card '%s': unknown status '%s' in apply_status effect" % [card.get("id", "?"), status_name])


func _scan_enemy_statuses(enemy: Dictionary, errors: Array[String]) -> void:
	for intent in (enemy.get("intent_pattern", []) as Array):
		if not (intent is Dictionary):
			errors.append("enemy '%s': intent_pattern entry is not a dictionary" % enemy.get("id", "?"))
			continue
		if String(intent.get("op", "")) != OP_APPLY_STATUS:
			continue
		var status_name := _resolve_status_name(intent)
		if not _is_known_status(status_name):
			errors.append("enemy '%s': unknown status '%s' in intent apply_status step" % [enemy.get("id", "?"), status_name])


# ---------------------------------------------------------------------------
# Internal: CardDB access
# ---------------------------------------------------------------------------

func _card_db() -> Node:
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null("CardDB")
	return null


func _get_card(id: String) -> Dictionary:
	var db := _card_db()
	if db == null:
		return {}
	return db.get_card(id)
