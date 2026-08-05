extends SceneTree
## tools/capture/capture_screens.gd — one-off Steam-screenshot capture
## (Wave 5a ship-prep, brief spec 5). Not part of the automated test suite:
## it needs a real (non-headless) rendering context to produce actual
## pixels, so it is never invoked from tests/run_tests.gd.
##
## Run windowed at 1920x1080:
##
##   godot --path . --windowed --resolution 1920x1080 \
##       -s res://tools/capture/capture_screens.gd
##
## Instantiates each target scene directly at the SceneTree root, with a
## fixed RNG seed (777) so the captured hand/enemy/rewards are reproducible
## across reruns. Underscore-prefixed members on scene scripts (e.g.
## battle.gd's _battle, _on_card_pressed) are GDScript convention-only, not
## enforced privacy, so this script pokes them directly to reach specific
## mid-battle states (block applied, enemy intent visible) without
## simulating real mouse input.
##
## Saves 5 PNGs under docs/steam/screenshots/, no UI debug overlays (none
## are enabled anywhere in this project). Prints "CAPTURE DONE" and exits 0
## on full success; any missing precondition (e.g. no block-card in the
## seeded starting hand) is reported via CAPTURE WARNING/FAILED but does
## not abort the remaining captures — partial output is still useful.
##
## Two timing traps this file works around (both measured, not assumed —
## an earlier version of this script hit both and silently produced
## corrupted screenshots):
##
## 1. Never force _ready() (e.g. via propagate_call): unlike
##    tests/scene_smoke_tests.gd's headless one-shot entry point (which
##    never runs a real idle frame, so it must force _ready() synchronously
##    — see that file's own comment), this script genuinely awaits
##    process_frame to let the renderer draw. That means the engine's own
##    deferred _ready() propagation *does* fire on its own here. Forcing it
##    AND letting the natural one fire double-invokes _ready() — for
##    battle.gd specifically, a second RunState.begin_battle() call on an
##    already-begun battle fails ("previous battle has not been settled
##    yet"), which silently swaps the intended battle screenshot for the
##    generic "setup failed" screen. Fix: add_child() then await exactly
##    one process_frame, and nothing else, for the natural _ready() to run
##    exactly once.
##
## 2. Never `preload()` a scene script (main_menu.gd/battle.gd/reward.gd/
##    settlement.gd) at this file's top level. reward.gd's _ready()
##    references the CardDB autoload as a bare global identifier; that
##    identifier only resolves once the engine's own autoload bootstrap has
##    run, which happens before _initialize() is called but NOT before
##    this file's own top-level preload()s are resolved (same quirk
##    tests/run_tests.gd's header comment documents for autoload globals
##    generally). A top-level `preload("res://scenes/reward.gd")` here
##    compiled it too early and left it permanently broken for the rest of
##    the process, producing a blank reward screenshot. Fix: `load()` it
##    lazily at runtime instead (from _initialize(), which runs after the
##    engine's autoload bootstrap) — the same lazy-load pattern
##    tests/scene_smoke_tests.gd already uses successfully for this exact
##    scene.

const RunState := preload("res://src/run/run_state.gd")
const BattleState := preload("res://src/battle/battle_state.gd")

const OUT_DIR := "res://docs/steam/screenshots/"
const SEED := 777

## Idle frames to let between adding a scene to the tree and grabbing the
## viewport texture — empirically enough for backgrounds/art textures
## (loaded synchronously via load(), not threaded) to actually appear in
## the rendered frame on this machine.
const SETTLE_FRAMES := 15

var _card_db
var _reward_screen_script
var _ok := true


func _initialize() -> void:
	_card_db = root.get_node_or_null("CardDB")
	if _card_db == null:
		print("CAPTURE FAILED: CardDB autoload not found")
		quit(1)
		return

	# Lazy load, not a top-level preload — see trap #2 above.
	_reward_screen_script = load("res://scenes/reward.gd")

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	_run_capture()


