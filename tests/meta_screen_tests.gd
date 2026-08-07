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
##
## Tree-UI wave (meta-tree-ui brief): the flat TreeList row-per-node layout
## is gone — nodes are now icon Buttons ("NodeButton_<id>", each wrapping a
## child "Icon" TextureRect) laid out under three branch columns
## (BodyColumn/MindColumn/ReincColumn), selected via click into a shared
## DetailPanel rather than each row carrying its own inline buy button.
## VaultList rows are now each wrapped in a "VaultCard_<id>" PanelContainer
## (brief item 3's card restyle), so _find_vault_row() below descends one
## extra level to the card's "Row" child versus the old row-is-the-direct-
## child structure.

const SaveStore := preload("res://src/meta/save_store.gd")
const MemoryTree := preload("res://src/meta/memory_tree.gd")
const Meta := preload("res://scenes/meta.gd")

var VIEWPORT_SIZE := Vector2(
	ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
	ProjectSettings.get_setting("display/window/size/viewport_height", 720)
)

const NODE_ORDER := ["body_1", "body_2", "body_3", "body_4", "mind_1", "mind_2", "mind_3", "mind_4", "reinc_1", "reinc_2", "reinc_3", "reinc_4"]
const COLUMN_NAME_BY_BRANCH := {"body": "BodyColumn", "mind": "MindColumn", "reinc": "ReincColumn"}

var _path_counter := 0


func run(check: Callable) -> void:
	_test_node_visual_state_pure_function(check)

	_test_smoke_fresh_save(check)
	_test_tree_node_icons_and_modulate(check)
	_test_connectors_exist_for_every_requires_edge(check)
	_test_click_buyable_node_enables_detail_buy_button(check)
	_test_click_insufficient_node_shows_disabled_button_and_missing_text(check)
	_test_buy_persists_and_refreshes_node(check)
	_test_buy_twice_in_a_row_does_not_double_charge(check)
	_test_vault_unowned_shows_silhouette_no_action(check)
	_test_vault_owned_unequipped_shows_equip_button(check)
	_test_equip_persists_and_shows_unequip(check)
	_test_unequip_persists_and_shows_equip_again(check)
	_test_equip_denied_when_slots_full(check)
	_test_buy_save_failure_reverts_state_and_shows_failure(check)
	_test_equip_save_failure_reverts_state_and_shows_failure(check)
	_test_unequip_save_failure_reverts_state_and_shows_failure(check)
	_test_equip_save_failure_reverts_slot_state_for_other_row(check)
	_test_unequip_save_failure_reverts_slot_state_for_other_row(check)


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


