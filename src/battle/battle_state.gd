extends RefCounted
class_name BattleState
## BattleState — headless battle loop logic (Wave 2 + Wave 3 config).
##
## Pure logic, no scene-tree dependency beyond reaching the CardDB autoload
## for card/enemy data. All randomness (shuffling, SAN-rule-3 discard) goes
## through an externally injected RandomNumberGenerator so battles are
## reproducible from a seed — no bare randi()/randf() anywhere in this file.
##
## Public seam (what tests and scenes/battle.gd depend on):
##   setup(enemy_id, rng, config={}) -> Array[String]  error list, empty == success
##   play_card(hand_index) -> Dictionary     {ok:false, reason} on illegal input
##   end_turn() -> Dictionary                enemy action + new-turn summary
##   hand() / energy() / player_hp() / player_max_hp() / player_san()
##   player_block() / enemy_hp() / enemy_intent() / deck_count()
##   discard_count() / outcome()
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
## execution time. Enemy intent steps have no "target" field at all
## (per schema) — apply_status and block intent steps always act on the
## enemy itself; this is implemented by routing them through the same
## _apply_status()/_apply_block() helpers with target hardcoded to
## TARGET_ENEMY rather than a second copy of the logic.
##
## Design note on setup()'s config: every key is optional and defaults to
## Wave 2 behavior (full-health fresh player, all-non-madness starting
## deck, no first-turn energy bonus). This lets RunState carry hp/san/deck/
## relic effects across battles without BattleState knowing anything about
## runs, relics, or rewards — it only ever sees plain scalars/arrays.
## An unknown config key is a signal that the caller (RunState, or a test)
## disagrees with BattleState about the contract, so it is reported in the
## error list like any other malformed input rather than silently ignored.

const PLAYER_MAX_HP := 70
const PLAYER_MAX_SAN := 50
const PLAYER_MAX_ENERGY := 3
const CARDS_PER_TURN := 5

const TARGET_SELF := "self"
const TARGET_ENEMY := "enemy"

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

const CARD_TYPE_MADNESS := "madness"

## Vulnerable damage multiplier, floored to the nearest integer. Not
## specified further by the brief; fixed here as a single documented
## definition rather than left ambiguous per call site.
const VULNERABLE_MULTIPLIER := 1.5

const OUTCOME_ONGOING := "ongoing"
const OUTCOME_VICTORY := "victory"
const OUTCOME_DEFEAT := "defeat"

## setup()'s config Dictionary keys. Anything else present is an error.
const CONFIG_DECK := "deck"
const CONFIG_START_HP := "start_hp"
const CONFIG_START_SAN := "start_san"
const CONFIG_START_STRENGTH := "start_strength"
const CONFIG_MAX_HP := "max_hp"
const CONFIG_FIRST_TURN_BONUS_ENERGY := "first_turn_bonus_energy"
const ALLOWED_CONFIG_KEYS: Array[String] = [
	CONFIG_DECK,
	CONFIG_START_HP,
	CONFIG_START_SAN,
	CONFIG_START_STRENGTH,
	CONFIG_MAX_HP,
	CONFIG_FIRST_TURN_BONUS_ENERGY,
]


## A combatant's mutable combat stats. Player and enemy each own one
## instance; only fields that both sides actually have live here (san and
## energy are player-only concepts and stay as separate BattleState fields).
class Combatant:
	var hp: int = 0
	var max_hp: int = 0
	var block: int = 0
	var strength: int = 0
	var vulnerable_turns: int = 0


var _player: Combatant
var _player_san := PLAYER_MAX_SAN
var _player_energy := PLAYER_MAX_ENERGY

