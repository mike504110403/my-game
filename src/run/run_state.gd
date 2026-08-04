extends RefCounted
class_name RunState
## RunState — persistent state across one linear 9-encounter run (Wave 3,
## see docs/adr/0005-linear-run-structure.md).
##
## Pure logic, no scene-tree dependency beyond reaching the CardDB autoload
## for card/enemy/relic data (same trust boundary as BattleState). All
## randomness (enemy picks, reward rolls, relic grants) goes through an
## externally injected RandomNumberGenerator, so a run is reproducible from
## a seed exactly like a single battle.
##
## RunState owns everything that must survive across battles — the
## evolving deck, held relics, current hp/san, encounter position —
## BattleState itself stays stateless per-battle and knows nothing about
## runs, relics, or rewards; it only ever sees the plain scalars/arrays
## RunState hands it through setup()'s config Dictionary.
##
## Public seam:
##   setup_run(rng) -> Array[String]       error list, empty == success
##   encounter_index() -> int              1-based, current/next encounter
##   total_encounters() -> int             9
##   current_enemy_id() -> String
##   is_boss_encounter() -> bool
##   begin_battle() -> BattleState         null on failure (see last_errors())
##   settle_battle(battle) -> Dictionary   {ok:false, reason} if battle isn't
##                                         decided yet; otherwise
##                                         {ok:true, rewards: Array[Dictionary], relic_granted: String}
##                                         (rewards/relic empty on defeat or
##                                         boss victory — see run_outcome())
##   choose_reward(index) -> Dictionary    {ok:true} / {ok:false, reason}
##   advance() -> void                     moves to the next encounter;
##                                         refuses (see last_errors()) if the
##                                         current battle hasn't been settled
##                                         or a reward choice is still pending
##   player_hp() / player_san() / deck_ids() / relics() / run_outcome()
##   last_errors() -> Array[String]        why the last begin_battle()/
##                                         advance() call refused
##
## Design note on the "no new autoload" constraint: change_scene_to_file()
## has no built-in way to carry a RefCounted's data into the next scene.
## `active` is a plain static class member (supported since Godot 4.2) —
## it survives scene changes exactly like a singleton would, without
## registering a new autoload in project.godot. main_menu.gd sets it once
## per run; battle.gd/reward/settlement scenes read it.

const BattleState := preload("res://src/battle/battle_state.gd")

const TOTAL_ENCOUNTERS := 9
const BOSS_ENCOUNTER_INDEX := 9
const BOSS_ENEMY_ID := "abyssal_high_priest"
const REWARD_SLOTS := 3
const RELIC_GRANT_ENCOUNTERS: Array[int] = [3, 6]

const RELIC_OP_MAX_HP := "max_hp"
const RELIC_OP_START_STRENGTH := "start_strength"
const RELIC_OP_SAN_AFTER_BATTLE := "san_after_battle"
const RELIC_OP_FIRST_TURN_ENERGY := "first_turn_energy"

const OUTCOME_ONGOING := "ongoing"
const OUTCOME_VICTORY := "victory"
const OUTCOME_DEFEAT := "defeat"

const CARD_TYPE_MADNESS := "madness"

static var active: RunState = null

var _rng: RandomNumberGenerator
var _deck: Array[String] = []
var _relics: Array[String] = []
var _hp := 0
var _san := 0
var _max_hp := 0
var _encounter_index := 1
var _current_enemy_id := ""
var _run_outcome := OUTCOME_ONGOING

var _awaiting_settle := false
var _awaiting_reward := false
var _pending_rewards: Array = []
var _pending_relic_granted := ""

## Re-entrancy guard for advance(): set true the moment advance() succeeds,
## cleared the moment begin_battle() is called for the next encounter. A
## second advance() call in between (e.g. a double-tapped "next encounter"
## button in reward.gd) is refused rather than silently skipping an
## encounter's enemy roll.
var _advanced_since_battle := false

var _last_errors: Array[String] = []