func _write_raw(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()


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


func _branch_of(id: String) -> String:
	return id.split("_")[0]


func _find_node_button(instance: Node, id: String) -> Button:
	var column_name: String = COLUMN_NAME_BY_BRANCH[_branch_of(id)]
	return instance.get_node("Layout/ScrollContainer/ContentVBox/TreeArea/%s/NodeButton_%s" % [column_name, id]) as Button


func _find_vault_row(instance: Node, item_index: int) -> HBoxContainer:
	var vault_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/VaultList")
	var card: PanelContainer = vault_list.get_child(item_index) as PanelContainer
	return card.get_node("Row") as HBoxContainer


## ★ acceptance criterion (seam): Meta.node_visual_state() is a pure,
## independently-callable function — no scene tree required. Exercises all
## four example states the brief asks for: purchased, buyable, insufficient
## fragments (locked), and requires_not_met (locked) — against the real
## skill_tree.json data (body_1/body_2 nodes, same fixture-style costs the
## other MemoryTree tests use).
func _test_node_visual_state_pure_function(check: Callable) -> void:
	var tree := MemoryTree.new()

	var purchased_save := {"purchased": {"body_1": true}, "fragments": {}}
	check.call(Meta.node_visual_state(tree, "body_1", purchased_save) == "purchased", "node_visual_state: an already-purchased node reports 'purchased'")

	var buyable_save := {"purchased": {}, "fragments": {"flesh": 6}}
	check.call(Meta.node_visual_state(tree, "body_1", buyable_save) == "buyable", "node_visual_state: body_1 (cost flesh:6, no requires) with exactly 6 flesh reports 'buyable'")

	var insufficient_save := {"purchased": {}, "fragments": {"flesh": 0}}
	check.call(Meta.node_visual_state(tree, "body_1", insufficient_save) == "locked", "node_visual_state: body_1 with 0 flesh (insufficient_fragments) reports 'locked'")

	var requires_not_met_save := {"purchased": {}, "fragments": {"flesh": 999}}
	check.call(Meta.node_visual_state(tree, "body_2", requires_not_met_save) == "locked", "node_visual_state: body_2 (requires body_1, not purchased) reports 'locked' even with ample fragments (requires_not_met, not insufficient_fragments)")

	# ★ mutation guard: a stub that always returns "buyable" would pass the
	# buyable case above but must fail both locked cases and the purchased
	# case — pinning the function to actually branch on purchased/can_buy
	# rather than a constant.
	check.call(Meta.node_visual_state(tree, "body_1", purchased_save) != "buyable", "node_visual_state mutation guard: purchased must not read as buyable")


func _test_smoke_fresh_save(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)

	var instance := _instantiate_meta(path)
	check.call(is_instance_valid(instance), "meta.tscn: instantiate + _ready() completes without the instance being freed")

	var back_button: Button = instance.get_node("Layout/BackButton")
	var min_size: Vector2 = back_button.get_combined_minimum_size()
	check.call(min_size.x <= VIEWPORT_SIZE.x and min_size.y <= VIEWPORT_SIZE.y, "meta.tscn layout guard (leaf node): BackButton combined_minimum_size %s fits viewport %s" % [min_size, VIEWPORT_SIZE])

	for id in NODE_ORDER:
		var button := _find_node_button(instance, id)
		check.call(button != null, "meta.tscn: NodeButton_%s exists under its branch column" % id)

	var vault_list: VBoxContainer = instance.get_node("Layout/ScrollContainer/ContentVBox/VaultList")
	check.call(vault_list.get_child_count() == 3, "meta.tscn: vault list shows all 3 heirlooms (got %d)" % vault_list.get_child_count())

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: every node has a TextureRect ("Icon") with a
## non-null texture, and purchased vs. locked nodes carry a different
## modulate (brief: "已購節點與鎖定節點 modulate 不同").
func _test_tree_node_icons_and_modulate(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"flesh": 8, "mind": 6}, "purchased": {"body_1": true}})

	var instance := _instantiate_meta(path)

	for id in NODE_ORDER:
		var button := _find_node_button(instance, id)
		var icon: TextureRect = button.get_node("Icon")
		check.call(icon.texture != null, "NodeButton_%s's Icon has a non-null texture" % id)

	var body_1_icon: TextureRect = _find_node_button(instance, "body_1").get_node("Icon")
	var body_2_icon: TextureRect = _find_node_button(instance, "body_2").get_node("Icon")
	check.call(body_1_icon.modulate != body_2_icon.modulate, "purchased body_1's icon modulate differs from locked body_2's icon modulate (body_2 needs 9 flesh, only 8 available)")

	var mind_1_icon: TextureRect = _find_node_button(instance, "mind_1").get_node("Icon")
	check.call(mind_1_icon.modulate == body_1_icon.modulate, "buyable mind_1 (affordable, no requires) shares purchased body_1's full-color modulate, not the dimmed locked modulate")

	_free(instance)
	_cleanup(path)