var _enemy: Combatant
var _enemy_id := ""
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
##
## config (all keys optional, default = Wave 2 behavior):
##   deck: Array[String]              this battle's deck; default = all
##                                     non-madness cards, one copy each.
##   start_hp: int                    default = max_hp (full health)
##   start_san: int                   default = PLAYER_MAX_SAN
##   start_strength: int              default = 0
##   max_hp: int                      default = PLAYER_MAX_HP
##   first_turn_bonus_energy: int     default = 0, applies to turn 1 only
## Any key outside this set is reported as a setup error.
func setup(enemy_id: String, rng: RandomNumberGenerator, config: Dictionary = {}) -> Array[String]:
	var errors: Array[String] = []
	if rng == null:
		errors.append("rng must not be null")
		return errors

	for key in config.keys():
		if not ALLOWED_CONFIG_KEYS.has(String(key)):
			errors.append("setup() config: unknown key '%s'" % str(key))

	_validate_config_values(config, errors)

	var db := _card_db()
	if db == null:
		errors.append("CardDB autoload not found")
		return errors

	var enemy: Dictionary = db.get_enemy(enemy_id)
	if enemy.is_empty():
		errors.append("unknown enemy_id '%s'" % enemy_id)
		return errors

	var default_deck_ids: Array[String] = []
	for card in db.all_cards():
		# Scan ALL cards (madness included) — madness cards stay out of the
		# default starting deck but can still enter play later (SAN rule 2,
		# reward pool), so their statuses must pass the whitelist too.
		_scan_card_statuses(card, errors)
		if String(card.get("type", "")) == CARD_TYPE_MADNESS:
			continue
		default_deck_ids.append(String(card.get("id", "")))

	_scan_enemy_statuses(enemy, errors)

	if not errors.is_empty():
		return errors

	_rng = rng

	var max_hp: int = int(config.get(CONFIG_MAX_HP, PLAYER_MAX_HP))
	_player = Combatant.new()
	_player.max_hp = max_hp
	_player.hp = int(config.get(CONFIG_START_HP, max_hp))
	_player.block = 0
	_player.strength = int(config.get(CONFIG_START_STRENGTH, 0))
	_player.vulnerable_turns = 0

	_player_san = int(config.get(CONFIG_START_SAN, PLAYER_MAX_SAN))

	# _validate_config_values() already rejected a present-but-invalid
	# 'deck' (non-Array or empty), so reaching here means it's either
	# absent (use the default deck) or a valid non-empty Array.
	var deck_ids: Array[String] = default_deck_ids
	if config.has(CONFIG_DECK):
		deck_ids = []
		for id in (config.get(CONFIG_DECK) as Array):
			deck_ids.append(String(id))

	_enemy_id = enemy_id
	_enemy = Combatant.new()
	_enemy.max_hp = int(enemy.get("max_hp", 0))
	_enemy.hp = _enemy.max_hp
	_enemy.block = 0
	_enemy.strength = 0
	_enemy.vulnerable_turns = 0
	_enemy_pattern = enemy.get("intent_pattern", []) as Array
	_enemy_pattern_index = 0

	_deck = deck_ids
	_shuffle(_deck)
	_hand.clear()
	_discard.clear()

	_outcome = OUTCOME_ONGOING
	_player_energy = PLAYER_MAX_ENERGY + int(config.get(CONFIG_FIRST_TURN_BONUS_ENERGY, 0))
	_draw_cards(CARDS_PER_TURN)

	return errors


## Value-level validation for setup()'s config, the same trust-boundary
## treatment as the unknown-key scan above: a malformed value from the
## caller (RunState, or a test) is a reported setup error, never silently
## coerced or defaulted away. In particular an empty/non-Array 'deck' must
## never silently fall back to the default starting deck — that would leave
## RunState's caller thinking its deck configuration took effect when it
## didn't.
func _validate_config_values(config: Dictionary, errors: Array[String]) -> void:
	if config.has(CONFIG_DECK):
		var deck_config: Variant = config.get(CONFIG_DECK)
		if not (deck_config is Array) or (deck_config as Array).is_empty():
			errors.append("setup() config: '%s' must be a non-empty Array" % CONFIG_DECK)

	var max_hp: int = int(config.get(CONFIG_MAX_HP, PLAYER_MAX_HP))
	if max_hp <= 0:
		errors.append("setup() config: '%s' must be > 0 (got %d)" % [CONFIG_MAX_HP, max_hp])

	var start_hp: int = int(config.get(CONFIG_START_HP, max_hp))
	if start_hp <= 0:
		errors.append("setup() config: '%s' must be > 0 (got %d)" % [CONFIG_START_HP, start_hp])
	elif start_hp > max_hp:
		errors.append("setup() config: '%s' (%d) must not exceed '%s' (%d)" % [CONFIG_START_HP, start_hp, CONFIG_MAX_HP, max_hp])

	var start_san: int = int(config.get(CONFIG_START_SAN, PLAYER_MAX_SAN))
	if start_san < 0:
		errors.append("setup() config: '%s' must be >= 0 (got %d)" % [CONFIG_START_SAN, start_san])

	var start_strength: int = int(config.get(CONFIG_START_STRENGTH, 0))
	if start_strength < 0:
		errors.append("setup() config: '%s' must be >= 0 (got %d)" % [CONFIG_START_STRENGTH, start_strength])

	var first_turn_bonus_energy: int = int(config.get(CONFIG_FIRST_TURN_BONUS_ENERGY, 0))
	if first_turn_bonus_energy < 0:
		errors.append("setup() config: '%s' must be >= 0 (got %d)" % [CONFIG_FIRST_TURN_BONUS_ENERGY, first_turn_bonus_energy])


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
		_apply_san_damage(san_cost)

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
		# Enemy block resets at the start of each enemy action, symmetric
		# with player block resetting at the start of each player turn —
		# a block intent step's protection is meant to last exactly until
		# the enemy's next action, not accumulate forever.
		_enemy.block = 0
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
	return _player.hp


func player_max_hp() -> int:
	return _player.max_hp


func player_san() -> int:
	return _player_san


func player_block() -> int:
	return _player.block


func enemy_hp() -> int:
	return _enemy.hp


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
			return {"op": op, "san_lost": _apply_san_damage(value)}
		OP_HEAL:
			var before_hp := _player.hp
			_player.hp = min(_player.max_hp, _player.hp + value)
			return {"op": op, "healed": _player.hp - before_hp}
		OP_APPLY_STATUS:
			return _apply_status(effect, target)
		_:
			return {"op": op, "ignored": true}


