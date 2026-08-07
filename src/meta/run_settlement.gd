class_name RunSettlement
extends RefCounted
## RunSettlement — bridges a finished EventState run into P2a's meta
## progression (fragment economy + HeirloomVault), on behalf of
## scenes/ending.gd (P2b integration debt #6).
##
## settle() is pure with respect to persistence: it mutates `save` in place
## (fragments, heirlooms, runs_completed, and — chronicle-engine wave,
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
## Fragment economy (ADR 0009): the currency this settles into `save` is now
## the three-system flesh/mind/vision fragments MemoryTree.buy() spends, via
## MemoryPoints.fragments_for_run() — see that module's own doc comment for
## the formula. This is a strict simplification versus the old points-
## economy settle(): fragments_for_run() is keyed purely off `ending_id`
## string identity, so — unlike the old points_for_run(), which needed the
## ending's "good"/"bad" tone from EventDB — this module no longer needs any
## EventDB/SceneTree lookup at all and is fully self-contained/pure again.
## save["fragments"]' per-system totals are ADDED onto (never overwrite)
## whatever a prior run already accumulated, same union discipline as
## visited_events/achieved_endings.
##
## Unlike MemoryTree, this class IS self-contained from the P1 event engine
## now (the EventDB tone lookup the old points economy needed is gone) —
## HeirloomVault.grant_for_ending() is itself already self-contained
## (heirlooms.json is keyed by ending id directly, no tone needed either).

const MemoryPoints := preload("res://src/meta/memory_points.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

const FRAGMENT_SYSTEMS: Array[String] = ["flesh", "mind", "vision"]


## Settles one finished run into `save`: computes this run's fragment
## haul via MemoryPoints.fragments_for_run(encounter_count, ending_id) and
## adds it onto save.fragments (per-system), grants any heirlooms
## HeirloomVault.grant_for_ending() says are newly due, and increments
## save.runs_completed. Also merges `visited_events` and `ending_id` into
## save.visited_events/save.achieved_endings (see the class header's
## chronicle-engine note). Returns {fragments_earned: Dictionary,
## new_heirlooms: Array[String]}.
static func settle(encounter_count: int, ending_id: String, save: Dictionary, visited_events: Array = []) -> Dictionary:
	var fragments_earned := MemoryPoints.fragments_for_run(encounter_count, ending_id)
	_merge_fragments(save, fragments_earned)

	var vault := HeirloomVault.new()
	var new_heirlooms: Array = vault.grant_for_ending(ending_id, save)

	save["runs_completed"] = int(save.get("runs_completed", 0)) + 1

	_merge_visited_events(save, visited_events)
	_merge_achieved_ending(save, ending_id)

	return {"fragments_earned": fragments_earned, "new_heirlooms": new_heirlooms}


## Adds `earned`'s per-system amounts onto save["fragments"] (never
## overwrite) — same union discipline _merge_visited_events()/
## _merge_achieved_ending() use for their own fields, just additive instead
## of set-like since fragments are a quantity, not a membership set.
static func _merge_fragments(save: Dictionary, earned: Dictionary) -> void:
	var fragments: Dictionary = (save.get("fragments", {}) as Dictionary).duplicate()
	for system in FRAGMENT_SYSTEMS:
		var gain := int(earned.get(system, 0))
		if gain == 0:
			continue
		fragments[system] = int(fragments.get(system, 0)) + gain
	save["fragments"] = fragments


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
