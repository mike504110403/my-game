extends RefCounted
## Wave 4b scene smoke tests, run from tests/run_tests.gd (same style as
## content_fill_tests.gd: each test calls the shared `check` Callable).
##
## Instantiates each of the 4 art-wired scenes (main_menu/battle/reward/
## settlement) directly under the running SceneTree's root and confirms
## _ready() completes without the instance being freed/invalidated —
## exercising every new art-loading code path (background TextureRects,
## battle's enemy sprite, reward's card art) against real CardDB/asset data,
## the same way `godot --headless --path . --quit-after 2` would if it ran
## through every scene instead of just the main one.
##
## No `--import` step is required: load()/ResourceLoader.exists() on a PNG
## that hasn't been imported yet still resolves (Godot generates a default
## import on first load), same as the project's normal headless test run.

const RunState := preload("res://src/run/run_state.gd")
const RewardScreen := preload("res://scenes/reward.gd")


func run(check: Callable) -> void:
	_test_main_menu_smoke(check)
	_test_settlement_smoke(check)
	_test_battle_smoke(check)
	_test_reward_smoke(check)


func _root() -> Node:
	return Engine.get_main_loop().root


## Loads and instantiates a scene under the tree root, which is enough to
## trigger _ready() synchronously (root is already inside the tree). Returns
## null (after recording a failing check) if the scene fails to load.
func _instantiate(check: Callable, scene_path: String, label: String) -> Node:
	var packed: PackedScene = load(scene_path)
	check.call(packed != null, "%s: scene loads" % label)
	if packed == null:
		return null
	var instance := packed.instantiate()
	_root().add_child(instance)
	check.call(is_instance_valid(instance), "%s: instantiate + _ready() completes without the instance being freed" % label)
	return instance


func _free(instance: Node) -> void:
	if instance == null:
		return
	_root().remove_child(instance)
	instance.queue_free()


func _test_main_menu_smoke(check: Callable) -> void:
	var instance := _instantiate(check, "res://scenes/main_menu.tscn", "scene smoke: main_menu")
	_free(instance)


func _test_settlement_smoke(check: Callable) -> void:
	RunState.active = null
	var instance := _instantiate(check, "res://scenes/settlement.tscn", "scene smoke: settlement")
	_free(instance)


func _test_battle_smoke(check: Callable) -> void:
	var run := RunState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var errors: Array = run.setup_run(rng)
	check.call(errors.is_empty(), "scene smoke: battle — RunState.setup_run() succeeds (errors: %s)" % str(errors))
	RunState.active = run

	var instance := _instantiate(check, "res://scenes/battle.tscn", "scene smoke: battle")
	_free(instance)
	RunState.active = null


func _test_reward_smoke(check: Callable) -> void:
	var db = Engine.get_main_loop().root.get_node("CardDB")
	var run := RunState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 888
	var errors: Array = run.setup_run(rng)
	check.call(errors.is_empty(), "scene smoke: reward — RunState.setup_run() succeeds (errors: %s)" % str(errors))
	RunState.active = run

	RewardScreen.pending_rewards = [db.get_card("strike"), db.get_card("defend")]
	RewardScreen.pending_relic_granted = ""

	var instance := _instantiate(check, "res://scenes/reward.tscn", "scene smoke: reward")
	_free(instance)

	RewardScreen.pending_rewards = []
	RunState.active = null