# ---------------------------------------------------------------------------
# Public seam
# ---------------------------------------------------------------------------

## Initializes a fresh run: full hp/san, a starting deck built from each
## card's starter_count (Wave 4a — see docs/adr and the cards.json data;
## the shipped data sums starter_count to exactly 10: strike x4, defend x4,
## heavy_blow x1, dodge x1), no relics, encounter 1. Returns an error list
## (empty == success); on any error, state is left untouched (caller should
## not proceed).
func setup_run(rng: RandomNumberGenerator) -> Array[String]:
	var errors: Array[String] = []
	if rng == null:
		errors.append("rng must not be null")
		_last_errors = errors
		return errors

	var db := _card_db()
	if db == null:
		errors.append("CardDB autoload not found")
		_last_errors = errors
		return errors

	# Wave 4a: the starting deck is no longer "one of every non-madness
	# card" — each card declares how many starter copies it contributes via
	# its optional starter_count field (default 0). Madness cards are still
	# never eligible, even if starter_count were mistakenly set on one.
	var deck_ids: Array[String] = []
	for card in db.all_cards():
		if String(card.get("type", "")) == CARD_TYPE_MADNESS:
			continue
		var starter_count: int = int(card.get("starter_count", 0))
		for i in range(starter_count):
			deck_ids.append(String(card.get("id", "")))
	if deck_ids.is_empty():
		errors.append("no starter cards configured (starter_count) to build the starting deck")
		_last_errors = errors
		return errors

	_rng = rng
	_deck = deck_ids
	_relics = []
	_max_hp = BattleState.PLAYER_MAX_HP
	_hp = _max_hp
	_san = BattleState.PLAYER_MAX_SAN
	_encounter_index = 1
	_run_outcome = OUTCOME_ONGOING
	_awaiting_settle = false
	_awaiting_reward = false
	_advanced_since_battle = false
	_pending_rewards = []
	_pending_relic_granted = ""
	_last_errors = []

	_current_enemy_id = _roll_enemy_id()
	return []


func encounter_index() -> int:
	return _encounter_index


func total_encounters() -> int:
	return TOTAL_ENCOUNTERS


func current_enemy_id() -> String:
	return _current_enemy_id


func is_boss_encounter() -> bool:
	return _encounter_index == BOSS_ENCOUNTER_INDEX


## Builds a BattleState for the current encounter, carrying hp/san/deck and
## relic effects across from the run. Returns null on failure — check
## last_errors() for why (either a state-machine violation, e.g. calling
## this again before settling the previous battle, or a BattleState.setup()
## error).
func begin_battle() -> BattleState:
	_last_errors = []
	if _run_outcome != OUTCOME_ONGOING:
		_last_errors.append("run already decided (%s)" % _run_outcome)
		return null
	if _awaiting_settle:
		_last_errors.append("previous battle has not been settled yet")
		return null
	if _awaiting_reward:
		_last_errors.append("a reward choice is still pending")
		return null

	var config := {
		"deck": _deck.duplicate(),
		"start_hp": _hp,
		"start_san": _san,
		"max_hp": _max_hp,
		"start_strength": _relic_bonus(RELIC_OP_START_STRENGTH),
		"first_turn_bonus_energy": _relic_bonus(RELIC_OP_FIRST_TURN_ENERGY),
	}

	var battle := BattleState.new()
	var errors: Array = battle.setup(_current_enemy_id, _rng, config)
	if not errors.is_empty():
		_last_errors = errors
		return null

	# Clear the advance guard only once a battle actually starts — a failed
	# begin_battle() must not re-arm advance() (that would reopen the
	# skipped-encounter hole the guard exists for).
	_advanced_since_battle = false
	_awaiting_settle = true
	return battle


