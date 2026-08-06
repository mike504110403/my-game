class_name RunSettlement
extends RefCounted
## RunSettlement — bridges a finished EventState run into P2a's meta
## progression (MemoryPoints, HeirloomVault), on behalf of scenes/ending.gd
## (P2b integration debt #6).
##
## settle() is pure with respect to persistence: it mutates `save` in place
## (memory_points, heirlooms, runs_completed) and returns a summary of what
## changed, but never touches SaveStore itself — same "mutate save in place,
## caller writes it" contract MemoryTree.buy()/HeirloomVault.grant_for_ending()
## already use. The caller (ending.gd) is expected to SaveStore.save(save)
## immediately after settle() returns, so the settlement and the write share
## one atomic moment from the player's perspective.
##
## Unlike MemoryTree/HeirloomVault, this class is NOT self-contained from
## the P1 event engine — it needs the ending's `tone` (good/bad) to compute
## MemoryPoints.points_for_run()'s bonus, and the only source of truth for
## that is EventDB. It reaches the EventDB autoload the same non-Node-
## friendly way EventState._event_db() does (Engine.get_main_loop() ->
## SceneTree.root), since — like EventState — it's a RefCounted with no
## scene-tree node of its own.

const MemoryPoints := preload("res://src/meta/memory_points.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")


## Settles one finished run into `save`: looks up `ending_id`'s tone,
## computes memory points via MemoryPoints.points_for_run(), adds them to
## save.memory_points, grants any heirlooms HeirloomVault.grant_for_ending()
## says are newly due, and increments save.runs_completed. Returns
## {points_earned: int, new_heirlooms: Array[String]}.
static func settle(encounter_count: int, ending_id: String, save: Dictionary) -> Dictionary:
	var tone := _ending_tone(ending_id)
	var points := MemoryPoints.points_for_run(encounter_count, ending_id, tone)
	save["memory_points"] = int(save.get("memory_points", 0)) + points

	var vault := HeirloomVault.new()
	var new_heirlooms: Array = vault.grant_for_ending(ending_id, save)

	save["runs_completed"] = int(save.get("runs_completed", 0)) + 1

	return {"points_earned": points, "new_heirlooms": new_heirlooms}


## Returns "" if EventDB can't be reached or `ending_id` is unknown — the
## same "missing data degrades gracefully, never crashes" discipline the
## rest of this codebase's meta modules use. An empty tone simply means
## MemoryPoints.points_for_run() won't grant the "good" bonus; it's not
## treated as an error here (EventDB.validate_data()'s own required-ids
## check is what guards against a genuinely missing ending id reaching this
## far in a real run).
static func _ending_tone(ending_id: String) -> String:
	var main_loop := Engine.get_main_loop()
	if not (main_loop is SceneTree):
		return ""
	var db := (main_loop as SceneTree).root.get_node_or_null("EventDB")
	if db == null:
		return ""
	var ending: Dictionary = db.get_ending(ending_id)
	return String(ending.get("tone", ""))
