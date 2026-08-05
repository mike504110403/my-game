extends RefCounted
## Scene-level tests for scenes/meta.gd (the "輪迴" screen), run from
## tests/run_tests.gd. All SaveStore access goes through meta.gd's
## `_test_save_path` injection seam (never the real user:// save file) —
## same discipline as the other P2b scene test files.
##
## Layout guard note (lesson already nailed down in this repo, see
## .claude/wip.md's 流程備忘): asserted on a leaf node (_back_button), not a
## top-level Container, which measures (0, 0) under this bare -s harness
## regardless of its children.

const SaveStore := preload("res://src/meta/save_store.gd")
const Meta := preload("res://scenes/meta.gd")

var VIEWPORT_SIZE := Vector2(
	ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
	ProjectSettings.get_setting("display/window/size/viewport_height", 720)
)

var _path_counter := 0


func run(check: Callable) -> void:
	_test_smoke_fresh_save(check)
	_test_tree_row_statuses(check)
	_test_buy_persists_and_refreshes_row(check)
	_test_buy_twice_in_a_row_does_not_double_charge(check)
	_test_vault_unowned_shows_silhouette_no_action(check)
	_test_vault_owned_unequipped_shows_equip_button(check)
	_test_equip_persists_and_shows_unequip(check)
	_test_unequip_persists_and_shows_equip_again(check)
	_test_equip_denied_when_slots_full(check)


func _make_path() -> String:
	_path_counter += 1
	return "user://test_meta_screen_%d_%d.json" % [Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _write_save(path: String, overrides: Dictionary) -> void:
	var store := SaveStore.new(path)
	var data := store.default_data()
	for key in overrides.keys():
		data[key] = overrides[key]
	store.save(data)


func _root() -> Node:
	return Engine.get_main_loop().root


func _instantiate_meta(path: String) -> Node:
	Meta._test_save_path = path
	var packed: PackedScene = load("res://scenes/meta.tscn")
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	return instance


func _free(instance: Node) -> void:
	_root().remove_child(instance)
	instance.free()
	Meta._test_save_path = ""


func _find_tree_row(instance: Node, node_id_index: int) -> HBoxContainer:
	var tree_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/TreeList")
	return tree_list.get_child(node_id_index) as HBoxContainer


func _find_vault_row(instance: Node, item_index: int) -> HBoxContainer:
	var vault_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/VaultList")
	return vault_list.get_child(item_index) as HBoxContainer


func _test_smoke_fresh_save(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)

	var instance := _instantiate_meta(path)
	check.call(is_instance_valid(instance), "meta.tscn: instantiate + _ready() completes without the instance being freed")

	var back_button: Button = instance.get_node("Layout/BackButton")
	var min_size: Vector2 = back_button.get_combined_minimum_size()
	check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y, "meta.tscn layout guard (leaf node): BackButton combined_minimum_size %s fits viewport %s" % [min_size, VIEWPORT_SIZE])

	var tree_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/TreeList")
	check.call(tree_list.get_child_count() == 12, "meta.tscn: tree list shows all 12 skill-tree nodes (got %d)" % tree_list.get_child_count())

	var vault_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/VaultList")
	check.call(vault_list.get_child_count() == 3, "meta.tscn: vault list shows all 3 heirlooms (got %d)" % vault_list.get_child_count())

	_free(instance)
	_cleanup(path)


## body_1 (cost 8, no requires) vs. body_2 (cost 12, requires body_1) vs. a
## purchased node, exercised against a save with 8 points and body_1 already
## bought: body_1 -> purchased/disabled, body_2 -> locked/disabled
## (requires_not_met even though cost alone would be affordable at 8 pts...
## actually insufficient anyway at 0 remaining pts, but requires_not_met
## fires first), mind_1 (cost 8, no requires) -> buyable/enabled since 0
## points remain after body_1 — use a save with enough points for a clean
## three-way split instead.
func _test_tree_row_statuses(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"memory_points": 8, "purchased": {"body_1": true}})

	var instance := _instantiate_meta(path)
	var nodes_order := ["body_1", "body_2", "body_3", "body_4", "mind_1", "mind_2", "mind_3", "mind_4", "reinc_1", "reinc_2", "reinc_3", "reinc_4"]

	var body_1_row := _find_tree_row(instance, nodes_order.find("body_1"))
	var body_1_button: Button = body_1_row.get_child(1)
	check.call(body_1_button.disabled, "purchased node (body_1) shows a disabled status button")

	var body_2_row := _find_tree_row(instance, nodes_order.find("body_2"))
	var body_2_button: Button = body_2_row.get_child(1)
	check.call(body_2_button.disabled, "body_2 (requires body_1, but 0 points remain after affording it) shows a disabled/locked button")

	var mind_1_row := _find_tree_row(instance, nodes_order.find("mind_1"))
	var mind_1_button: Button = mind_1_row.get_child(1)
	check.call(not mind_1_button.disabled, "mind_1 (no requires, cost 8, exactly affordable) shows an enabled buy button")
	check.call(mind_1_button.text.find("8") != -1, "mind_1's buy button label shows its cost (8)")

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: removing meta.gd's SaveStore.save() call after
## buy() would turn this red — reloading the save would show no purchase.
func _test_buy_persists_and_refreshes_row(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"memory_points": 8})

	var instance := _instantiate_meta(path)
	var nodes_order := ["body_1", "body_2", "body_3", "body_4", "mind_1", "mind_2", "mind_3", "mind_4", "reinc_1", "reinc_2", "reinc_3", "reinc_4"]
	var body_1_row := _find_tree_row(instance, nodes_order.find("body_1"))
	var body_1_button: Button = body_1_row.get_child(1)

	instance.call("_on_buy_pressed", "body_1", body_1_button)

	var reloaded := SaveStore.new(path).load()
	check.call(int(reloaded.get("memory_points", -1)) == 0, "buying body_1 (cost 8) deducts memory_points to 0 and persists it")
	check.call(bool((reloaded.get("purchased", {}) as Dictionary).get("body_1", false)), "buying body_1 persists purchased['body_1'] = true")

	var refreshed_row := _find_tree_row(instance, nodes_order.find("body_1"))
	var refreshed_button: Button = refreshed_row.get_child(1)
	check.call(refreshed_button.disabled, "after buying, the (rebuilt) body_1 row shows a disabled purchased button")

	_free(instance)
	_cleanup(path)