func _run_capture() -> void:
	await _capture_main_menu()
	await _capture_battle_before_play()
	await _capture_battle_block_intent()
	await _capture_reward()
	await _capture_settlement_victory()

	print("CAPTURE DONE" if _ok else "CAPTURE FINISHED WITH WARNINGS")
	quit(0 if _ok else 1)


func _settle() -> void:
	for i in range(SETTLE_FRAMES):
		await process_frame


func _save(file_name: String) -> void:
	var img := root.get_texture().get_image()
	var path := OUT_DIR + file_name
	var err := img.save_png(path)
	if err != OK:
		print("CAPTURE FAILED to save %s: error %d" % [file_name, err])
		_ok = false
	else:
		print("CAPTURE saved %s (%dx%d)" % [file_name, img.get_width(), img.get_height()])


## Adds the instance to the tree and waits exactly one idle frame for the
## engine's own (deferred) _ready() propagation to fire — see trap #1 in
## this file's header comment for why this must NEVER also force _ready()
## synchronously (e.g. via propagate_call) the way the headless
## tests/scene_smoke_tests.gd entry point does.
func _instantiate(scene_path: String) -> Node:
	var packed: PackedScene = load(scene_path)
	var instance := packed.instantiate()
	root.add_child(instance)
	await process_frame
	return instance


func _free(instance: Node) -> void:
	root.remove_child(instance)
	instance.free()


func _new_run() -> RunState:
	var run := RunState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var errors := run.setup_run(rng)
	if not errors.is_empty():
		print("CAPTURE FAILED: setup_run() errors %s" % str(errors))
		_ok = false
	return run


func _capture_main_menu() -> void:
	RunState.active = null
	var instance := await _instantiate("res://scenes/main_menu.tscn")
	await _settle()
	_save("01_main_menu.png")
	_free(instance)


func _capture_battle_before_play() -> void:
	RunState.active = _new_run()
	var instance := await _instantiate("res://scenes/battle.tscn")
	await _settle()
	_save("02_battle_before_play.png")
	_free(instance)
	RunState.active = null


## Plays the first block-op card in the seeded starting hand so BlockLabel
## (player) and IntentLabel (enemy) are both populated in the same frame —
## the enemy's intent is already rolled at turn start, so no end_turn() is
## needed to see it, just a played block card to give the player > 0 block.
func _capture_battle_block_intent() -> void:
	RunState.active = _new_run()
	var instance := await _instantiate("res://scenes/battle.tscn")

	var hand: Array = instance._battle.hand()
	var block_index := -1
	for i in range(hand.size()):
		var effects: Array = hand[i].get("effects", [])
		for effect in effects:
			if String(effect.get("op", "")) == BattleState.OP_BLOCK:
				block_index = i
				break
		if block_index != -1:
			break

	if block_index != -1:
		instance._on_card_pressed(block_index)
	else:
		print("CAPTURE WARNING: no block-op card in seed %d's starting hand — screenshot will show intent only, no block" % SEED)
		_ok = false

	await _settle()
	_save("03_battle_block_intent.png")
	_free(instance)
	RunState.active = null


func _capture_reward() -> void:
	RunState.active = _new_run()
	_reward_screen_script.pending_rewards = [
		_card_db.get_card("strike"),
		_card_db.get_card("defend"),
		_card_db.get_card("heavy_blow"),
	]
	_reward_screen_script.pending_relic_granted = ""

	var instance := await _instantiate("res://scenes/reward.tscn")
	await _settle()
	_save("04_reward_choice.png")
	_free(instance)

	_reward_screen_script.pending_rewards = []
	RunState.active = null


## Forces run_outcome() to "victory" directly (RunState's own state-machine
## normally only reaches this via settle_battle() after a boss kill) — the
## screenshot only needs the resulting settlement-screen text/state, not a
## full played-out run.
func _capture_settlement_victory() -> void:
	var run := _new_run()
	run._run_outcome = RunState.OUTCOME_VICTORY
	RunState.active = run

	var instance := await _instantiate("res://scenes/settlement.tscn")
	await _settle()
	_save("05_settlement_victory.png")
	_free(instance)
	RunState.active = null