## ★ mutation guard: skill_tree.json's requires graph has 9 edges (3 per
## branch: node 2->1, 3->2, 4->3), computed here from the real MemoryTree
## data rather than hardcoded, so this stays valid if the data changes.
## Removing _build_connectors()'s call (or gutting its body) drops this to 0.
func _test_connectors_exist_for_every_requires_edge(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)

	var tree := MemoryTree.new()
	var expected_edges := 0
	for node in tree.all_nodes():
		expected_edges += (node.get("requires", []) as Array).size()
	check.call(expected_edges > 0, "sanity: skill_tree.json has at least one requires edge to test connectors against (got %d)" % expected_edges)

	var instance := _instantiate_meta(path)

	var found_edges := 0
	for branch in COLUMN_NAME_BY_BRANCH.keys():
		var column: Control = instance.get_node("Layout/ScrollContainer/ContentVBox/TreeArea/%s" % COLUMN_NAME_BY_BRANCH[branch])
		var connectors: Control = column.get_node("Connectors")
		for child in connectors.get_children():
			check.call(child is Line2D, "every Connectors child is a Line2D (got %s)" % child.get_class())
			found_edges += 1

	check.call(found_edges == expected_edges, "connector Line2D count (%d) matches skill_tree.json's requires edge count (%d)" % [found_edges, expected_edges])

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: clicking a buyable node selects it and enables
## the shared detail panel's buy button.
func _test_click_buyable_node_enables_detail_buy_button(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"mind": 6}})

	var instance := _instantiate_meta(path)
	instance.call("_on_node_pressed", "mind_1")

	var buy_button: Button = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailBuyButton")
	check.call(not buy_button.disabled, "clicking mind_1 (affordable, no requires) enables the detail panel's buy button")

	var name_label: Label = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailNameLabel")
	check.call(name_label.text == tr("skill_tree.mind_1.name"), "the detail panel shows the selected node's name")

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: clicking an unaffordable node disables the buy
## button and shows non-empty shortfall text (brief: "缺額文字非空").
func _test_click_insufficient_node_shows_disabled_button_and_missing_text(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"flesh": 0}})

	var instance := _instantiate_meta(path)
	instance.call("_on_node_pressed", "body_1")

	var buy_button: Button = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailBuyButton")
	check.call(buy_button.disabled, "clicking body_1 with 0 flesh (cost 6) disables the detail panel's buy button")

	var missing_label: RichTextLabel = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailMissingLabel")
	check.call(missing_label.text != "", "the detail panel's missing-fragments label is non-empty for an unaffordable node")

	_free(instance)
	_cleanup(path)


## ★ acceptance criterion: removing meta.gd's SaveStore.save() call after
## buy() would turn this red — reloading the save would show no purchase.
func _test_buy_persists_and_refreshes_node(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"flesh": 6}})

	var instance := _instantiate_meta(path)
	instance.call("_on_node_pressed", "body_1")
	instance.call("_on_detail_buy_pressed")

	var reloaded := SaveStore.new(path).load()
	check.call(int((reloaded.get("fragments", {}) as Dictionary).get("flesh", -1)) == 0, "buying body_1 (cost {flesh:6}) deducts flesh to 0 and persists it")
	check.call(bool((reloaded.get("purchased", {}) as Dictionary).get("body_1", false)), "buying body_1 persists purchased['body_1'] = true")

	var buy_button: Button = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailBuyButton")
	check.call(buy_button.disabled, "after buying, the detail panel's buy button shows a disabled purchased state")
	check.call(buy_button.text == tr("ui.meta.node_status_purchased"), "after buying, the detail panel's buy button reads 'Purchased'")

	var body_1_icon: TextureRect = _find_node_button(instance, "body_1").get_node("Icon")
	check.call(body_1_icon.modulate == Meta.NODE_MODULATE_NORMAL, "after buying, body_1's icon shows the full-color (purchased) modulate")

	_free(instance)
	_cleanup(path)


## Anti-reentrancy: MemoryTree.buy() itself rejects a second call
## (already_purchased) — calling the handler twice in a row (simulating a
## double-dispatch) must not double-deduct.
func _test_buy_twice_in_a_row_does_not_double_charge(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"flesh": 6}})

	var instance := _instantiate_meta(path)
	instance.call("_on_node_pressed", "body_1")
	instance.call("_on_detail_buy_pressed")
	instance.call("_on_node_pressed", "body_1")
	instance.call("_on_detail_buy_pressed")

	var reloaded := SaveStore.new(path).load()
	check.call(int((reloaded.get("fragments", {}) as Dictionary).get("flesh", -1)) == 0, "calling the buy handler twice for the same node only deducts once (6 -> 0, not negative)")

	_free(instance)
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


