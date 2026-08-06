extends RefCounted
## Unit tests for src/meta/memory_tree.gd, run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).
##
## Shape/content tests run against the real res://data/skill_tree.json
## (12-node placeholder set: body_1..4 / mind_1..4 / reinc_1..4 — see
## .claude/briefs/p2a-meta-core.md for the definition). Schema-error cases
## use the same fixture-injection technique as EventDB's tests (mutate the
## live instance's loaded dictionaries directly, call the real validate(),
## then reload() to restore real on-disk data for every test after).

const MemoryTree := preload("res://src/meta/memory_tree.gd")


func run(check: Callable) -> void:
	_test_validate_real_data_passes(check)
	_test_node_count_is_12(check)
	_test_validate_data_and_translations_split_both_pass_on_real_data(check)
	_test_validate_data_source_never_references_translation_check(check)

	_test_all_nodes_composition(check)
	_test_all_nodes_returns_independent_copies(check)

	_test_can_buy_rejects_unknown_node(check)
	_test_can_buy_rejects_insufficient_points(check)
	_test_can_buy_rejects_requires_not_met(check)
	_test_can_buy_accepts_when_conditions_met(check)

	_test_buy_success_deducts_points_and_marks_purchased(check)
	_test_buy_duplicate_rejected_no_double_charge(check)
	_test_buy_failure_leaves_save_unchanged(check)

	_test_aggregate_effects_sums_max_hp(check)
	_test_aggregate_effects_sums_max_san(check)
	_test_aggregate_effects_sums_item_slot(check)
	_test_aggregate_effects_sums_foresight(check)
	_test_aggregate_effects_sets_insight_always(check)
	_test_aggregate_effects_ignores_unpurchased_nodes(check)

	_test_validate_rejects_requires_target_missing(check)
	_test_validate_rejects_op_outside_whitelist(check)
	_test_validate_rejects_cycle(check)
	_test_validate_rejects_cost_zero(check)
	_test_validate_rejects_cost_negative(check)
	_test_validate_rejects_missing_name_key(check)
	_test_validate_rejects_missing_desc_key(check)
	_test_validate_rejects_duplicate_id(check)
	_test_validate_rejects_infinite_value(check)


func _fresh_save() -> Dictionary:
	return {
		"version": 1,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
	}


# ---------------------------------------------------------------------------
# validate() on real data / shape
# ---------------------------------------------------------------------------

func _test_validate_real_data_passes(check: Callable) -> void:
	var tree := MemoryTree.new()
	var errors := tree.validate()
	if not errors.is_empty():
		for e in errors:
			print("  MemoryTree.validate() error: %s" % e)
	check.call(errors.is_empty(), "MemoryTree.validate() returns no errors against real skill_tree.json")


