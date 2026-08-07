class_name RunSettlement
extends RefCounted
## RunSettlement — bridges a finished EventState run into P2a's meta
## progression (MemoryPoints, HeirloomVault), on behalf of scenes/ending.gd
## (P2b integration debt #6).
##
## settle() is pure with respect to persistence: it mutates `save` in place
## (memory_points, heirlooms, runs_completed, and — chronicle-engine wave,
## ADR 0007 — visited_events/achieved_endings) and returns a summary of what
## changed, but never touches SaveStore itself — same "mutate save in place,
## caller writes it" contract MemoryTree.buy()/HeirloomVault.grant_for_ending()
## already use. The caller (ending.gd) is expected to SaveStore.save(save)
## immediately after settle() returns, so the settlement and the write share
## one atomic moment from the player's perspective.
##
## visited_events (the run's EventState.visited_events()) and achieved_endings
## (`ending_id`) are merged into save's set-like arrays of the same name —
## union, never overwrite, so a run's contribution adds onto everything a
## PRIOR run already recorded. achieved_endings records `ending_id`
## unconditionally, regardless of its tone (good/bad/unknown) — the brief
## requires all three of Sanity Toll's endings (calm/death/madness) to count
## as "reached" for chronicle-unlock purposes, not just good-tone ones.
## `visited_events` defaults to [] so every pre-chronicle-engine call site
## (meta_run_settlement_tests.gd's existing 3-arg calls) keeps compiling
## unchanged and simply contributes nothing new to that field.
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
## says are newly due, and increments save.runs_completed. Also merges
## `visited_events` and `ending_id` into save.visited_events/
## save.achieved_endings (see the class header's chronicle-engine note).
## Returns {points_earned: int, new_heirlooms: Array[String]}.
static func settle(encounter_count: int, ending_id: String, save: Dictionary, visited_events: Array = []) -> Dictionary:
	var tone := _ending_tone(ending_id)
	var points := MemoryPoints.points_for_run(encounter_count, ending_id, tone)
	save["memory_points"] = int(save.get("memory_points", 0)) + points

	var vault := HeirloomVault.new()
	var new_heirlooms: Array = vault.grant_for_ending(ending_id, save)

	save["runs_completed"] = int(save.get("runs_completed", 0)) + 1

	_merge_visited_events(save, visited_events)
	_merge_achieved_ending(save, ending_id)

	return {"points_earned": points, "new_heirlooms": new_heirlooms}


## Unions `visited_events` into save["visited_events"] — set-like (no
## duplicates), preserving existing order and appending only genuinely new
## ids.
static func _merge_visited_events(save: Dictionary, visited_events: Array) -> void:
	var merged: Array = (save.get("visited_events", []) as Array).duplicate()
	for id_v in visited_events:
		var id := String(id_v)
		if not merged.has(id):
			merged.append(id)
	save["visited_events"] = merged


## Adds `ending_id` into save["achieved_endings"] — set-like, a no-op if
## already present or if `ending_id` is "" (defensive; every real caller
## only calls settle() once EventState.outcome() is non-empty).
static func _merge_achieved_ending(save: Dictionary, ending_id: String) -> void:
	if ending_id == "":
		return
	var merged: Array = (save.get("achieved_endings", []) as Array).duplicate()
	if not merged.has(ending_id):
		merged.append(ending_id)
	save["achieved_endings"] = merged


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