## ★ review fix F2 acceptance criterion (buy path): MemoryTree.buy() mutates
## `_save` in memory (deducting points, marking purchased) BEFORE any disk
## write happens. If the subsequent SaveStore.save() fails, the UI must not
## keep showing that phantom purchase — it must revert to what's actually
## on disk and show a failure message.
func _test_buy_save_failure_reverts_state_and_shows_failure(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"fragments": {"flesh": 6}})

	var instance := _instantiate_meta(path)
	instance.call("_on_node_pressed", "body_1")

	var typed: Meta = instance
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")
	typed._store._debug_tmp_open_mode = FileAccess.READ

	instance.call("_on_detail_buy_pressed")

	var reloaded := SaveStore.new(path).load()
	check.call(int((reloaded.get("fragments", {}) as Dictionary).get("flesh", -1)) == 6, "a failed buy save leaves the on-disk save untouched (flesh still 6, not deducted)")
	check.call(not bool((reloaded.get("purchased", {}) as Dictionary).get("body_1", false)), "a failed buy save leaves body_1 unpurchased on disk")

	var buy_button: Button = instance.get_node("Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailBuyButton")
	check.call(buy_button.text == tr("ui.meta.save_failed"), "after a failed buy save, the detail panel's buy button shows the save-failure message instead of a phantom 'purchased'/'buy' state (got: '%s')" % buy_button.text)

	var flesh_label: Label = instance.get_node("Layout/StatsRow/FleshAmountLabel")
	check.call(flesh_label.text.find("6") != -1, "after a failed buy save, the flesh balance label still shows the pre-purchase amount (6), matching disk")

	_free(instance)
	_cleanup(path)