func _test_node_count_is_12(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()  # forces _load()
	check.call(tree._node_order.size() == 12, "skill_tree.json defines exactly 12 nodes (got %d)" % tree._node_order.size())


## Regression guard for the P2b three-way start-gate work (main decision:
## "方案 A" — mirror EventDB's validate_data()/validate_translations() split
## exactly). Can't prove validate_data() is actually export-safe from inside
## the source-tree test suite (that needs a real .pck — see
## tools/export_smoke.gd), but does guard the split itself: if someone
## re-merges the two, or validate_data() picks up a translation-only check
## by accident, this still passes on real data and gives no signal, so the
## real teeth are _test_validate_data_source_never_references_translation_check
## below plus the live export_smoke mutation drill (see the P2b completion
## report).
func _test_validate_data_and_translations_split_both_pass_on_real_data(check: Callable) -> void:
	var tree := MemoryTree.new()
	var data_errors: Array = tree.validate_data()
	check.call(data_errors.is_empty(), "validate_data() returns no errors against real skill_tree.json (got: %s)" % str(data_errors))

	var translation_errors: Array = tree.validate_translations()
	check.call(translation_errors.is_empty(), "validate_translations() returns no errors against real skill_tree.json/strings.csv (got: %s)" % str(translation_errors))

	var combined: Array = tree.validate()
	check.call(combined.size() == data_errors.size() + translation_errors.size(), "validate() is exactly the union of validate_data() and validate_translations()")


## Extracts the text of a single top-level function from GDScript source —
## same technique meta_save_store_tests.gd uses for its remove(_path)
## guard, for the same reason: a regression that re-adds a
## TranslationCheck call inside validate_data() must be caught by reading
## the actual source, independent of what real data happens to produce at
## runtime (a CSV read failure wouldn't necessarily show up as a distinct
## error against a healthy dev-tree strings.csv, but it WOULD show up
## against a real export — this guard fires long before anyone needs a
## real .pck to notice).
func _extract_function_body(source: String, func_signature: String) -> String:
	var start := source.find(func_signature)
	if start == -1:
		return ""
	var next := source.find("\nfunc ", start + func_signature.length())
	if next == -1:
		return source.substr(start)
	return source.substr(start, next - start)


func _test_validate_data_source_never_references_translation_check(check: Callable) -> void:
	var source := FileAccess.get_file_as_string("res://src/meta/memory_tree.gd")
	check.call(source != "", "loaded memory_tree.gd's own source text for the independent-of-runtime guard below")

	var body := _extract_function_body(source, "func validate_data() -> Array:")
	check.call(body != "", "located validate_data()'s function body within memory_tree.gd's source")
	check.call(body.find("TranslationCheck") == -1, "validate_data()'s source text never references TranslationCheck — it must stay schema-only and safe against an exported build")


# ---------------------------------------------------------------------------
# all_nodes() (P2b UI seam)
# ---------------------------------------------------------------------------

func _test_all_nodes_composition(check: Callable) -> void:
	var tree := MemoryTree.new()
	var nodes := tree.all_nodes()
	check.call(nodes.size() == 12, "all_nodes().size() == 12 (got %d)" % nodes.size())
	var ids: Array = []
	for node in nodes:
		ids.append(String(node.get("id", "")))
	check.call(ids.has("body_1") and ids.has("reinc_4"), "all_nodes() includes real node ids across both ends of file order")


func _test_all_nodes_returns_independent_copies(check: Callable) -> void:
	var tree := MemoryTree.new()
	var nodes := tree.all_nodes()
	if nodes.size() > 0:
		nodes[0]["id"] = "polluted"
	var nodes_again := tree.all_nodes()
	var polluted := false
	for node in nodes_again:
		if String(node.get("id", "")) == "polluted":
			polluted = true
	check.call(not polluted, "mutating an all_nodes() result does not affect the next all_nodes() call")


# ---------------------------------------------------------------------------
# can_buy() rejection matrix
# ---------------------------------------------------------------------------

func _test_can_buy_rejects_unknown_node(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 999
	var result := tree.can_buy("does_not_exist", save)
	check.call(not result.get("ok", true), "can_buy() rejects an unknown node id")
	check.call(String(result.get("reason", "")) == "unknown_node", "can_buy() reason for unknown id is 'unknown_node'")


func _test_can_buy_rejects_insufficient_points(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 0
	var result := tree.can_buy("body_1", save)
	check.call(not result.get("ok", true), "can_buy() rejects when memory_points < cost")
	check.call(String(result.get("reason", "")) == "insufficient_points", "can_buy() reason for insufficient points is 'insufficient_points'")


func _test_can_buy_rejects_requires_not_met(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 999
	var result := tree.can_buy("body_2", save)
	check.call(not result.get("ok", true), "can_buy() rejects a node whose requires aren't all purchased")
	check.call(String(result.get("reason", "")) == "requires_not_met", "can_buy() reason for unmet requires is 'requires_not_met'")


func _test_can_buy_accepts_when_conditions_met(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 8
	var result := tree.can_buy("body_1", save)
	check.call(result.get("ok", false), "can_buy() accepts a requires-less node with sufficient points")


# ---------------------------------------------------------------------------
# buy() call matrix
# ---------------------------------------------------------------------------

func _test_buy_success_deducts_points_and_marks_purchased(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 8

	var result := tree.buy("body_1", save)
	check.call(result.get("ok", false), "buy() succeeds when conditions are met")
	check.call(int(save.get("memory_points", -1)) == 0, "buy() deducts the node's cost from memory_points")
	check.call(bool((save.get("purchased", {}) as Dictionary).get("body_1", false)), "buy() marks the node purchased")


## ★ Removing the purchased[] duplicate check would let this buy a second
## time and double-deduct — see the acceptance criterion "buy 重複購買拒絕".
func _test_buy_duplicate_rejected_no_double_charge(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 8

	var first := tree.buy("body_1", save)
	check.call(first.get("ok", false), "first buy() of body_1 succeeds")

	var second := tree.buy("body_1", save)
	check.call(not second.get("ok", true), "second buy() of the same node is rejected")
	check.call(String(second.get("reason", "")) == "already_purchased", "second buy() reason is 'already_purchased'")
	check.call(int(save.get("memory_points", -1)) == 0, "the rejected duplicate buy() does not deduct memory_points again (still 0, not negative)")


func _test_buy_failure_leaves_save_unchanged(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["memory_points"] = 100
	var before := save.duplicate(true)

	var result := tree.buy("body_2", save)
	check.call(not result.get("ok", true), "buy() on a node with unmet requires is rejected")
	check.call(save == before, "a rejected buy() leaves `save` byte-for-byte unchanged")


# ---------------------------------------------------------------------------
# aggregate_effects()
# ---------------------------------------------------------------------------

func _test_aggregate_effects_sums_max_hp(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"body_1": true, "body_3": true}
	var agg := tree.aggregate_effects(save)
	check.call(int(agg.get("max_hp_bonus", -1)) == 15, "aggregate_effects sums max_hp across purchased nodes (body_1 +5, body_3 +10 == 15)")


func _test_aggregate_effects_sums_max_san(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"mind_1": true, "mind_2": true}
	var agg := tree.aggregate_effects(save)
	check.call(int(agg.get("max_san_bonus", -1)) == 10, "aggregate_effects sums max_san across purchased nodes (mind_1 +5, mind_2 +5 == 10)")


func _test_aggregate_effects_sums_item_slot(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"reinc_1": true}
	var agg := tree.aggregate_effects(save)
	check.call(int(agg.get("item_slots", -1)) == 1, "aggregate_effects sums item_slot bonuses (reinc_1 +1)")


func _test_aggregate_effects_sums_foresight(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"reinc_2": true, "reinc_3": true}
	var agg := tree.aggregate_effects(save)
	check.call(int(agg.get("foresight_charges", -1)) == 2, "aggregate_effects sums foresight bonuses (reinc_2 +1, reinc_3 +1 == 2)")


func _test_aggregate_effects_sets_insight_always(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"reinc_4": true}
	var agg := tree.aggregate_effects(save)
	check.call(bool(agg.get("insight_always", false)) == true, "aggregate_effects sets insight_always true when reinc_4 is purchased")


func _test_aggregate_effects_ignores_unpurchased_nodes(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	var agg := tree.aggregate_effects(save)
	check.call(int(agg.get("max_hp_bonus", -1)) == 0 and int(agg.get("max_san_bonus", -1)) == 0 and int(agg.get("item_slots", -1)) == 0 and int(agg.get("foresight_charges", -1)) == 0 and bool(agg.get("insight_always", true)) == false, "aggregate_effects on an empty purchased map returns all-zero/false")


# ---------------------------------------------------------------------------
# validate() schema-error fixtures
# ---------------------------------------------------------------------------

func _test_validate_rejects_requires_target_missing(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()  # force _load()
	tree._nodes["fixture_bad_requires"] = {
		"id": "fixture_bad_requires",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": ["does_not_exist"],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_bad_requires")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("does_not_exist") != -1:
			found = true
	check.call(found, "validate() flags a requires target that does not exist")

	tree.reload()


func _test_validate_rejects_op_outside_whitelist(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_bad_op"] = {
		"id": "fixture_bad_op",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": [],
		"effect": {"op": "bogus_op", "value": 1},
	}
	tree._node_order.append("fixture_bad_op")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("bogus_op") != -1:
			found = true
	check.call(found, "validate() flags an effect.op outside the whitelist")

	tree.reload()


func _test_validate_rejects_cycle(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cycle_a"] = {
		"id": "fixture_cycle_a",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": ["fixture_cycle_b"],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._nodes["fixture_cycle_b"] = {
		"id": "fixture_cycle_b",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": ["fixture_cycle_a"],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cycle_a")
	tree._node_order.append("fixture_cycle_b")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cycle") != -1:
			found = true
	check.call(found, "validate() flags a cycle in the requires graph")

	tree.reload()


func _test_validate_rejects_cost_zero(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cost_zero"] = {
		"id": "fixture_cost_zero",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 0,
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_zero")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cost must be an integer > 0") != -1:
			found = true
	check.call(found, "validate() flags a node with cost == 0")

	tree.reload()


func _test_validate_rejects_cost_negative(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cost_negative"] = {
		"id": "fixture_cost_negative",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": -5,
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_negative")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cost must be an integer > 0") != -1:
			found = true
	check.call(found, "validate() flags a node with a negative cost")

	tree.reload()


func _test_validate_rejects_missing_name_key(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_no_name_key"] = {
		"id": "fixture_no_name_key",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_no_name_key")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("fixture_no_name_key") != -1 and String(e).find("missing name_key") != -1:
			found = true
	check.call(found, "validate() flags a node missing name_key")

	tree.reload()


func _test_validate_rejects_missing_desc_key(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_no_desc_key"] = {
		"id": "fixture_no_desc_key",
		"name_key": "skill_tree.body_1.name",
		"cost": 5,
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_no_desc_key")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("fixture_no_desc_key") != -1 and String(e).find("missing desc_key") != -1:
			found = true
	check.call(found, "validate() flags a node missing desc_key")

	tree.reload()


## Unlike the other schema-error fixtures above (which mutate the live
## default-path instance's already-loaded dictionaries), duplicate-id
## detection happens INSIDE _load() itself — so this drives it through a
## real temporary skill_tree.json with two entries sharing an id, pointed
## at via the constructor's injectable path, exercising the actual
## production dedup-and-log code path (see MemoryTree._load()).
func _test_validate_rejects_duplicate_id(check: Callable) -> void:
	var path := "user://test_skilltree_dup_%d.json" % Time.get_ticks_usec()
	var content := JSON.stringify([
		{"id": "dup", "name_key": "skill_tree.body_1.name", "desc_key": "skill_tree.body_1.desc", "cost": 5, "requires": [], "effect": {"op": "max_hp", "value": 1}},
		{"id": "dup", "name_key": "skill_tree.body_1.name", "desc_key": "skill_tree.body_1.desc", "cost": 5, "requires": [], "effect": {"op": "max_hp", "value": 1}},
	])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()

	var tree := MemoryTree.new(path)
	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("duplicate id 'dup'") != -1:
			found = true
	check.call(found, "validate() flags a duplicate node id across two entries in skill_tree.json")

	var dir := DirAccess.open("user://")
	if dir and dir.file_exists(path):
		dir.remove(path)


func _test_validate_rejects_infinite_value(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_infinite_value"] = {
		"id": "fixture_infinite_value",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": 5,
		"requires": [],
		"effect": {"op": "max_hp", "value": 1.0 / 0.0},
	}
	tree._node_order.append("fixture_infinite_value")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("effect.value must be an integer") != -1:
			found = true
	check.call(found, "validate() flags an effect.value of inf (is_finite() guard)")

	tree.reload()
