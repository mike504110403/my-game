extends RefCounted
## Unit tests for src/meta/heirloom_vault.gd, run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).
##
## Shape/content tests run against the real res://data/heirlooms.json
## (3-item placeholder set: pallid_mask / grave_frost / spiral_sigil — see
## .claude/briefs/p2a-meta-core.md). Schema-error cases use the same
## fixture-injection technique as EventDB's / MemoryTree's tests.

const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")


func run(check: Callable) -> void:
	_test_validate_real_data_passes(check)
	_test_item_count_is_3(check)
	_test_validate_data_and_translations_split_both_pass_on_real_data(check)
	_test_validate_data_source_never_references_translation_check(check)

	_test_get_item_returns_known_item(check)
	_test_get_item_unknown_returns_empty(check)
	_test_get_item_returns_independent_copy(check)
	_test_all_items_composition(check)
	_test_all_items_returns_independent_copies(check)

	_test_grant_for_ending_grants_matching_unheld_items(check)
	_test_grant_for_ending_does_not_regrant_on_repeat(check)
	_test_grant_for_ending_ignores_nonmatching_ending(check)

	_test_can_equip_rejects_unknown_heirloom(check)
	_test_can_equip_rejects_not_owned(check)
	_test_can_equip_rejects_already_equipped(check)
	_test_can_equip_rejects_no_free_slots(check)
	_test_equip_success_adds_to_equipped(check)
	_test_unequip_removes_from_equipped(check)
	_test_unequip_rejects_not_equipped(check)

	_test_aggregate_equipped_sums_max_hp(check)
	_test_aggregate_equipped_sums_max_san(check)
	_test_aggregate_equipped_multi_effect_heirloom(check)
	_test_aggregate_equipped_ignores_unequipped(check)

	_test_validate_rejects_effect_op_outside_whitelist(check)
	_test_validate_rejects_start_item_missing_item_key(check)
	_test_validate_rejects_effect_value_non_integer(check)
	_test_validate_rejects_source_ending_bad_format(check)
	_test_validate_rejects_bare_legacy_death_source_ending(check)
	_test_validate_rejects_missing_name_key(check)
	_test_validate_rejects_missing_desc_key(check)
	_test_validate_rejects_infinite_effect_value(check)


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
	var vault := HeirloomVault.new()
	var errors := vault.validate()
	if not errors.is_empty():
		for e in errors:
			print("  HeirloomVault.validate() error: %s" % e)
	check.call(errors.is_empty(), "HeirloomVault.validate() returns no errors against real heirlooms.json")