## See _test_buy_save_failure_reverts_state_and_shows_failure()'s doc
## comment — same fault-injection mechanism and same acceptance criterion,
## exercised against the equip path.
func _test_equip_save_failure_reverts_state_and_shows_failure(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var action_button: Button = row.get_child(1)

	var typed: Meta = instance
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")
	typed._store._debug_tmp_open_mode = FileAccess.READ

	instance.call("_on_equip_pressed", "pallid_mask", 1, action_button)

	var reloaded := SaveStore.new(path).load()
	check.call(not (reloaded.get("equipped", []) as Array).has("pallid_mask"), "a failed equip save leaves the on-disk save untouched (pallid_mask still not equipped)")

	var refreshed_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var refreshed_button: Button = refreshed_row.get_child(1)
	check.call(refreshed_button.text == tr("ui.meta.save_failed"), "after a failed equip save, the row's action button shows the save-failure message instead of a phantom 'Unequip' state (got: '%s')" % refreshed_button.text)

	_free(instance)
	_cleanup(path)


## See _test_buy_save_failure_reverts_state_and_shows_failure()'s doc
## comment — same fault-injection mechanism and same acceptance criterion,
## exercised against the unequip path.
func _test_unequip_save_failure_reverts_state_and_shows_failure(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask"], "equipped": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var action_button: Button = row.get_child(1)
	check.call(action_button.text == tr("ui.meta.unequip"), "unequip-failure setup: row starts showing 'Unequip'")

	var typed: Meta = instance
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")
	typed._store._debug_tmp_open_mode = FileAccess.READ

	instance.call("_on_unequip_pressed", "pallid_mask", action_button)

	var reloaded := SaveStore.new(path).load()
	check.call((reloaded.get("equipped", []) as Array).has("pallid_mask"), "a failed unequip save leaves the on-disk save untouched (pallid_mask still equipped)")

	var refreshed_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var refreshed_button: Button = refreshed_row.get_child(1)
	check.call(refreshed_button.text == tr("ui.meta.save_failed"), "after a failed unequip save, the row's action button shows the save-failure message instead of a phantom 'Equip' state (got: '%s')" % refreshed_button.text)

	_free(instance)
	_cleanup(path)


## ★ review-chain complaint (R1, complexity round 2): the `_save = _store.load()`
## revert inside _on_equip_pressed()'s failure branch had ZERO test coverage —
## reviewer's mutation proof found that deleting it left every existing test
## green, because the failing row's OWN button text is unconditionally
## overwritten to "save_failed" by `_save_failed_id` right after (see
## meta.gd's F2 doc comment), which hides whatever the revert logic actually
## produced from that row's own assertions.
##
## The fix is to observe a DIFFERENT row the failure never touches directly:
## HeirloomVault.equip() mutates `save["equipped"]` in place (Dictionaries
## are references in GDScript) the instant it's called — BEFORE the
## subsequent SaveStore.save() call even runs — so if the revert is removed,
## `_save.equipped` keeps the phantom pallid_mask appended even though the
## disk write never happened. grave_frost (also owned, also unequipped,
## slots == 1) is slot-sensitive to exactly that phantom: with the revert
## intact, `_save` is reloaded from disk (still empty `equipped`), so
## grave_frost's can_equip() sees a free slot and offers "Equip"; with the
## revert removed, it sees the phantom-occupied slot and shows a disabled
## "no free slots" denial instead.
func _test_equip_save_failure_reverts_slot_state_for_other_row(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask", "grave_frost"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var pallid_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var pallid_button: Button = pallid_row.get_child(1)

	var typed: Meta = instance
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")
	typed._store._debug_tmp_open_mode = FileAccess.READ

	instance.call("_on_equip_pressed", "pallid_mask", 1, pallid_button)

	var grave_row := _find_vault_row(instance, item_order.find("grave_frost"))
	var grave_button: Button = grave_row.get_child(1)
	check.call(not grave_button.disabled, "after a failed equip of pallid_mask, grave_frost's row (never overwritten by the failing row's own save_failed text) still shows an enabled action — the phantom in-memory equip was reverted, so its slot check sees the true (still-empty) disk state")
	check.call(grave_button.text == tr("ui.meta.equip"), "grave_frost's button reads 'Equip', not a phantom 'no free slots' denial (got: '%s')" % grave_button.text)

	_free(instance)
	_cleanup(path)


## See _test_equip_save_failure_reverts_slot_state_for_other_row()'s doc
## comment — same rationale and same mechanism (HeirloomVault.unequip() also
## mutates `save["equipped"]` by reference before SaveStore.save() runs),
## mirrored for the unequip path: pallid_mask starts equipped (slots == 1,
## so it occupies the only slot); after a failed unequip, grave_frost's own
## slot check is the observation point — with the revert intact it correctly
## still sees the slot as occupied (matching disk, which never actually
## freed it) and stays disabled; with the revert removed it would
## incorrectly see a free slot and offer "Equip".
func _test_unequip_save_failure_reverts_slot_state_for_other_row(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["pallid_mask", "grave_frost"], "equipped": ["pallid_mask"]})

	var instance := _instantiate_meta(path)
	var item_order := ["pallid_mask", "grave_frost", "spiral_sigil"]
	var pallid_row := _find_vault_row(instance, item_order.find("pallid_mask"))
	var pallid_button: Button = pallid_row.get_child(1)
	check.call(pallid_button.text == tr("ui.meta.unequip"), "unequip setup: pallid_mask row starts showing 'Unequip'")

	var typed: Meta = instance
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")
	typed._store._debug_tmp_open_mode = FileAccess.READ

	instance.call("_on_unequip_pressed", "pallid_mask", pallid_button)

	var grave_row := _find_vault_row(instance, item_order.find("grave_frost"))
	var grave_button: Button = grave_row.get_child(1)
	check.call(grave_button.disabled, "after a failed unequip of pallid_mask, grave_frost's row (never overwritten by the failing row's own save_failed text) still shows a disabled action — the phantom in-memory unequip was reverted, so its slot check correctly still sees pallid_mask occupying the only slot, matching disk")
	check.call(grave_button.text == tr("ui.meta.equip_denied_no_free_slots"), "grave_frost's button shows the 'no free slots' denial, not a phantom enabled 'Equip' (got: '%s')" % grave_button.text)

	_free(instance)
	_cleanup(path)