## Writes the battle's ending hp/san back into the run, decides run_outcome,
## and on a non-boss victory rolls this encounter's 3 reward slots (SAN
## rule 2) plus a relic grant at encounters 3/6. battle must already be
## decided (outcome() != "ongoing"); calling this on an ongoing battle, or
## calling it twice without an intervening begin_battle(), is reported as
## {ok:false, reason:...} rather than crashing or silently no-op'ing.
## On success the returned "rewards" array is always an outer copy of
## RunState's own pending-reward state — a caller mutating it (e.g.
## reward.gd's UI list building) must never be able to shift which card
## choose_reward(index) resolves to.
func settle_battle(battle: BattleState) -> Dictionary:
	if battle == null or battle.outcome() == BattleState.OUTCOME_ONGOING:
		return {"ok": false, "reason": "battle_not_over"}
	if not _awaiting_settle:
		return {"ok": false, "reason": "no_battle_to_settle"}

	_hp = battle.player_hp()
	_san = battle.player_san()
	_awaiting_settle = false

	if battle.outcome() == BattleState.OUTCOME_DEFEAT:
		_run_outcome = OUTCOME_DEFEAT
		return {"ok": true, "rewards": [], "relic_granted": ""}

	# Victory from here on.
	var san_bonus := _relic_bonus(RELIC_OP_SAN_AFTER_BATTLE)
	if san_bonus > 0:
		_san = min(BattleState.PLAYER_MAX_SAN, _san + san_bonus)

	if is_boss_encounter():
		_run_outcome = OUTCOME_VICTORY
		return {"ok": true, "rewards": [], "relic_granted": ""}

	# Design decision (kept as-is, not a bug): _relic_bonus() above already
	# ran before _grant_random_relic() below appends this encounter's grant
	# to _relics, so censer_of_calm picked up at encounter 3/6 does NOT
	# apply its san_after_battle bonus to *this* victory — it takes effect
	# starting from the next one.
	var relic_granted := ""
	if RELIC_GRANT_ENCOUNTERS.has(_encounter_index):
		relic_granted = _grant_random_relic()

	var rewards := _roll_rewards()
	_pending_rewards = rewards
	_pending_relic_granted = relic_granted
	_awaiting_reward = true

	return {"ok": true, "rewards": rewards.duplicate(), "relic_granted": relic_granted}


## index in [0, REWARD_SLOTS) adds that reward's card to the deck; -1 skips
## without adding a card. Both clear the pending-reward state so advance()
## may proceed. Any other index, or calling this when no reward is pending,
## returns {ok:false, reason:...}.
func choose_reward(index: int) -> Dictionary:
	if not _awaiting_reward:
		return {"ok": false, "reason": "no_pending_reward"}

	if index == -1:
		_clear_pending_reward()
		return {"ok": true}

	if index < 0 or index >= _pending_rewards.size():
		return {"ok": false, "reason": "invalid_index"}

	var chosen: Dictionary = _pending_rewards[index]
	_deck.append(String(chosen.get("id", "")))
	_clear_pending_reward()
	return {"ok": true}


## Moves to the next encounter (rolling its enemy). Refuses — leaving
## encounter_index()/current_enemy_id() unchanged — if advance() was already
## called since the last begin_battle(), the encounter index is already at
## the boss encounter (there is no encounter past it), the run is already
## decided, the current battle hasn't been settled, or a reward choice is
## still pending; see last_errors() for which.
func advance() -> void:
	_last_errors = []
	if _advanced_since_battle:
		_last_errors.append("advance() already called since the last begin_battle()")
		return
	if _encounter_index >= TOTAL_ENCOUNTERS:
		_last_errors.append("cannot advance past the boss encounter (%d)" % TOTAL_ENCOUNTERS)
		return
	if _run_outcome != OUTCOME_ONGOING:
		_last_errors.append("run already decided (%s)" % _run_outcome)
		return
	if _awaiting_settle:
		_last_errors.append("cannot advance before settling the current battle")
		return
	if _awaiting_reward:
		_last_errors.append("cannot advance before choosing a reward")
		return

	_advanced_since_battle = true
	_encounter_index += 1
	_current_enemy_id = _roll_enemy_id()