func _resolve_card_damage(value: int, target: String) -> Dictionary:
	if target == TARGET_SELF:
		# Self-inflicted damage goes through the same block-then-hp order as
		# incoming enemy damage — a stacked block should absorb a self-damage
		# card exactly like it absorbs an enemy hit. By design it is NOT
		# modified by vulnerable or strength (those only scale attacks), so
		# it does not go through _resolve_damage()'s source/target math —
		# only the shared block-then-hp absorption step.
		var result := _absorb_incoming_damage(_player, value)
		result["op"] = OP_DAMAGE
		result["target"] = "self"
		return result

	# "enemy" and "all_enemies" are equivalent in Wave 2 (single enemy).
	var result := _resolve_damage(_player, _enemy, value)
	result["op"] = OP_DAMAGE
	result["target"] = "enemy"
	return result


## Full attack resolution: source's strength adds to the base value, then
## target's vulnerable status multiplies it, then it lands via the shared
## block-then-hp absorption. Used for both player-attacks-enemy and
## enemy-attacks-player — the two are identical except which Combatant is
## source and which is target.
func _resolve_damage(source: Combatant, target: Combatant, base_value: int) -> Dictionary:
	var amount := base_value + source.strength
	if target.vulnerable_turns > 0:
		amount = int(floor(amount * VULNERABLE_MULTIPLIER))
	return _absorb_incoming_damage(target, amount)


## Shared "block absorbs first, remainder hits hp" math — the one piece of
## logic every damage path (self-damage, player attack, enemy attack) has
## in common.
func _absorb_incoming_damage(target: Combatant, amount: int) -> Dictionary:
	var block_absorbed: int = min(target.block, amount)
	target.block -= block_absorbed
	var hp_lost: int = amount - block_absorbed
	target.hp = max(0, target.hp - hp_lost)
	return {"amount": amount, "block_absorbed": block_absorbed, "hp_lost": hp_lost}


func _apply_block(value: int, target: String) -> Dictionary:
	if target == TARGET_SELF:
		_player.block += value
		return {"op": OP_BLOCK, "target": "self", "amount": value}
	_enemy.block += value
	return {"op": OP_BLOCK, "target": "enemy", "amount": value}


func _apply_status(effect: Dictionary, target: String) -> Dictionary:
	var status_name := _resolve_status_name(effect)
	if not _is_known_status(status_name):
		return {"op": OP_APPLY_STATUS, "ignored": true, "reason": "unknown_status"}

	var value := int(effect.get("value", 0))
	var who: Combatant = _player if target == TARGET_SELF else _enemy
	if status_name == STATUS_STRENGTH:
		who.strength += value
	else:
		who.vulnerable_turns += value
	return {"op": OP_APPLY_STATUS, "status": status_name, "target": target, "value": value}


## Shared SAN-loss math (SAN only ever belongs to the player — enemies have
## no SAN). Used by both SAN rule 1 (san_cost on played cards) and enemy
## intent's san_damage op; returns how much SAN was actually lost (clamped
## at 0), matching what both call sites need to report.
func _apply_san_damage(value: int) -> int:
	var before := _player_san
	_player_san = max(0, _player_san - value)
	return before - _player_san


# ---------------------------------------------------------------------------
# Internal: effect execution (enemy side)
#
# Enemy intent steps have no "target" field (per schema) — apply_status and
# block always act on the enemy itself, so they route through the same
# helpers as the player side with target hardcoded to TARGET_ENEMY.
# ---------------------------------------------------------------------------

func _execute_enemy_intent(intent: Dictionary) -> Dictionary:
	var op := String(intent.get("op", ""))
	var value := int(intent.get("value", 0))

	match op:
		OP_DAMAGE:
			var result := _resolve_damage(_enemy, _player, value)
			result["op"] = op
			return result
		OP_SAN_DAMAGE:
			return {"op": op, "san_lost": _apply_san_damage(value)}
		OP_BLOCK:
			return _apply_block(value, TARGET_ENEMY)
		OP_APPLY_STATUS:
			return _apply_status(intent, TARGET_ENEMY)
		_:
			return {"op": op, "ignored": true}


## Enemy check is intentionally first: if both hp values reach 0 on the same
## resolution (e.g. a lethal counter-hit lands the instant enemy_hp drops to
## 0), the outcome is decided as the player's victory, not a defeat.
func _update_outcome() -> void:
	if _enemy.hp <= 0:
		_outcome = OUTCOME_VICTORY
	elif _player.hp <= 0:
		_outcome = OUTCOME_DEFEAT


func _start_player_turn() -> Dictionary:
	_player.block = 0
	if _player.vulnerable_turns > 0:
		_player.vulnerable_turns -= 1
	if _enemy.vulnerable_turns > 0:
		_enemy.vulnerable_turns -= 1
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
			errors.append("card '%s': effects entry is not a dictionary" % card.get("id", "?"))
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