## Anti-reentrancy: MemoryTree.buy() itself rejects a second call
## (already_purchased) — calling the same handler/button reference twice in
## a row (simulating a double-dispatch that beat the rebuild) must not
## double-deduct.
func _test_buy_twice_in_a_row_does_not_double_charge(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"memory_points": 8})

	var instance := _instantiate_meta(path)
	var button := Button.new()

	instance.call("_on_buy_pressed", "body_1", button)
	instance.call("_on_buy_pressed", "body_1", button)

	var reloaded := SaveStore.new(path).load()
	check.call(int(reloaded.get("memory_points", -1)) == 0, "calling the buy handler twice for the same node only deducts once (8 -> 0, not negative)")

	_free(instance)
	button.free()
	_cleanup(path)


func _test_vault_unowned_shows_silhouette_no_action(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var info_label: Label = row.get_child(0)
	var action_button: Button = row.get_child(1)

	check.call(info_label.text == tr("ui.meta.heirloom_unknown"), "an unowned heirloom shows the silhouette placeholder, not its real name")
	check.call(not action_button.visible, "an unowned heirloom has no visible equip action")

	_free(instance)
	_cleanup(path)


func _test_vault_owned_unequipped_shows_equip_button(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var info_label: Label = row.get_child(0)
	var action_button: Button = row.get_child(1)

	check.call(info_label.text != tr("ui.meta.heirloom_unknown"), "an owned heirloom shows its real name/desc, not the silhouette placeholder")
	check.call(action_button.visible and not action_button.disabled, "an owned, unequipped heirloom (free slot available) shows an enabled equip action")
	check.call(action_button.text == tr("ui.meta.equip"), "the action button reads 'Equip'")

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: removing meta.gd's SaveStore.save() call after
## equip() would turn this red.
func _test_equip_persists_and_shows_unequip(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var action_button: Button = row.get_child(1)

	instance.call("_on_equip_pressed", "pallid_mask", 1, action_button)

	var reloaded := SaveStore.new(path).load()
	check.call((reloaded.get("equipped", []) as Array).has("pallid_mask"), "equipping pallid_mask persists it into save.equipped")

	var refreshed_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var refreshed_button: Button = refreshed_row.get_child(1)
	check.call(refreshed_button.text == tr("ui.meta.unequip"), "after equipping, the (rebuilt) row shows an 'Unequip' action")

	_free(instance)
	_cleanup(path)


func _test_unequip_persists_and_shows_equip_again(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask"], "equipped": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var action_button: Button = row.get_child(1)
	check.call(action_button.text == tr("ui.meta.unequip"), "unequip setup: row starts showing 'Unequip'")

	instance.call("_on_unequip_pressed", "pallid_mask", action_button)

	var reloaded := SaveStore.new(path).load()
	check.call(not (reloaded.get("equipped", []) as Array).has("pallid_mask"), "unequipping pallid_mask persists its removal from save.equipped")

	var refreshed_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var refreshed_button: Button = refreshed_row.get_child(1)
	check.call(refreshed_button.text == tr("ui.meta.equip"), "after unequipping, the (rebuilt) row shows 'Equip' again")

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion ("超裝走 can_equip 拒絕並顯示原因"): with only 1
## slot (no item_slot nodes purchased) and one heirloom already equipped, a
## second owned-but-unequipped heirloom's action must be disabled with the
## denial reason shown, not silently omitted or crashing.
func _test_equip_denied_when_slots_full(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask", "grave_frost"], "equipped": ["grave_frost"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var action_button: Button = row.get_child(1)

	check.call(action_button.disabled, "pallid_mask (owned, unequipped, but slots full) shows a disabled action")
	check.call(action_button.text == tr("ui.meta.equip_denied_no_free_slots"), "the disabled action shows the 'no free slots' denial reason, not a generic/blank label")

	_free(instance)
	_cleanup(path)
