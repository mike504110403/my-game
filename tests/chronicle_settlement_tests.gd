extends RefCounted
## Integration tests for the chronicle-engine wave's unlock-tracking write
## path (ADR 0007): EventState.visited_events() -> RunSettlement.settle()
## -> SaveStore, driven through the real, un-mocked seam (brief: "訪問記錄
## 與結算寫入：EventState + RunSettlement + SaveStore 真實 seam 驅動（不
## mock），含三種收束路徑與舊檔載入"). Run from tests/run_tests.gd.
##
## Synthetic fixture graph (same white-box technique event_state_tests.gd /
## scene_smoke_tests.gd already use — injected directly into the live
## EventDB autoload, restored via reload() at the end of run()):
##   ev_fx_settle_entry -> "die" (hp:-9999, forces ending_death)
##                       -> "spiral" (san:-9999, forces a redirect to
##                          ev_madness_onset, itself overwritten here with a
##                          single "succumb" choice declaring ending_madness)
##                       -> "advance" (goto ev_fx_settle_finale)
##   ev_fx_settle_finale -> "finish" (declares ending_calm)
## This reaches all three of Sanity Toll's real endings (calm/death/
## madness) — the "三種收束都要記" acceptance criterion — without depending
## on the real events.json content's specific shape.

const EventState := preload("res://src/events/event_state.gd")
const RunSettlement := preload("res://src/meta/run_settlement.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const ChapterDB := preload("res://src/data/chapter_db.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_install_fixtures(_db())

	_test_death_ending_records_visited_and_achieved(check)
	_test_madness_ending_records_visited_and_achieved(check)
	_test_calm_ending_records_visited_and_achieved(check)
	_test_across_runs_accumulates_union_not_overwrite(check)
	_test_settled_fields_feed_chapter_unlock_evaluation(check)

	_test_old_save_missing_fields_loads_as_empty_sets(check)
	_test_settle_on_old_save_adds_fields_without_disturbing_others(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


func _install_fixtures(db) -> void:
	db._events["ev_fx_settle_entry"] = {
		"id": "ev_fx_settle_entry",
		"text_key": "fx.event.text",
		"choices": [
			{"id": "die", "text_key": "fx.choice.text", "effects": {"hp": -9999}},
			{"id": "spiral", "text_key": "fx.choice.text", "effects": {"san": -9999}},
			{"id": "advance", "text_key": "fx.choice.text", "effects": {"goto": "ev_fx_settle_finale"}},
		],
	}
	if not db._event_order.has("ev_fx_settle_entry"):
		db._event_order.append("ev_fx_settle_entry")

	db._events["ev_fx_settle_finale"] = {
		"id": "ev_fx_settle_finale",
		"text_key": "fx.event.text",
		"choices": [{"id": "finish", "text_key": "fx.choice.text", "effects": {"ending": "ending_calm"}}],
	}
	if not db._event_order.has("ev_fx_settle_finale"):
		db._event_order.append("ev_fx_settle_finale")

	# Unconditional overwrite (same F4 convention scene_smoke_tests.gd uses
	# for this exact id) — EventState hardcodes ev_madness_onset as the
	# forced san<=0 redirect target, so it must exist; overwriting it with a
	# single-choice fixture keeps this file's graph fully synthetic instead
	# of depending on however many steps the real madness chain currently
	# takes to reach an ending.
	db._events["ev_madness_onset"] = {
		"id": "ev_madness_onset",
		"text_key": "fx.event.text",
		"choices": [{"id": "succumb", "text_key": "fx.choice.text", "effects": {"ending": "ending_madness"}}],
	}
	if not db._event_order.has("ev_madness_onset"):
		db._event_order.append("ev_madness_onset")


func _make_path(label: String) -> String:
	_path_counter += 1
	return "user://test_chronicle_settlement_%s_%d_%d.json" % [label, Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _choice_index(state: EventState, choice_id: String) -> int:
	var choices: Array = state.current_event().get("choices", [])
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == choice_id:
			return i
	return -1


# ---------------------------------------------------------------------------
# Three-way ending coverage
# ---------------------------------------------------------------------------

func _test_death_ending_records_visited_and_achieved(check: Callable) -> void:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	state.setup_run(rng, {"entry_event": "ev_fx_settle_entry"})
	var result := state.choose(_choice_index(state, "die"))
	check.call(result.get("ok", false) and state.outcome() == "ending_death", "death setup: choosing 'die' forces ending_death")

	var save := SaveStore.new().default_data()
	RunSettlement.settle(state.encounter_count(), state.outcome(), save, state.visited_events())

	check.call((save["visited_events"] as Array) == ["ev_fx_settle_entry"], "death path: settle() records exactly the entry event as visited (got %s)" % str(save["visited_events"]))
	check.call((save["achieved_endings"] as Array) == ["ending_death"], "death path: settle() records 'ending_death' as achieved (got %s)" % str(save["achieved_endings"]))


func _test_madness_ending_records_visited_and_achieved(check: Callable) -> void:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	state.setup_run(rng, {"entry_event": "ev_fx_settle_entry"})
	var forced := state.choose(_choice_index(state, "spiral"))
	check.call(forced.get("applied", {}).get("transition", "") == "forced_madness" and state.outcome() == "", "madness setup: choosing 'spiral' forces a redirect to ev_madness_onset without ending the run yet")

	var final := state.choose(_choice_index(state, "succumb"))
	check.call(final.get("ok", false) and state.outcome() == "ending_madness", "madness setup: 'succumb' on the redirected event reaches ending_madness")

	var save := SaveStore.new().default_data()
	RunSettlement.settle(state.encounter_count(), state.outcome(), save, state.visited_events())

	check.call((save["visited_events"] as Array) == ["ev_fx_settle_entry", "ev_madness_onset"], "madness path: settle() records both the entry event and the forced redirect as visited (got %s)" % str(save["visited_events"]))
	check.call((save["achieved_endings"] as Array) == ["ending_madness"], "madness path: settle() records 'ending_madness' as achieved (got %s)" % str(save["achieved_endings"]))


func _test_calm_ending_records_visited_and_achieved(check: Callable) -> void:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	state.setup_run(rng, {"entry_event": "ev_fx_settle_entry"})
	state.choose(_choice_index(state, "advance"))
	var final := state.choose(_choice_index(state, "finish"))
	check.call(final.get("ok", false) and state.outcome() == "ending_calm", "calm setup: 'advance' then 'finish' reaches ending_calm")

	var save := SaveStore.new().default_data()
	RunSettlement.settle(state.encounter_count(), state.outcome(), save, state.visited_events())

	check.call((save["visited_events"] as Array) == ["ev_fx_settle_entry", "ev_fx_settle_finale"], "calm path: settle() records both events visited along the goto chain (got %s)" % str(save["visited_events"]))
	check.call((save["achieved_endings"] as Array) == ["ending_calm"], "calm path: settle() records 'ending_calm' as achieved (got %s)" % str(save["achieved_endings"]))


## ★ mutation guard (acceptance criterion 3a): removing settle()'s
## visited-set merge would make this test's union assertion fail — a
## second/third run's settle() must ADD onto what a prior run already
## recorded, never overwrite it.
func _test_across_runs_accumulates_union_not_overwrite(check: Callable) -> void:
	var save := SaveStore.new().default_data()

	var death_state := EventState.new()
	var rng1 := RandomNumberGenerator.new()
	rng1.seed = 11
	death_state.setup_run(rng1, {"entry_event": "ev_fx_settle_entry"})
	death_state.choose(_choice_index(death_state, "die"))
	RunSettlement.settle(death_state.encounter_count(), death_state.outcome(), save, death_state.visited_events())

	var calm_state := EventState.new()
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 12
	calm_state.setup_run(rng2, {"entry_event": "ev_fx_settle_entry"})
	calm_state.choose(_choice_index(calm_state, "advance"))
	calm_state.choose(_choice_index(calm_state, "finish"))
	RunSettlement.settle(calm_state.encounter_count(), calm_state.outcome(), save, calm_state.visited_events())

	var visited: Array = save["visited_events"]
	var achieved: Array = save["achieved_endings"]
	check.call(visited.has("ev_fx_settle_entry") and visited.has("ev_fx_settle_finale") and visited.size() == 2, "two runs' visited_events union to exactly the 2 distinct ids seen across both (got %s)" % str(visited))
	check.call(achieved.has("ending_death") and achieved.has("ending_calm") and achieved.size() == 2, "two runs' achieved_endings union to both distinct endings reached (got %s)" % str(achieved))
	check.call(int(save.get("runs_completed", -1)) == 2, "runs_completed still increments normally alongside the new fields")


## Connects SaveStore's written fields to ChapterDB's unlock evaluator: a
## chapter unlock condition referencing this fixture graph's own ids reads
## as unlocked once settle() has written them, and stays locked for an id
## that was never reached.
func _test_settled_fields_feed_chapter_unlock_evaluation(check: Callable) -> void:
	var save := SaveStore.new().default_data()
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	state.setup_run(rng, {"entry_event": "ev_fx_settle_entry"})
	state.choose(_choice_index(state, "advance"))
	state.choose(_choice_index(state, "finish"))
	RunSettlement.settle(state.encounter_count(), state.outcome(), save, state.visited_events())

	var unlocked_by_visit := {"unlock": {"type": "events_any", "ids": ["ev_fx_settle_finale"]}}
	var unlocked_by_ending := {"unlock": {"type": "ending", "id": "ending_calm"}}
	var still_locked := {"unlock": {"type": "ending", "id": "ending_madness"}}

	check.call(ChapterDB.is_unlocked(unlocked_by_visit, save["visited_events"], save["achieved_endings"]), "a chapter unlocked by an events_any id this run actually visited reads as unlocked against the settled save")
	check.call(ChapterDB.is_unlocked(unlocked_by_ending, save["visited_events"], save["achieved_endings"]), "a chapter unlocked by the ending this run actually reached reads as unlocked against the settled save")
	check.call(not ChapterDB.is_unlocked(still_locked, save["visited_events"], save["achieved_endings"]), "a chapter unlocked by an ending this run did NOT reach stays locked against the settled save")


# ---------------------------------------------------------------------------
# Old-save backward compatibility (acceptance criterion 2's "舊檔載入成功
# 且讀出空集合")
# ---------------------------------------------------------------------------

## Hand-writes a v1 save with no visited_events/achieved_endings keys at
## all (exactly what every save file written before this wave shipped looks
## like) and confirms SaveStore.load() accepts it as legal — no
## quarantine, every pre-existing field intact — reading the two new
## fields back as empty via save.get(key, []), the same convention every
## reader (RunSettlement, scenes/chronicle.gd) uses.
func _test_old_save_missing_fields_loads_as_empty_sets(check: Callable) -> void:
	var path := _make_path("old_save")
	_cleanup(path)
	var old_save := {
		"version": 1,
		"memory_points": 42,
		"purchased": {"body_1": true},
		"heirlooms": ["pallid_mask"],
		"equipped": ["pallid_mask"],
		"runs_completed": 3,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old_save))
	f.close()

	var store := SaveStore.new(path)
	var loaded := store.load()

	check.call(not FileAccess.file_exists(path + ".corrupt"), "an old save missing visited_events/achieved_endings is NOT quarantined")
	check.call(int(loaded.get("memory_points", -1)) == 42, "old save's memory_points survives untouched")
	check.call((loaded.get("heirlooms", []) as Array) == ["pallid_mask"], "old save's heirlooms survives untouched")
	check.call(int(loaded.get("runs_completed", -1)) == 3, "old save's runs_completed survives untouched")
	check.call(not loaded.has("visited_events"), "old save's load() does not synthesize a visited_events key that was never in the file (absence is what every reader's save.get(key, []) convention relies on)")
	check.call(not loaded.has("achieved_endings"), "old save's load() does not synthesize an achieved_endings key that was never in the file")
	check.call((loaded.get("visited_events", []) as Array).is_empty(), "old save's missing visited_events reads back as an empty array via the get(key, []) convention every reader uses")
	check.call((loaded.get("achieved_endings", []) as Array).is_empty(), "old save's missing achieved_endings reads back as an empty array via the get(key, []) convention every reader uses")

	_cleanup(path)


## Loads that same old save, settles a fresh run on top of it, and confirms
## the pre-existing fields (memory_points, runs_completed) accumulate
## normally while visited_events/achieved_endings go from absent to
## populated — proving the optional-field schema doesn't just tolerate old
## saves at load time but also lets settle()/save() round-trip them forward
## cleanly.
func _test_settle_on_old_save_adds_fields_without_disturbing_others(check: Callable) -> void:
	var path := _make_path("old_save_settle")
	_cleanup(path)
	var old_save := {
		"version": 1,
		"memory_points": 10,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 1,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old_save))
	f.close()

	var store := SaveStore.new(path)
	var save := store.load()

	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	state.setup_run(rng, {"entry_event": "ev_fx_settle_entry"})
	state.choose(_choice_index(state, "die"))
	RunSettlement.settle(state.encounter_count(), state.outcome(), save, state.visited_events())

	check.call(int(save.get("runs_completed", -1)) == 2, "settling on top of an old save increments runs_completed from its existing value (1 -> 2)")
	check.call((save.get("visited_events", []) as Array) == ["ev_fx_settle_entry"], "settling on top of an old save populates visited_events from scratch")
	check.call((save.get("achieved_endings", []) as Array) == ["ending_death"], "settling on top of an old save populates achieved_endings from scratch")

	check.call(store.save(save), "the settled result (old fields + new fields together) passes SaveStore.save()'s own validate()")
	var reloaded := store.load()
	check.call((reloaded.get("visited_events", []) as Array) == ["ev_fx_settle_entry"], "the new fields round-trip through a real save()/load() cycle")
	check.call(int(reloaded.get("memory_points", -1)) == int(save.get("memory_points", -1)), "memory_points round-trips unchanged alongside the new fields")

	_cleanup(path)
