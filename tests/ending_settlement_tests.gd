extends RefCounted
## Scene-level tests for scenes/ending.gd's P2b settlement wiring, run from
## tests/run_tests.gd (same instantiation style as scene_smoke_tests.gd —
## see that file's header for the _ready()-timing rationale behind forcing
## propagate_call("_ready") synchronously).
##
## All SaveStore access here goes through ending.gd's `_test_save_path`
## injection seam (never the real user:// save file) — see that field's own
## doc comment in scenes/ending.gd.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const Ending := preload("res://scenes/ending.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_settlement_persists_and_shows_summary_on_first_ready(check)
	_test_reentrant_ready_does_not_double_settle(check)
	_test_a_new_run_instance_still_settles_independently(check)


func _make_path() -> String:
	_path_counter += 1
	return "user://test_ending_settlement_%d_%d.json" % [Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _root() -> Node:
	return Engine.get_main_loop().root


## Drives a fresh EventState to 'ending_calm' via ev_finale's 'accept'
## choice (mirrors scene_smoke_tests.gd's own ending setup) with a known
## encounter_count of 1, so points_earned is deterministic: MemoryPoints.
## points_for_run(1, "ending_calm", "good") == 1 + 5 + 5 == 11.
func _state_at_ending_calm() -> EventState:
	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	state.setup_run(rng, {"entry_event": "ev_finale"})
	var choices: Array = state.current_event().get("choices", [])
	var accept_index := -1
	for i in range(choices.size()):
		if String(choices[i].get("id", "")) == "accept":
			accept_index = i
	state.choose(accept_index)
	return state


func _instantiate_ending() -> Node:
	var packed: PackedScene = load("res://scenes/ending.tscn")
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	return instance


func _free(instance: Node) -> void:
	_root().remove_child(instance)
	instance.free()


## ★ acceptance criterion: removing ending.gd's SaveStore.save() call would
## turn this red — reloading the save after settlement would show no
## points gained.
func _test_settlement_persists_and_shows_summary_on_first_ready(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	Ending._test_save_path = path
	Ending._last_settled_instance_id = -1

	var state := _state_at_ending_calm()
	EventState.active = state
	var instance := _instantiate_ending()

	var settlement_label: Label = instance.get_node("Layout/SettlementLabel")
	check.call(settlement_label.text.find("+11") != -1, "ending.gd shows the earned points (11) in the settlement label regardless of active locale (got: '%s')" % settlement_label.text)
	check.call(settlement_label.text.length() > 0, "ending.gd's settlement label is non-empty on first _ready()")

	var reloaded := SaveStore.new(path).load()
	check.call(int(reloaded.get("memory_points", -1)) == 11, "settlement after ending.gd's first _ready() persists to disk: reloading the save shows memory_points == 11")
	check.call((reloaded.get("heirlooms", []) as Array).has("pallid_mask"), "settlement persists the newly granted 'pallid_mask' heirloom to disk")
	check.call(int(reloaded.get("runs_completed", -1)) == 1, "settlement persists runs_completed == 1 to disk")

	_free(instance)
	EventState.active = null
	Ending._test_save_path = ""
	Ending._last_settled_instance_id = -1
	_cleanup(path)


## ★ acceptance criterion (呼叫矩陣: 同一結局畫面 _ready 重入): a second
## _ready() call against the SAME EventState instance must not re-settle —
## reloading the save after both calls must show the SAME memory_points as
## after just the first.
func _test_reentrant_ready_does_not_double_settle(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	Ending._test_save_path = path
	Ending._last_settled_instance_id = -1

	var state := _state_at_ending_calm()
	EventState.active = state
	var instance := _instantiate_ending()

	var after_first := SaveStore.new(path).load()
	check.call(int(after_first.get("memory_points", -1)) == 11, "reentrancy setup: first _ready() settled for 11 points")

	# Simulate a re-entrant _ready() against the exact same EventState
	# instance (EventState.active is untouched, still `state`).
	instance.propagate_call("_ready")
	var settlement_label: Label = instance.get_node("Layout/SettlementLabel")
	check.call(settlement_label.text == "", "a reentrant _ready() call against the same finished run shows no settlement text (nothing new happened)")

	var after_second := SaveStore.new(path).load()
	check.call(int(after_second.get("memory_points", -1)) == 11, "a reentrant _ready() call does not add points again — still 11, not 22")
	check.call(int(after_second.get("runs_completed", -1)) == 1, "a reentrant _ready() call does not increment runs_completed again — still 1, not 2")

	_free(instance)
	EventState.active = null
	Ending._test_save_path = ""
	Ending._last_settled_instance_id = -1
	_cleanup(path)


## The double-settlement guard is keyed to EventState instance identity, not
## "has this scene ever settled anything" — a genuinely new run (a new
## EventState instance reaching an ending) must still settle normally even
## right after a previous run's settlement.
func _test_a_new_run_instance_still_settles_independently(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	Ending._test_save_path = path
	Ending._last_settled_instance_id = -1

	var first_state := _state_at_ending_calm()
	EventState.active = first_state
	var first_instance := _instantiate_ending()
	_free(first_instance)
	EventState.active = null

	var second_state := _state_at_ending_calm()
	EventState.active = second_state
	var second_instance := _instantiate_ending()

	var settlement_label: Label = second_instance.get_node("Layout/SettlementLabel")
	check.call(settlement_label.text.find("+11") != -1, "a second, distinct run instance reaching the same ending settles normally and shows its own points")

	var reloaded := SaveStore.new(path).load()
	check.call(int(reloaded.get("memory_points", -1)) == 22, "two distinct run instances each settling once accumulate points (11 + 11 == 22)")
	check.call(int(reloaded.get("runs_completed", -1)) == 2, "two distinct run instances each settling once accumulate runs_completed (1 + 1 == 2)")

	_free(second_instance)
	EventState.active = null
	Ending._test_save_path = ""
	Ending._last_settled_instance_id = -1
	_cleanup(path)
