extends RefCounted
## Unit tests for src/meta/memory_tree.gd, run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).
##
## Shape/content tests run against the real res://data/skill_tree.json
## (12-node placeholder set: body_1..4 / mind_1..4 / reinc_1..4 — see
## .claude/briefs/p2a-meta-core.md for the definition, ADR 0009 for the
## fragment-economy cost table this file now exercises: body_1 {flesh:6},
## body_2 {flesh:9}, body_3 {flesh:14,mind:3}). Schema-error cases use the
## same fixture-injection technique as EventDB's tests (mutate the live
## instance's loaded dictionaries directly, call the real validate(), then
## reload() to restore real on-disk data for every test after).

const MemoryTree := preload("res://src/meta/memory_tree.gd")


func run(check: Callable) -> void:
	_test_validate_real_data_passes(check)
	_test_node_count_is_12(check)
	_test_validate_data_and_translations_split_both_pass_on_real_data(check)
	_test_validate_data_source_never_references_translation_check(check)

	_test_all_nodes_composition(check)
	_test_all_nodes_returns_independent_copies(check)

	_test_can_buy_rejects_unknown_node(check)
	_test_can_buy_rejects_insufficient_fragments(check)
	_test_can_buy_rejects_requires_not_met(check)
	_test_can_buy_accepts_when_conditions_met(check)
	_test_can_buy_rejects_when_only_one_of_two_systems_is_short(check)

	_test_buy_success_deducts_fragments_and_marks_purchased(check)
	_test_buy_deducts_across_every_system_a_multi_system_cost_touches(check)
	_test_buy_duplicate_rejected_no_double_charge(check)
	_test_buy_failure_leaves_save_unchanged(check)
	_test_buy_insufficient_fragments_deducts_nothing_from_any_system(check)

	_test_missing_for_unknown_node_returns_empty(check)
	_test_missing_for_fully_affordable_returns_empty(check)
	_test_missing_for_reports_shortfall_only_for_short_systems(check)
	_test_missing_for_omits_systems_the_node_does_not_cost(check)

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
	_test_validate_rejects_cost_empty(check)
	_test_validate_rejects_cost_unknown_system(check)
	_test_validate_rejects_missing_name_key(check)
	_test_validate_rejects_missing_desc_key(check)
	_test_validate_rejects_duplicate_id(check)
	_test_validate_rejects_infinite_value(check)


