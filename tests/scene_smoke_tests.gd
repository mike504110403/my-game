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
## `.import` files for every PNG under assets/art/ must be checked into the
## repo: measured directly, ResourceLoader.exists()/load() on a PNG that has
## no matching `.import` sidecar returns false / fails to resolve under
## `--headless` (there is no display server to run the on-the-fly import
## Godot's editor does). The project's normal headless test run only works
## because those sidecars are already committed.
##
## _ready() timing (measured, not assumed): this file's `-s
## res://tests/run_tests.gd` entry point calls run()/_check() synchronously
## from SceneTree._initialize(), with no `await` anywhere in the call chain
## up to quit(). Godot defers a runtime-added node's _ready() propagation to
## the engine's first real idle-frame flush — which never happens before
## _initialize() returns and quit() fires. Confirmed by instrumenting
## battle.gd: without forcing it, EnemySprite.texture stayed null (and
## is_inside_tree()/is_visible_in_tree() stayed false) for the *entire* test
## run. _instantiate() below forces _ready() synchronously instead.
## Consequence: is_visible_in_tree() never becoming true also means a
## Container's own get_combined_minimum_size() (e.g. the top-level Layout
## VBoxContainer) can't be trusted here — it measures (0, 0) regardless of
## what's inside it, because Container._get_minimum_size() skips children
## it doesn't consider visible-in-tree. A leaf control's own
## get_combined_minimum_size() (e.g. the EnemySprite TextureRect itself)
## computes correctly regardless (verified: reflects the assigned texture's
## real pixel size, and reacts correctly to expand_mode), so the layout
## guards below check the specific art TextureRects directly rather than
## the parent Layout's aggregate.

const RunState := preload("res://src/run/run_state.gd")
const RewardScreen := preload("res://scenes/reward.gd")

## Project viewport (project.godot window/size/viewport_width|height). A
## TextureRect left at the default EXPAND_KEEP_SIZE reports its *texture's*
## pixel size as its own minimum size, so a 1024px card/enemy image inside a
## Container (VBoxContainer/HBoxContainer) inflates that container's
## combined minimum size past this and pushes sibling controls (hand
## buttons, reward buttons) off-screen. The layout-guard checks below assert
## on each art TextureRect's own combined_minimum_size directly (see the
## _ready()-timing note above for why the parent Layout's aggregate can't be
## used instead) — this still catches exactly the same class of bug, just
## measured one level down from where the brief originally worded it.
# Read from project settings so a future resolution change keeps the guard honest.
var VIEWPORT_SIZE := Vector2(
	ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
	ProjectSettings.get_setting("display/window/size/viewport_height", 720)
)


func run(check: Callable) -> void:
	_test_main_menu_smoke(check)
	_test_settlement_smoke(check)
	_test_battle_smoke(check)
	_test_reward_smoke(check)


func _root() -> Node:
	return Engine.get_main_loop().root


## Loads and instantiates a scene under the tree root. Forces _ready() to
## run synchronously via propagate_call() — see the _ready()-timing note at
## the top of this file for why the engine's own (deferred) propagation
## can't be relied on here. Returns null (after recording a failing check)
## if the scene fails to load.
func _instantiate(check: Callable, scene_path: String, label: String) -> Node:
	var packed: PackedScene = load(scene_path)
	check.call(packed != null, "%s: scene loads" % label)
	if packed == null:
		return null
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	check.call(is_instance_valid(instance), "%s: instantiate + _ready() completes without the instance being freed" % label)
	return instance


## free() (not queue_free()): forcing _ready() early in _instantiate() above
## doesn't stop the engine's *own* real _ready() propagation from still
## being pending — it's scheduled to fire once this SceneTree runs a genuine
## idle frame, which happens right after run_tests.gd's _initialize()
## returns (post quit()). Measured effect of using queue_free() here
## instead: that pending call fires anyway on the (by-then stale, still
## allocated) node, re-running a battle/reward scene's whole _ready() body a
## second time — e.g. calling RunState.begin_battle() again on an
## already-begun run, which push_errors. Freeing immediately means that
## pending call's target no longer exists by the time it would fire, so the
## engine skips it as a safe no-op instead of double-executing _ready().
func _free(instance: Node) -> void:
	if instance == null:
		return
	_root().remove_child(instance)
	instance.free()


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
	if instance != null:
		var enemy_sprite: TextureRect = instance.get_node("Layout/EnemyRow/EnemySprite")
		check.call(enemy_sprite.texture != null, "scene smoke: battle — EnemySprite texture loaded")
		check.call(enemy_sprite.visible, "scene smoke: battle — EnemySprite visible")

		var min_size: Vector2 = enemy_sprite.get_combined_minimum_size()
		check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y,
			"scene smoke: battle — layout guard: EnemySprite combined_minimum_size %s fits viewport %s" % [min_size, VIEWPORT_SIZE])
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
	if instance != null:
		var reward_container: HBoxContainer = instance.get_node("Layout/RewardContainer")
		for box in reward_container.get_children():
			var art: TextureRect = box.get_child(0)
			check.call(art.texture != null, "scene smoke: reward — card art texture loaded (%s)" % box.name)
			check.call(art.visible, "scene smoke: reward — card art visible (%s)" % box.name)

			var min_size: Vector2 = art.get_combined_minimum_size()
			check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y,
				"scene smoke: reward — layout guard: card art combined_minimum_size %s fits viewport %s (%s)" % [min_size, VIEWPORT_SIZE, box.name])
	_free(instance)

	RewardScreen.pending_rewards = []
	RunState.active = null
