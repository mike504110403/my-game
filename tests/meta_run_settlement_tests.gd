extends RefCounted
## Unit tests for src/meta/run_settlement.gd (RunSettlement), run from
## tests/run_tests.gd.
##
## Runs against the real res://data/endings.json ('ending_calm' tone=good,
## 'ending_death'/'ending_madness' tone=bad) and res://data/heirlooms.json
## (pallid_mask <- ending_calm, grave_frost <- ending_death, spiral_sigil <-
## ending_madness) via the live EventDB autoload — no fixture stands in for
## either, matching this codebase's "資料驅動" convention (see event_db.gd
## tests' header note).

const RunSettlement := preload("res://src/meta/run_settlement.gd")


func run(check: Callable) -> void:
	_test_settle_good_ending_awards_points_and_heirloom(check)
	_test_settle_bad_ending_no_good_bonus(check)
	_test_settle_repeat_ending_does_not_regrant_heirloom(check)
	_test_settle_increments_runs_completed_each_call(check)
	_test_settle_unknown_ending_degrades_gracefully(check)
	_test_settle_adds_to_existing_memory_points(check)
	_test_settle_never_calls_save_store(check)


func _fresh_save() -> Dictionary:
	return {
		"version": 1,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
	}


## ★ points_for_run(5, "ending_calm", "good") == 5 (depth) + 5 (ended) + 5
## (good tone) == 15 — see meta_memory_points_tests.gd for the formula's own
## unit coverage; this proves settle() actually wires it up against a real
## ending's tone rather than reimplementing/hardcoding the bonus itself.
func _test_settle_good_ending_awards_points_and_heirloom(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(5, "ending_calm", save)

	check.call(int(result.get("points_earned", -1)) == 15, "settle() on a good-tone ending with encounter_count=5 awards 15 points (5+5+5)")
	check.call(int(save.get("memory_points", -1)) == 15, "settle() adds the earned points into save.memory_points")
	check.call((result.get("new_heirlooms", []) as Array) == ["pallid_mask"], "settle() reports 'pallid_mask' as newly granted for 'ending_calm'")
	check.call((save.get("heirlooms", []) as Array).has("pallid_mask"), "settle() records the grant into save.heirlooms")


func _test_settle_bad_ending_no_good_bonus(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(3, "ending_death", save)

	check.call(int(result.get("points_earned", -1)) == 8, "settle() on a bad-tone ending with encounter_count=3 awards 8 points (3+5, no good-tone bonus)")
	check.call((result.get("new_heirlooms", []) as Array) == ["grave_frost"], "settle() grants 'grave_frost' for 'ending_death'")


func _test_settle_repeat_ending_does_not_regrant_heirloom(check: Callable) -> void:
	var save := _fresh_save()
	RunSettlement.settle(5, "ending_calm", save)
	var second := RunSettlement.settle(5, "ending_calm", save)

	check.call((second.get("new_heirlooms", []) as Array).is_empty(), "a second settle() at the same ending grants no new heirlooms (already held)")
	check.call((save.get("heirlooms", []) as Array).count("pallid_mask") == 1, "save.heirlooms holds 'pallid_mask' exactly once after two settlements at the same ending")
	check.call(int(save.get("memory_points", -1)) == 30, "points still accrue on the repeat settlement even though the heirloom doesn't regrant (15 + 15 == 30)")


func _test_settle_increments_runs_completed_each_call(check: Callable) -> void:
	var save := _fresh_save()
	RunSettlement.settle(1, "ending_madness", save)
	check.call(int(save.get("runs_completed", -1)) == 1, "settle() increments runs_completed from 0 to 1")
	RunSettlement.settle(1, "ending_madness", save)
	check.call(int(save.get("runs_completed", -1)) == 2, "a second settle() increments runs_completed again, to 2")


## An unknown ending id (shouldn't happen against real validated data, but
## settle() must not crash on it) has no tone -> no 'good' bonus, and grants
## no heirlooms since nothing's source_ending matches it. The "ended at all"
## +5 bonus still applies since MemoryPoints.points_for_run() only checks
## ending_id != "", not that it resolves to real data.
func _test_settle_unknown_ending_degrades_gracefully(check: Callable) -> void:
	var save := _fresh_save()
	var result := RunSettlement.settle(2, "ending_does_not_exist", save)

	check.call(int(result.get("points_earned", -1)) == 7, "settle() on an unknown ending id still awards the depth+ended bonus (2+5==7), no good-tone bonus")
	check.call((result.get("new_heirlooms", []) as Array).is_empty(), "settle() on an unknown ending id grants no heirlooms")
	check.call(int(save.get("runs_completed", -1)) == 1, "settle() still increments runs_completed even for an unknown ending id")


func _test_settle_adds_to_existing_memory_points(check: Callable) -> void:
	var save := _fresh_save()
	save["memory_points"] = 40
	RunSettlement.settle(0, "ending_madness", save)
	check.call(int(save.get("memory_points", -1)) == 45, "settle() adds onto a pre-existing memory_points balance rather than overwriting it (40 + 5 == 45)")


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