func _test_item_count_is_3(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()  # forces _load()
	check.call(vault._item_order.size() == 3, "heirlooms.json defines exactly 3 items (got %d)" % vault._item_order.size())


## Regression guard for the P2b three-way start-gate work (main decision:
## "方案 A" — mirror EventDB's validate_data()/validate_translations() split
## exactly). See meta_memory_tree_tests.gd's matching test for the full
## rationale (this module's split was added at the same time, for the same
## reason) — the real teeth are the source-text guard below plus the live
## export_smoke mutation drill (see the P2b completion report).
func _test_validate_data_and_translations_split_both_pass_on_real_data(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var data_errors: Array = vault.validate_data()
	check.call(data_errors.is_empty(), "validate_data() returns no errors against real heirlooms.json (got: %s)" % str(data_errors))

	var translation_errors: Array = vault.validate_translations()
	check.call(translation_errors.is_empty(), "validate_translations() returns no errors against real heirlooms.json/strings.csv (got: %s)" % str(translation_errors))

	var combined: Array = vault.validate()
	check.call(combined.size() == data_errors.size() + translation_errors.size(), "validate() is exactly the union of validate_data() and validate_translations()")


## Same technique as meta_memory_tree_tests.gd's matching guard (itself
## borrowed from meta_save_store_tests.gd's remove(_path) guard) — reads
## heirloom_vault.gd's own source text so a regression that re-adds a
## TranslationCheck call inside validate_data() is caught independent of
## what real data happens to produce at runtime.
func _extract_function_body(source: String, func_signature: String) -> String:
	var start := source.find(func_signature)
	if start == -1:
		return ""
	var next := source.find("\nfunc ", start + func_signature.length())
	if next == -1:
		return source.substr(start)
	return source.substr(start, next - start)


func _test_validate_data_source_never_references_translation_check(check: Callable) -> void:
	var source := FileAccess.get_file_as_string("res://src/meta/heirloom_vault.gd")
	check.call(source != "", "loaded heirloom_vault.gd's own source text for the independent-of-runtime guard below")

	var body := _extract_function_body(source, "func validate_data() -> Array:")
	check.call(body != "", "located validate_data()'s function body within heirloom_vault.gd's source")
	check.call(body.find("TranslationCheck") == -1, "validate_data()'s source text never references TranslationCheck — it must stay schema-only and safe against an exported build")


# ---------------------------------------------------------------------------
# get_item() / all_items() (P2b UI seam)
# ---------------------------------------------------------------------------

func _test_get_item_returns_known_item(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var item := vault.get_item("pallid_mask")
	check.call(not item.is_empty(), "get_item('pallid_mask') returns non-empty dict")
	check.call(String(item.get("name_key", "")) == "heirloom.pallid_mask.name", "get_item() returns the real name_key")


func _test_get_item_unknown_returns_empty(check: Callable) -> void:
	var vault := HeirloomVault.new()
	check.call(vault.get_item("does_not_exist").is_empty(), "get_item('does_not_exist') returns empty dict")


func _test_get_item_returns_independent_copy(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var item := vault.get_item("pallid_mask")
	item["name_key"] = "polluted"
	var refetched := vault.get_item("pallid_mask")
	check.call(String(refetched.get("name_key", "")) != "polluted", "mutating a get_item() result does not affect the next get_item() call")


func _test_all_items_composition(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var items := vault.all_items()
	check.call(items.size() == 3, "all_items().size() == 3 (got %d)" % items.size())
	var ids: Array = []
	for item in items:
		ids.append(String(item.get("id", "")))
	check.call(ids.has("pallid_mask") and ids.has("grave_frost") and ids.has("spiral_sigil"), "all_items() includes every real heirloom id")


func _test_all_items_returns_independent_copies(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var items := vault.all_items()
	if items.size() > 0:
		items[0]["id"] = "polluted"
	var items_again := vault.all_items()
	var polluted := false
	for item in items_again:
		if String(item.get("id", "")) == "polluted":
			polluted = true
	check.call(not polluted, "mutating an all_items() result does not affect the next all_items() call")


# ---------------------------------------------------------------------------
# grant_for_ending()
# ---------------------------------------------------------------------------

func _test_grant_for_ending_grants_matching_unheld_items(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	var granted := vault.grant_for_ending("ending_calm", save)
	check.call(granted == ["pallid_mask"], "grant_for_ending('ending_calm') grants exactly ['pallid_mask']")
	check.call((save.get("heirlooms", []) as Array).has("pallid_mask"), "grant_for_ending() records the grant in save.heirlooms")


func _test_grant_for_ending_does_not_regrant_on_repeat(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	vault.grant_for_ending("ending_calm", save)
	var second := vault.grant_for_ending("ending_calm", save)
	check.call(second.is_empty(), "reaching the same ending again grants nothing new (no duplicate)")
	check.call((save.get("heirlooms", []) as Array).count("pallid_mask") == 1, "save.heirlooms holds pallid_mask exactly once after two grants for the same ending")


func _test_grant_for_ending_ignores_nonmatching_ending(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	var granted := vault.grant_for_ending("ending_nonexistent", save)
	check.call(granted.is_empty(), "grant_for_ending() with a non-matching ending id grants nothing")


# ---------------------------------------------------------------------------
# can_equip() / equip() / unequip() call matrix
# ---------------------------------------------------------------------------

func _test_can_equip_rejects_unknown_heirloom(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	var result := vault.can_equip("does_not_exist", save, 2)
	check.call(not result.get("ok", true), "can_equip() rejects an unknown heirloom id")
	check.call(String(result.get("reason", "")) == "unknown_heirloom", "can_equip() reason for unknown id is 'unknown_heirloom'")


func _test_can_equip_rejects_not_owned(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	var result := vault.can_equip("pallid_mask", save, 2)
	check.call(not result.get("ok", true), "can_equip() rejects a heirloom not held")
	check.call(String(result.get("reason", "")) == "not_owned", "can_equip() reason for unowned heirloom is 'not_owned'")


func _test_can_equip_rejects_already_equipped(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["heirlooms"] = ["pallid_mask"]
	save["equipped"] = ["pallid_mask"]
	var result := vault.can_equip("pallid_mask", save, 2)
	check.call(not result.get("ok", true), "can_equip() rejects a heirloom already equipped")
	check.call(String(result.get("reason", "")) == "already_equipped", "can_equip() reason for duplicate equip is 'already_equipped'")


func _test_can_equip_rejects_no_free_slots(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["heirlooms"] = ["pallid_mask", "grave_frost"]
	save["equipped"] = ["grave_frost"]
	var result := vault.can_equip("pallid_mask", save, 1)
	check.call(not result.get("ok", true), "can_equip() rejects when equipped.size() >= slots")
	check.call(String(result.get("reason", "")) == "no_free_slots", "can_equip() reason for a full loadout is 'no_free_slots'")


func _test_equip_success_adds_to_equipped(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["heirlooms"] = ["pallid_mask"]
	var result := vault.equip("pallid_mask", save, 2)
	check.call(result.get("ok", false), "equip() succeeds for an owned, unequipped heirloom with a free slot")
	check.call((save.get("equipped", []) as Array).has("pallid_mask"), "equip() adds the heirloom to save.equipped")


func _test_unequip_removes_from_equipped(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["heirlooms"] = ["pallid_mask"]
	save["equipped"] = ["pallid_mask"]
	var result := vault.unequip("pallid_mask", save)
	check.call(result.get("ok", false), "unequip() succeeds for a currently-equipped heirloom")
	check.call(not (save.get("equipped", []) as Array).has("pallid_mask"), "unequip() removes the heirloom from save.equipped")


func _test_unequip_rejects_not_equipped(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	var result := vault.unequip("pallid_mask", save)
	check.call(not result.get("ok", true), "unequip() rejects a heirloom that isn't currently equipped")
	check.call(String(result.get("reason", "")) == "not_equipped", "unequip() reason is 'not_equipped'")


# ---------------------------------------------------------------------------
# aggregate_equipped()
# ---------------------------------------------------------------------------

func _test_aggregate_equipped_sums_max_hp(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["equipped"] = ["grave_frost"]
	var agg := vault.aggregate_equipped(save)
	check.call(int(agg.get("max_hp_bonus", -1)) == 5, "aggregate_equipped sums grave_frost's max_hp +5")


func _test_aggregate_equipped_sums_max_san(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["equipped"] = ["pallid_mask"]
	var agg := vault.aggregate_equipped(save)
	check.call(int(agg.get("max_san_bonus", -1)) == 5, "aggregate_equipped sums pallid_mask's max_san +5")


func _test_aggregate_equipped_multi_effect_heirloom(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["equipped"] = ["spiral_sigil"]
	var agg := vault.aggregate_equipped(save)
	check.call(int(agg.get("start_san_bonus", 0)) == -5, "aggregate_equipped applies spiral_sigil's start_san_bonus -5")
	check.call((agg.get("start_items", []) as Array) == ["whisper_shard"], "aggregate_equipped applies spiral_sigil's bundled start_item 'whisper_shard' (multi-effect heirloom)")


func _test_aggregate_equipped_ignores_unequipped(check: Callable) -> void:
	var vault := HeirloomVault.new()
	var save := _fresh_save()
	save["heirlooms"] = ["pallid_mask", "grave_frost"]
	save["equipped"] = []
	var agg := vault.aggregate_equipped(save)
	check.call(int(agg.get("max_hp_bonus", -1)) == 0 and int(agg.get("max_san_bonus", -1)) == 0, "aggregate_equipped ignores held-but-unequipped heirlooms")


# ---------------------------------------------------------------------------
# validate() schema-error fixtures
# ---------------------------------------------------------------------------

func _test_validate_rejects_effect_op_outside_whitelist(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()  # force _load()
	vault._items["fixture_bad_op"] = {
		"id": "fixture_bad_op",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "ending_calm",
		"effects": [{"op": "bogus_op", "value": 1}],
	}
	vault._item_order.append("fixture_bad_op")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("bogus_op") != -1:
			found = true
	check.call(found, "validate() flags an effects[].op outside the whitelist")

	vault.reload()


func _test_validate_rejects_start_item_missing_item_key(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_bad_start_item"] = {
		"id": "fixture_bad_start_item",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "ending_calm",
		"effects": [{"op": "start_item"}],
	}
	vault._item_order.append("fixture_bad_start_item")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("start_item") != -1:
			found = true
	check.call(found, "validate() flags a start_item effect missing its 'item' key")

	vault.reload()


func _test_validate_rejects_effect_value_non_integer(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_bad_value"] = {
		"id": "fixture_bad_value",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "ending_calm",
		"effects": [{"op": "max_hp", "value": "five"}],
	}
	vault._item_order.append("fixture_bad_value")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("value must be an integer") != -1:
			found = true
	check.call(found, "validate() flags a non-integer effect value")

	vault.reload()


func _test_validate_rejects_source_ending_bad_format(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_bad_source"] = {
		"id": "fixture_bad_source",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "not_an_ending_id",
		"effects": [{"op": "max_hp", "value": 1}],
	}
	vault._item_order.append("fixture_bad_source")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("does not look like an ending id") != -1:
			found = true
	check.call(found, "validate() flags a source_ending that doesn't look like a real ending id")

	vault.reload()


## Regression guard for P2b debt item #2: heirloom_vault.gd used to carry an
## escape hatch (`source != "death"`) tolerating the pre-rename bare "death"
## ending id alongside the "ending_*" whitelist. Now that endings.json's
## death ending is itself renamed to "ending_death", that escape hatch is
## gone and validate() must flag a bare "death" source_ending like any other
## non-"ending_*" string — this is exactly the mutation the deleted escape
## hatch used to let slip through silently.
func _test_validate_rejects_bare_legacy_death_source_ending(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_legacy_death_source"] = {
		"id": "fixture_legacy_death_source",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "death",
		"effects": [{"op": "max_hp", "value": 1}],
	}
	vault._item_order.append("fixture_legacy_death_source")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("fixture_legacy_death_source") != -1 and String(e).find("does not look like an ending id") != -1:
			found = true
	check.call(found, "validate() flags the pre-rename bare 'death' source_ending now that the escape hatch is removed (expected 'ending_*')")

	vault.reload()


func _test_validate_rejects_missing_name_key(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_no_name_key"] = {
		"id": "fixture_no_name_key",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "ending_calm",
		"effects": [{"op": "max_hp", "value": 1}],
	}
	vault._item_order.append("fixture_no_name_key")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("fixture_no_name_key") != -1 and String(e).find("missing name_key") != -1:
			found = true
	check.call(found, "validate() flags a heirloom missing name_key")

	vault.reload()


func _test_validate_rejects_missing_desc_key(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_no_desc_key"] = {
		"id": "fixture_no_desc_key",
		"name_key": "heirloom.pallid_mask.name",
		"source_ending": "ending_calm",
		"effects": [{"op": "max_hp", "value": 1}],
	}
	vault._item_order.append("fixture_no_desc_key")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("fixture_no_desc_key") != -1 and String(e).find("missing desc_key") != -1:
			found = true
	check.call(found, "validate() flags a heirloom missing desc_key")

	vault.reload()


func _test_validate_rejects_infinite_effect_value(check: Callable) -> void:
	var vault := HeirloomVault.new()
	vault.validate()
	vault._items["fixture_infinite_value"] = {
		"id": "fixture_infinite_value",
		"name_key": "heirloom.pallid_mask.name",
		"desc_key": "heirloom.pallid_mask.desc",
		"source_ending": "ending_calm",
		"effects": [{"op": "max_hp", "value": 1.0 / 0.0}],
	}
	vault._item_order.append("fixture_infinite_value")

	var errors := vault.validate()
	var found := false
	for e in errors:
		if String(e).find("value must be an integer") != -1:
			found = true
	check.call(found, "validate() flags an effects[].value of inf (is_finite() guard)")

	vault.reload()
