extends RefCounted
## Unit tests for src/meta/memory_points.gd's fragments_for_run() (fragment
## economy, ADR 0009), run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).

const MemoryPoints := preload("res://src/meta/memory_points.gd")


func run(check: Callable) -> void:
	_test_no_encounters_no_ending_all_zero(check)
	_test_depth_share_splits_evenly_across_all_three_systems(check)
	_test_depth_share_floors_the_division(check)
	_test_death_ending_bonus_goes_to_flesh(check)
	_test_calm_ending_bonus_goes_to_mind(check)
	_test_madness_ending_bonus_goes_to_vision(check)
	_test_unknown_ending_grants_no_bonus(check)
	_test_empty_ending_grants_no_bonus(check)
	_test_negative_encounter_count_clamps_to_zero(check)
	_test_bonus_stacks_on_top_of_depth_share(check)


func _test_no_encounters_no_ending_all_zero(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(0, "")
	check.call(int(fragments.get("flesh", -1)) == 0 and int(fragments.get("mind", -1)) == 0 and int(fragments.get("vision", -1)) == 0, "fragments_for_run(0, '') grants nothing in any system (got %s)" % str(fragments))


func _test_depth_share_splits_evenly_across_all_three_systems(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(9, "")
	check.call(int(fragments.get("flesh", -1)) == 3 and int(fragments.get("mind", -1)) == 3 and int(fragments.get("vision", -1)) == 3, "fragments_for_run(9, '') splits floor(9/3)=3 evenly across flesh/mind/vision with no ending bonus (got %s)" % str(fragments))


func _test_depth_share_floors_the_division(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(8, "")
	check.call(int(fragments.get("flesh", -1)) == 2 and int(fragments.get("mind", -1)) == 2 and int(fragments.get("vision", -1)) == 2, "fragments_for_run(8, '') floors floor(8/3)=2 per system, not rounding up (got %s)" % str(fragments))


func _test_death_ending_bonus_goes_to_flesh(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(0, "ending_death")
	check.call(int(fragments.get("flesh", -1)) == 4 and int(fragments.get("mind", -1)) == 0 and int(fragments.get("vision", -1)) == 0, "ending_death grants a +4 bonus to flesh only (got %s)" % str(fragments))


func _test_calm_ending_bonus_goes_to_mind(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(0, "ending_calm")
	check.call(int(fragments.get("flesh", -1)) == 0 and int(fragments.get("mind", -1)) == 4 and int(fragments.get("vision", -1)) == 0, "ending_calm grants a +4 bonus to mind only (got %s)" % str(fragments))


func _test_madness_ending_bonus_goes_to_vision(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(0, "ending_madness")
	check.call(int(fragments.get("flesh", -1)) == 0 and int(fragments.get("mind", -1)) == 0 and int(fragments.get("vision", -1)) == 4, "ending_madness grants a +4 bonus to vision only (got %s)" % str(fragments))


func _test_unknown_ending_grants_no_bonus(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(6, "ending_does_not_exist")
	check.call(int(fragments.get("flesh", -1)) == 2 and int(fragments.get("mind", -1)) == 2 and int(fragments.get("vision", -1)) == 2, "an unrecognized ending id grants only the depth share, no bonus to any system (got %s)" % str(fragments))


func _test_empty_ending_grants_no_bonus(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(6, "")
	check.call(int(fragments.get("flesh", -1)) == 2 and int(fragments.get("mind", -1)) == 2 and int(fragments.get("vision", -1)) == 2, "an empty ending_id grants only the depth share, no bonus to any system (got %s)" % str(fragments))


func _test_negative_encounter_count_clamps_to_zero(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(-5, "")
	check.call(int(fragments.get("flesh", -1)) == 0 and int(fragments.get("mind", -1)) == 0 and int(fragments.get("vision", -1)) == 0, "a negative encounter_count clamps every system's depth share to 0 instead of going negative (got %s)" % str(fragments))


func _test_bonus_stacks_on_top_of_depth_share(check: Callable) -> void:
	var fragments := MemoryPoints.fragments_for_run(12, "ending_madness")
	check.call(int(fragments.get("flesh", -1)) == 4 and int(fragments.get("mind", -1)) == 4 and int(fragments.get("vision", -1)) == 8, "fragments_for_run(12, 'ending_madness') gives every system floor(12/3)=4, plus vision's own +4 ending bonus on top (4+4=8) (got %s)" % str(fragments))