func _fresh_save() -> Dictionary:
	return {
		"version": 1,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
		"fragments": {"flesh": 0, "mind": 0, "vision": 0},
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
	save["fragments"] = {"flesh": 999, "mind": 999, "vision": 999}
	var result := tree.can_buy("does_not_exist", save)
	check.call(not result.get("ok", true), "can_buy() rejects an unknown node id")
	check.call(String(result.get("reason", "")) == "unknown_node", "can_buy() reason for unknown id is 'unknown_node'")


func _test_can_buy_rejects_insufficient_fragments(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	var result := tree.can_buy("body_1", save)  # body_1 costs {flesh:6}; fresh save has 0
	check.call(not result.get("ok", true), "can_buy() rejects when a node's fragment cost exceeds what's available")
	check.call(String(result.get("reason", "")) == "insufficient_fragments", "can_buy() reason for insufficient fragments is 'insufficient_fragments'")


func _test_can_buy_rejects_requires_not_met(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 999, "mind": 999, "vision": 999}
	var result := tree.can_buy("body_2", save)
	check.call(not result.get("ok", true), "can_buy() rejects a node whose requires aren't all purchased")
	check.call(String(result.get("reason", "")) == "requires_not_met", "can_buy() reason for unmet requires is 'requires_not_met'")


func _test_can_buy_accepts_when_conditions_met(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 6, "mind": 0, "vision": 0}  # body_1 costs exactly {flesh:6}
	var result := tree.can_buy("body_1", save)
	check.call(result.get("ok", false), "can_buy() accepts a requires-less node with exactly enough fragments")


## body_3 costs {flesh:14, mind:3} — flesh alone being abundant must not
## paper over a genuinely short mind balance.
func _test_can_buy_rejects_when_only_one_of_two_systems_is_short(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"body_1": true, "body_2": true}
	save["fragments"] = {"flesh": 999, "mind": 2, "vision": 0}  # mind short by 1
	var result := tree.can_buy("body_3", save)
	check.call(not result.get("ok", true), "can_buy() rejects body_3 when mind (2 < 3) is short, even though flesh is abundant")
	check.call(String(result.get("reason", "")) == "insufficient_fragments", "the rejection reason is 'insufficient_fragments'")


# ---------------------------------------------------------------------------
# buy() call matrix
# ---------------------------------------------------------------------------

func _test_buy_success_deducts_fragments_and_marks_purchased(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 6, "mind": 0, "vision": 0}

	var result := tree.buy("body_1", save)
	check.call(result.get("ok", false), "buy() succeeds when conditions are met")
	check.call(int((save["fragments"] as Dictionary).get("flesh", -1)) == 0, "buy() deducts the node's flesh cost from fragments (6 - 6 == 0)")
	check.call(bool((save.get("purchased", {}) as Dictionary).get("body_1", false)), "buy() marks the node purchased")


## ★ mutation guard (brief acceptance criterion b): if buy() were changed to
## deduct only the FIRST system in a multi-system cost, body_3's mind cost
## (3) would silently never be charged. body_3 requires body_1/body_2, so
## this seeds both as already purchased.
func _test_buy_deducts_across_every_system_a_multi_system_cost_touches(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"body_1": true, "body_2": true}
	save["fragments"] = {"flesh": 14, "mind": 3, "vision": 0}  # body_3 costs {flesh:14, mind:3}

	var result := tree.buy("body_3", save)
	check.call(result.get("ok", false), "buy() succeeds on body_3 with exactly enough flesh and mind")
	var fragments: Dictionary = save["fragments"]
	check.call(int(fragments.get("flesh", -1)) == 0, "buy() deducts body_3's flesh cost (14 - 14 == 0)")
	check.call(int(fragments.get("mind", -1)) == 0, "buy() ALSO deducts body_3's mind cost (3 - 3 == 0) — not just the first system in its cost dict")


## ★ Removing the purchased[] duplicate check would let this buy a second
## time and double-deduct — see the acceptance criterion "buy 重複購買拒絕".
func _test_buy_duplicate_rejected_no_double_charge(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 6, "mind": 0, "vision": 0}

	var first := tree.buy("body_1", save)
	check.call(first.get("ok", false), "first buy() of body_1 succeeds")

	var second := tree.buy("body_1", save)
	check.call(not second.get("ok", true), "second buy() of the same node is rejected")
	check.call(String(second.get("reason", "")) == "already_purchased", "second buy() reason is 'already_purchased'")
	check.call(int((save["fragments"] as Dictionary).get("flesh", -1)) == 0, "the rejected duplicate buy() does not deduct flesh again (still 0, not negative)")


func _test_buy_failure_leaves_save_unchanged(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 999, "mind": 999, "vision": 999}
	var before := save.duplicate(true)

	var result := tree.buy("body_2", save)  # requires body_1, not purchased
	check.call(not result.get("ok", true), "buy() on a node with unmet requires is rejected")
	check.call(save == before, "a rejected buy() leaves `save` byte-for-byte unchanged")


## ★ mutation guard (brief acceptance criterion b, atomicity half): body_3
## costs {flesh:14, mind:3} — mind is short by 1. A correct buy() must not
## deduct the flesh portion either; every system stays untouched.
func _test_buy_insufficient_fragments_deducts_nothing_from_any_system(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["purchased"] = {"body_1": true, "body_2": true}
	save["fragments"] = {"flesh": 999, "mind": 2, "vision": 0}  # mind short by 1
	var before := save.duplicate(true)

	var result := tree.buy("body_3", save)
	check.call(not result.get("ok", true), "buy() on an unaffordable multi-system node is rejected")
	check.call(save == before, "a rejected buy() deducts NOTHING from any system, including the systems that WERE sufficient (flesh)")


# ---------------------------------------------------------------------------
# missing_for() — UI shortfall seam
# ---------------------------------------------------------------------------

func _test_missing_for_unknown_node_returns_empty(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	var missing := tree.missing_for("does_not_exist", save)
	check.call(missing.is_empty(), "missing_for() on an unknown node id returns {} rather than erroring")


func _test_missing_for_fully_affordable_returns_empty(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 6, "mind": 0, "vision": 0}
	var missing := tree.missing_for("body_1", save)
	check.call(missing.is_empty(), "missing_for() on a fully affordable node (exact balance) returns {}")


## body_3 costs {flesh:14, mind:3}; save has flesh:10 (short by 4), mind:5
## (sufficient) — only flesh should appear in the shortfall.
func _test_missing_for_reports_shortfall_only_for_short_systems(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 10, "mind": 5, "vision": 0}
	var missing := tree.missing_for("body_3", save)
	check.call(int(missing.get("flesh", -1)) == 4, "missing_for() reports flesh short by 4 (14 - 10) (got %s)" % str(missing))
	check.call(not missing.has("mind"), "missing_for() omits mind — save already has enough (5 >= 3) (got %s)" % str(missing))


## body_3's cost dict has no 'vision' key at all — vision must never appear
## in the shortfall regardless of how little (even 0) the save holds.
func _test_missing_for_omits_systems_the_node_does_not_cost(check: Callable) -> void:
	var tree := MemoryTree.new()
	var save := _fresh_save()
	save["fragments"] = {"flesh": 0, "mind": 0, "vision": 0}
	var missing := tree.missing_for("body_3", save)
	check.call(not missing.has("vision"), "missing_for() never reports a system the node's cost doesn't touch (body_3 has no 'vision' entry) (got %s)" % str(missing))
	check.call(int(missing.get("flesh", -1)) == 14 and int(missing.get("mind", -1)) == 3, "missing_for() still reports the two systems body_3 DOES cost, in full, against a zero balance (got %s)" % str(missing))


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
		"cost": {"flesh": 5},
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
		"cost": {"flesh": 5},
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
		"cost": {"flesh": 5},
		"requires": ["fixture_cycle_b"],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._nodes["fixture_cycle_b"] = {
		"id": "fixture_cycle_b",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": {"flesh": 5},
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
		"cost": {"flesh": 0},
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_zero")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cost.flesh must be an integer > 0") != -1:
			found = true
	check.call(found, "validate() flags a node with cost.flesh == 0")

	tree.reload()


func _test_validate_rejects_cost_negative(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cost_negative"] = {
		"id": "fixture_cost_negative",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": {"flesh": -5},
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_negative")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cost.flesh must be an integer > 0") != -1:
			found = true
	check.call(found, "validate() flags a node with a negative cost.flesh")

	tree.reload()


## A cost of {} (no fragment system at all) is invalid — every node must
## cost something.
func _test_validate_rejects_cost_empty(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cost_empty"] = {
		"id": "fixture_cost_empty",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": {},
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_empty")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("cost must specify at least one fragment system") != -1:
			found = true
	check.call(found, "validate() flags a node with an empty cost dictionary")

	tree.reload()


func _test_validate_rejects_cost_unknown_system(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_cost_unknown_system"] = {
		"id": "fixture_cost_unknown_system",
		"name_key": "skill_tree.body_1.name",
		"desc_key": "skill_tree.body_1.desc",
		"cost": {"soul": 5},
		"requires": [],
		"effect": {"op": "max_hp", "value": 1},
	}
	tree._node_order.append("fixture_cost_unknown_system")

	var errors := tree.validate()
	var found := false
	for e in errors:
		if String(e).find("unknown fragment system 'soul'") != -1:
			found = true
	check.call(found, "validate() flags a cost keyed by an unrecognized fragment system")

	tree.reload()


func _test_validate_rejects_missing_name_key(check: Callable) -> void:
	var tree := MemoryTree.new()
	tree.validate()
	tree._nodes["fixture_no_name_key"] = {
		"id": "fixture_no_name_key",
		"desc_key": "skill_tree.body_1.desc",
		"cost": {"flesh": 5},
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
		"cost": {"flesh": 5},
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
		{"id": "dup", "name_key": "skill_tree.body_1.name", "desc_key": "skill_tree.body_1.desc", "cost": {"flesh": 5}, "requires": [], "effect": {"op": "max_hp", "value": 1}},
		{"id": "dup", "name_key": "skill_tree.body_1.name", "desc_key": "skill_tree.body_1.desc", "cost": {"flesh": 5}, "requires": [], "effect": {"op": "max_hp", "value": 1}},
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
		"cost": {"flesh": 5},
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
