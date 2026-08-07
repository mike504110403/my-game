class_name MemoryPoints
extends RefCounted
## MemoryPoints — the run-end settlement formula that converts a finished
## run into memory fragments (the three-system currency MemoryTree.buy()
## spends: flesh/mind/vision — ADR 0009, fragment economy).
##
## Evolution note: this module used to compute a single scalar
## "memory_points" total (points_for_run()). ADR 0009 replaced that
## single-currency economy with three parallel fragment systems; this file
## kept its name/class (memory_points.gd / MemoryPoints) rather than being
## deleted and recreated, so its git history/evolution stays intact even
## though its one exported function is now fragments_for_run() instead of
## points_for_run().
##
## fragments_for_run(encounter_count, ending_id) -> {flesh:int, mind:int, vision:int} =
##   each system starts at floor(max(encounter_count, 0) / 3)        -- how
##       deep the run went, split evenly across all three systems
##   + a flat +4 to exactly ONE system, chosen by `ending_id`:
##       ending_death   -> flesh
##       ending_calm    -> mind
##       ending_madness -> vision
##       anything else (unknown id, or "")  -> no bonus to any system
##
## A negative encounter_count (a malformed/adversarial caller) contributes
## zero to every system rather than going negative, same discipline the old
## points_for_run() used. Pure static function — no state, no I/O, no
## EventDB/tone lookup (unlike the old points_for_run(), which needed the
## ending's "good"/"bad" tone from EventDB; the ending-bonus system here is
## keyed directly off `ending_id` string identity, so this stays trivially
## unit-testable and fully self-contained).

const FRAGMENT_SYSTEMS: Array[String] = ["flesh", "mind", "vision"]

const ENDING_BONUS_SYSTEM := {
	"ending_death": "flesh",
	"ending_calm": "mind",
	"ending_madness": "vision",
}

const ENDING_BONUS_AMOUNT := 4


static func fragments_for_run(encounter_count: int, ending_id: String) -> Dictionary:
	var depth_share := int(floor(max(encounter_count, 0) / 3.0))
	var fragments := {
		"flesh": depth_share,
		"mind": depth_share,
		"vision": depth_share,
	}
	var bonus_system: String = String(ENDING_BONUS_SYSTEM.get(ending_id, ""))
	if bonus_system != "":
		fragments[bonus_system] += ENDING_BONUS_AMOUNT
	return fragments