func player_hp() -> int:
	return _hp


func player_san() -> int:
	return _san


func deck_ids() -> Array[String]:
	return _deck.duplicate()


func relics() -> Array[String]:
	return _relics.duplicate()


func run_outcome() -> String:
	return _run_outcome


func last_errors() -> Array[String]:
	return _last_errors.duplicate()


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _clear_pending_reward() -> void:
	_awaiting_reward = false
	_pending_rewards = []
	_pending_relic_granted = ""


func _roll_enemy_id() -> String:
	if _encounter_index == BOSS_ENCOUNTER_INDEX:
		return BOSS_ENEMY_ID

	var db := _card_db()
	if db == null:
		return ""
	var pool: Array = []
	for enemy in db.all_enemies():
		var id := String(enemy.get("id", ""))
		if id != BOSS_ENEMY_ID:
			pool.append(id)
	if pool.is_empty():
		return ""
	return String(pool[_rng.randi_range(0, pool.size() - 1)])


## Sums a relic effect op's value across all currently held relics. At most
## one of each of the 4 fixed relics can ever be held ("同顆不重複發"), so
## this is really a 0-or-the-single-value lookup, but summing needs no
## special-casing if that constraint ever loosens.
func _relic_bonus(op: String) -> int:
	var db := _card_db()
	if db == null:
		return 0
	var total := 0
	for relic_id in _relics:
		var relic: Dictionary = db.get_relic(relic_id)
		var effect: Dictionary = relic.get("effect", {})
		if String(effect.get("op", "")) == op:
			total += int(effect.get("value", 0))
	return total


## Picks a uniformly random not-yet-held relic, adds it to _relics, and
## applies its effect immediately if it's a one-time acquisition bonus
## (max_hp) rather than a recurring per-battle effect (the other three ops
## are applied every begin_battle()/settle_battle() via _relic_bonus()
## instead). Returns "" if every relic is already held or data is missing.
func _grant_random_relic() -> String:
	var db := _card_db()
	if db == null:
		return ""

	var candidates: Array = []
	for relic in db.all_relics():
		var id := String(relic.get("id", ""))
		if not _relics.has(id):
			candidates.append(id)
	if candidates.is_empty():
		return ""

	var granted := String(candidates[_rng.randi_range(0, candidates.size() - 1)])
	_relics.append(granted)

	var relic_data: Dictionary = db.get_relic(granted)
	var effect: Dictionary = relic_data.get("effect", {})
	if String(effect.get("op", "")) == RELIC_OP_MAX_HP:
		var bonus := int(effect.get("value", 0))
		_max_hp += bonus
		_hp += bonus

	return granted


## SAN rule 2: each of the 3 reward slots independently rolls the non-
## madness pool by default, switching to the madness pool with probability
## p = (PLAYER_MAX_SAN - san) / PLAYER_MAX_SAN * 0.5 — 0 at full SAN, 0.5 at
## SAN 0. Each card is deep-copied so two slots landing on the same id never
## share a Dictionary instance (callers may freely mutate a reward entry).
func _roll_rewards() -> Array:
	var db := _card_db()
	var rewards: Array = []
	if db == null:
		return rewards

	var non_madness: Array = []
	var madness: Array = []
	for card in db.all_cards():
		if String(card.get("type", "")) == CARD_TYPE_MADNESS:
			madness.append(card)
		else:
			non_madness.append(card)

	var p: float = float(BattleState.PLAYER_MAX_SAN - _san) / float(BattleState.PLAYER_MAX_SAN) * 0.5

	for i in range(REWARD_SLOTS):
		var pool: Array = non_madness
		if not madness.is_empty() and _rng.randf() < p:
			pool = madness
		if pool.is_empty():
			continue
		var card: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
		rewards.append(card.duplicate(true))

	return rewards


func _card_db() -> Node:
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null("CardDB")
	return null
