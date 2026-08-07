extends RefCounted
## Unit tests for src/meta/run_settlement.gd (RunSettlement), run from
## tests/run_tests.gd.
##
## Runs against the real res://data/endings.json ('ending_calm' tone=good,
## 'ending_death'/'ending_madness' tone=bad) and res://data/heirlooms.json
## (pallid_mask <- ending_calm, grave_frost <- ending_death, spiral_sigil <-
## ending_madness) via the live EventDB autoload for HeirloomVault's own
## grant lookup — no fixture stands in for either, matching this codebase's
## "資料驅動" convention (see event_db.gd tests' header note). Fragment
## amounts (ADR 0009) no longer depend on EventDB at all — see
## MemoryPoints.fragments_for_run()'s own doc comment — so only the
## heirloom-grant assertions below still exercise real data/heirlooms.json.

const RunSettlement := preload("res://src/meta/run_settlement.gd")


func run(check: Callable) -> void:
	_test_settle_good_ending_awards_fragments_and_heirloom(check)
	_test_settle_bad_ending_awards_its_own_bonus_system(check)
	_test_settle_repeat_ending_does_not_regrant_heirloom(check)
	_test_settle_increments_runs_completed_each_call(check)
	_test_settle_unknown_ending_degrades_gracefully(check)
	_test_settle_adds_to_existing_fragment_balance(check)
	_test_settle_never_calls_save_store(check)


func _fresh_save() -> Dictionary:
	return {
		"version": 1,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
		"fragments": {"flesh": 0, "mind": 0, "vision": 0},
	}


## ★ fragments_for_run(5, "ending_calm") == depth floor(5/3)=1 per system,
## plus ending_calm's own +4 bonus to mind == {flesh:1, mind:5, vision:1} —
## see meta_memory_points_tests.gd for the formula's own unit coverage;
## this proves settle() actually wires it up and adds it onto save.fragments,
## and that HeirloomVault.grant_for_ending() still fires off the real
## ending id independent of the fragment-economy rewrite.
func _test_settle_good_ending_awards_fragments_and_heirloom(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(5, "ending_calm", save)

	var earned: Dictionary = result.get("fragments_earned", {})
	check.call(int(earned.get("flesh", -1)) == 1 and int(earned.get("mind", -1)) == 5 and int(earned.get("vision", -1)) == 1, "settle() on ending_calm with encounter_count=5 earns {flesh:1, mind:5, vision:1} (got %s)" % str(earned))

	var fragments: Dictionary = save["fragments"]
	check.call(int(fragments.get("flesh", -1)) == 1 and int(fragments.get("mind", -1)) == 5 and int(fragments.get("vision", -1)) == 1, "settle() adds the earned fragments into save.fragments (got %s)" % str(fragments))
	check.call((result.get("new_heirlooms", []) as Array) == ["pallid_mask"], "settle() reports 'pallid_mask' as newly granted for 'ending_calm'")
	check.call((save.get("heirlooms", []) as Array).has("pallid_mask"), "settle() records the grant into save.heirlooms")


func _test_settle_bad_ending_awards_its_own_bonus_system(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(3, "ending_death", save)

	var earned: Dictionary = result.get("fragments_earned", {})
	check.call(int(earned.get("flesh", -1)) == 5 and int(earned.get("mind", -1)) == 1 and int(earned.get("vision", -1)) == 1, "settle() on ending_death with encounter_count=3 earns {flesh:5, mind:1, vision:1} (depth floor(3/3)=1 each, +4 flesh bonus) (got %s)" % str(earned))
	check.call((result.get("new_heirlooms", []) as Array) == ["grave_frost"], "settle() grants 'grave_frost' for 'ending_death'")


func _test_settle_repeat_ending_does_not_regrant_heirloom(check: Callable) -> void:
	var save := _fresh_save()
	RunSettlement.settle(5, "ending_calm", save)
	var second := RunSettlement.settle(5, "ending_calm", save)

	check.call((second.get("new_heirlooms", []) as Array).is_empty(), "a second settle() at the same ending grants no new heirlooms (already held)")
	check.call((save.get("heirlooms", []) as Array).count("pallid_mask") == 1, "save.heirlooms holds 'pallid_mask' exactly once after two settlements at the same ending")
	var fragments: Dictionary = save["fragments"]
	check.call(int(fragments.get("mind", -1)) == 10, "fragments still accrue on the repeat settlement even though the heirloom doesn't regrant (5 + 5 == 10 mind)")


func _test_settle_increments_runs_completed_each_call(check: Callable) -> void:
	var save := _fresh_save()
	RunSettlement.settle(1, "ending_madness", save)
	check.call(int(save.get("runs_completed", -1)) == 1, "settle() increments runs_completed from 0 to 1")
	RunSettlement.settle(1, "ending_madness", save)
	check.call(int(save.get("runs_completed", -1)) == 2, "a second settle() increments runs_completed again, to 2")


## An unknown ending id (shouldn't happen against real validated data, but
## settle() must not crash on it) grants no ending bonus to any system (see
## MemoryPoints.fragments_for_run()'s own doc comment) and grants no
## heirlooms since nothing's source_ending matches it — but still runs the
## depth-share calculation and increments runs_completed.
func _test_settle_unknown_ending_degrades_gracefully(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(2, "ending_does_not_exist", save)

	var earned: Dictionary = result.get("fragments_earned", {})
	check.call(int(earned.get("flesh", -1)) == 0 and int(earned.get("mind", -1)) == 0 and int(earned.get("vision", -1)) == 0, "settle() on an unknown ending id earns only the depth share, floor(2/3)=0 for every system, no bonus (got %s)" % str(earned))
	check.call((result.get("new_heirlooms", []) as Array).is_empty(), "settle() on an unknown ending id grants no heirlooms")
	check.call(int(save.get("runs_completed", -1)) == 1, "settle() still increments runs_completed even for an unknown ending id")


func _test_settle_adds_to_existing_fragment_balance(check: Callable) -> void:
	var save := _fresh_save()
	save["fragments"] = {"flesh": 40, "mind": 0, "vision": 0}
	RunSettlement.settle(0, "ending_madness", save)  # earns {flesh:0, mind:0, vision:4}

	var fragments: Dictionary = save["fragments"]
	check.call(int(fragments.get("flesh", -1)) == 40, "settle() adds onto a pre-existing fragment balance rather than overwriting it (flesh untouched at 40, since this run earned 0 flesh)")
	check.call(int(fragments.get("vision", -1)) == 4, "settle() adds the newly earned vision fragments (0 + 4 == 4)")


## ★ settle()'s class header documents "never touches SaveStore itself —
## the caller writes it". Reading the source text directly (independent of
## runtime behavior, same principle as save_store.gd's own
## remove(_path)-absence guard in meta_save_store_tests.gd) catches a
## regression that adds a SaveStore.save() call inside settle() itself,
## which would double-write whenever a caller (correctly, per the
## documented contract) also saves after calling settle().
func _test_settle_never_calls_save_store(check: Callable) -> void:
	var source := FileAccess.get_file_as_string("res://src/meta/run_settlement.gd")
	check.call(source != "", "loaded run_settlement.gd's own source text for the independent-of-runtime guard below")

	# Strips comment-only lines first — the class header's doc comment
	# legitimately mentions "SaveStore" in prose (explaining the contract
	# this test guards); only actual code lines matter here.
	var code_only := ""
	for line in source.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		code_only += line + "\n"
	check.call(code_only.find("SaveStore") == -1, "run_settlement.gd's CODE (comments excluded) never references SaveStore — persistence is exclusively the caller's job")
