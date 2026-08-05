class_name MemoryPoints
extends RefCounted
## MemoryPoints — the run-end settlement formula that converts a finished
## run into memory points (the currency MemoryTree.buy() spends).
##
## points_for_run(encounter_count, ending_id, ending_tone) =
##     max(encounter_count, 0)      -- how deep the run went
##   + (5 if ending_id != "")       -- reached *some* ending at all
##   + (5 if ending_tone == "good") -- that ending was a "good" one
##
## A negative encounter_count (a malformed/adversarial caller) contributes
## zero rather than dragging the total negative; the two bonus terms are
## never negative, so the overall result is always >= 0 without a separate
## final clamp.
##
## Pure static function — no state, no I/O, trivially unit-testable.

static func points_for_run(encounter_count: int, ending_id: String, ending_tone: String) -> int:
	var points: int = max(encounter_count, 0)
	if ending_id != "":
		points += 5
	if ending_tone == "good":
		points += 5
	return points
