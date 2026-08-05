extends RefCounted
## Unit tests for src/meta/memory_points.gd, run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).

const MemoryPoints := preload("res://src/meta/memory_points.gd")


func run(check: Callable) -> void:
	_test_encounter_count_component(check)
	_test_ending_reached_bonus_component(check)
	_test_good_tone_bonus_component(check)
	_test_all_components_stack(check)
	_test_negative_encounter_count_clamps_to_zero(check)
	_test_tone_bonus_is_independent_of_ended_bonus(check)
	_test_non_good_tone_grants_no_tone_bonus(check)


func _test_encounter_count_component(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(7, "", "")
	check.call(points == 7, "points_for_run() with no ending counts encounter_count alone (got %d)" % points)


func _test_ending_reached_bonus_component(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(0, "ending_calm", "")
	check.call(points == 5, "points_for_run() adds +5 for reaching a (non-'good') ending (got %d)" % points)


func _test_good_tone_bonus_component(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(0, "ending_calm", "good")
	check.call(points == 10, "points_for_run() adds +5 (ended) +5 (good tone) == 10 for a good ending (got %d)" % points)


func _test_all_components_stack(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(12, "ending_calm", "good")
	check.call(points == 22, "points_for_run() sums all three components (12 + 5 + 5 == 22, got %d)" % points)


func _test_negative_encounter_count_clamps_to_zero(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(-5, "", "")
	check.call(points == 0, "points_for_run() clamps a negative encounter_count to 0 instead of going negative (got %d)" % points)


## The brief's formula sums the ended-bonus and tone-bonus terms
## independently (each is its own "if" against the formula's own inputs,
## not against each other) — so a "good" tone still contributes +5 even
## when ending_id is empty. This nails that reading down against the
## opposite (and superficially plausible) interpretation where a "good"
## tone bonus would require a non-empty ending_id first.
func _test_tone_bonus_is_independent_of_ended_bonus(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(3, "", "good")
	check.call(points == 8, "points_for_run() still adds the +5 tone bonus for tone=='good' even when ending_id is empty (3 + 5 == 8, got %d)" % points)


func _test_non_good_tone_grants_no_tone_bonus(check: Callable) -> void:
	var points := MemoryPoints.points_for_run(3, "ending_calm", "bad")
	check.call(points == 8, "points_for_run() grants no tone bonus for a non-'good' tone (3 + 5 == 8, got %d)" % points)
