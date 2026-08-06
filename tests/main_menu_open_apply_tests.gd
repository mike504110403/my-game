extends RefCounted
## Tests for scenes/main_menu.gd's P2b "open-apply" wiring — folding the
## player's meta progression (MemoryTree purchases, HeirloomVault equips)
## into the config a run starts with. Run from tests/run_tests.gd.
##
## All SaveStore access goes through main_menu.gd's `_test_save_path`
## injection seam (never the real user:// save file) — same discipline as
## tests/ending_settlement_tests.gd.
##
## Does NOT test the 3-way validate_data() start gate (P2b debt #3) — that
## gate (EventDB + MemoryTree + HeirloomVault validate_data(), never the
## wider validate()) is implemented in scenes/main_menu.gd's
## _on_start_pressed() and covered by that scene's own test file; this file
## is scoped to the open-apply wiring (folding purchased/equipped meta
## progression into a run's starting config), not the start gate itself.
##
## P3 test-decouple (see .claude/briefs/p3-test-decouple.md): only
## _test_purchased_insight_always_node_lifts_san_max_gate() walked a real
## events.json chain (ev_start 'search' -> ev_alley 'door' -> ev_ritual
## 'insight', san_max=20) to reach a gated choice — every other test here
## just checks max_hp/max_san/hp/san/foresight_charges/items() on whatever
## the real _on_start_pressed() starts, with no event/ending id references
## at all, so they needed no change. _on_start_pressed() itself has no
## entry_event seam (it always starts at EventDB.all_events()[0]), so
## _install_fixtures() prepends its 3-event synthetic chain to the FRONT of
## db._event_order (still purely additive to db._events — nothing removed or
## overwritten) rather than appending, making it the default entry for every
## test in this file. That's harmless for the other 8 tests (they don't
## care which event is first, only that EventDB.validate_data() stays clean
## so the start gate doesn't block them) and gives this one test a
## content-agnostic chain to walk. _db().reload() at the end of run()
## restores the real order for whatever test file runs next.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const MainMenu := preload("res://scenes/main_menu.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_install_fixtures(_db())

	_test_clamp_start_san_normal(check)
	_test_clamp_start_san_floors_at_one(check)
	_test_clamp_start_san_ceilings_at_max_san(check)

	_test_fresh_save_starts_at_defaults(check)
	_test_purchased_body_1_increases_max_hp(check)
	_test_equipped_grave_frost_increases_max_hp(check)
	_test_purchases_and_equips_stack(check)
	_test_purchased_foresight_nodes_set_charges(check)
	_test_purchased_insight_always_node_lifts_san_max_gate(check)
	_test_equipped_spiral_sigil_grants_start_item_and_lowers_start_san(check)

	_db().reload()


func _db() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EventDB")


## Prepends a 3-event synthetic chain (fx_start -search-> fx_alley -door->
## fx_ritual, an 'insight' choice gated by san_max=20 at fx_ritual — mirrors
## the shape event_state_tests.gd's fixture graph uses for the same gate) to
## the FRONT of db._event_order, making it EventDB.all_events()[0] — the
## entry _on_start_pressed() always uses, since it has no entry_event seam.
func _install_fixtures(db) -> void:
	db._events["ev_fx_mmoa_start"] = {
		"id": "ev_fx_mmoa_start",
		"text_key": "fx.event.text",
		"choices": [{"id": "search", "text_key": "fx.choice.text", "effects": {"add_item": "fx_key", "goto": "ev_fx_mmoa_alley"}}],
	}
	db._events["ev_fx_mmoa_alley"] = {
		"id": "ev_fx_mmoa_alley",
		"text_key": "fx.event.text",
		"choices": [{"id": "door", "text_key": "fx.choice.text", "requires": {"item": "fx_key"}, "effects": {"goto": "ev_fx_mmoa_ritual"}}],
	}
	db._events["ev_fx_mmoa_ritual"] = {
		"id": "ev_fx_mmoa_ritual",
		"text_key": "fx.event.text",
		"choices": [{"id": "insight", "text_key": "fx.choice.text", "requires": {"san_max": 20}, "effects": {"goto": "ev_fx_mmoa_ritual"}}],
	}
	db._event_order = ["ev_fx_mmoa_start", "ev_fx_mmoa_alley", "ev_fx_mmoa_ritual"] + db._event_order

	# Required engine id (EventDB.REQUIRED_MADNESS_EVENT_ID) — every test in
	# this file routes through the REAL _on_start_pressed(), which gates on
	# the real global EventDB.validate_data(); that check fails without this
	# id regardless of whether real content defines it, so this must be
	# injected here too (proven by the acceptance-criterion-3 minimal-
	# events.json swap, which doesn't define it) rather than relying on it
	# happening to exist on disk. Review fix F4: unconditional overwrite
	# (same convention event_state_tests.gd's _install_fixtures() uses)
	# rather than "if not already present" — the conditional version meant
	# every test in this file ran against a DIFFERENT event body depending
	# on whether real content or the minimal swap was loaded. Only the
	# db._event_order append below stays guarded (avoids a duplicate order
	# entry, not a behavior gate).
	db._events["ev_madness_onset"] = {
		"id": "ev_madness_onset",
		"text_key": "fx.event.text",
		"choices": [{"id": "succumb", "text_key": "fx.choice.text", "effects": {"ending": "ending_calm"}}],
	}
	if not db._event_order.has("ev_madness_onset"):
		db._event_order.append("ev_madness_onset")


func _make_path() -> String:
	_path_counter += 1
	return "user://test_main_menu_open_apply_%d_%d.json" % [Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _root() -> Node:
	return Engine.get_main_loop().root


func _write_save(path: String, overrides: Dictionary) -> void:
	var store := SaveStore.new(path)
	var data := store.default_data()
	for key in overrides.keys():
		data[key] = overrides[key]
	store.save(data)


## Starts a run through the real main_menu.tscn's real _on_start_pressed(),
## with SaveStore routed at `path`, and returns the resulting EventState.active
## (or null if the start was refused/blocked).
func _start_run_with_save(path: String) -> EventState:
	MainMenu._test_save_path = path
	EventState.active = null

	var packed: PackedScene = load("res://scenes/main_menu.tscn")
	var instance := packed.instantiate()
	_root().add_child(instance)
	instance.propagate_call("_ready")
	instance.call("_on_start_pressed")
	var result: EventState = EventState.active

	_root().remove_child(instance)
	instance.free()
	MainMenu._test_save_path = ""

	return result


# ---------------------------------------------------------------------------
# _clamp_start_san() — pure formula
# ---------------------------------------------------------------------------

func _test_clamp_start_san_normal(check: Callable) -> void:
	check.call(MainMenu._clamp_start_san(50, -5) == 45, "_clamp_start_san(50, -5) == 45 (spiral_sigil's real bonus)")


func _test_clamp_start_san_floors_at_one(check: Callable) -> void:
	check.call(MainMenu._clamp_start_san(50, -999) == 1, "_clamp_start_san() floors at 1 for an extreme negative bonus (real heirlooms.json data can never actually reach this today — see the function's own doc comment)")


func _test_clamp_start_san_ceilings_at_max_san(check: Callable) -> void:
	check.call(MainMenu._clamp_start_san(50, 999) == 50, "_clamp_start_san() never exceeds max_san for a positive bonus")


# ---------------------------------------------------------------------------
# _on_start_pressed() open-apply, end to end
# ---------------------------------------------------------------------------

func _test_fresh_save_starts_at_defaults(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)

	var state := _start_run_with_save(path)
	check.call(state != null, "a fresh/default save still starts a run")
	check.call(state.max_hp() == 70 and state.hp() == 70, "a fresh save (no purchases/equips) starts at the pre-P2b default max_hp/hp (70/70)")
	check.call(state.max_san() == 50 and state.san() == 50, "a fresh save starts at the pre-P2b default max_san/san (50/50)")
	check.call(state.foresight_charges() == 0, "a fresh save starts with 0 foresight_charges")

	EventState.active = null
	_cleanup(path)


## ★ acceptance criterion: removing the aggregate wiring from main_menu.gd
## turns this red (max_hp would stay 70).
func _test_purchased_body_1_increases_max_hp(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"purchased": {"body_1": true}, "memory_points": 0})

	var state := _start_run_with_save(path)
	check.call(state.max_hp() == 75, "a save with body_1 purchased (+5 max_hp) starts a run at max_hp=75")
	check.call(state.hp() == 75, "start_hp tracks the boosted max_hp (75)")

	EventState.active = null
	_cleanup(path)


func _test_equipped_grave_frost_increases_max_hp(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["grave_frost"], "equipped": ["grave_frost"]})

	var state := _start_run_with_save(path)
	check.call(state.max_hp() == 75, "a save with grave_frost equipped (+5 max_hp) starts a run at max_hp=75")

	EventState.active = null
	_cleanup(path)


func _test_purchases_and_equips_stack(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {
		"purchased": {"body_1": true, "mind_1": true},
		"heirlooms": ["grave_frost", "pallid_mask"],
		"equipped": ["grave_frost", "pallid_mask"],
	})

	var state := _start_run_with_save(path)
	check.call(state.max_hp() == 80, "tree (+5) and vault (+5) max_hp bonuses stack (70 + 5 + 5 == 80)")
	check.call(state.max_san() == 60, "tree (+5) and vault (+5) max_san bonuses stack (50 + 5 + 5 == 60)")

	EventState.active = null
	_cleanup(path)


func _test_purchased_foresight_nodes_set_charges(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"purchased": {"reinc_1": true, "reinc_2": true, "reinc_3": true}})

	var state := _start_run_with_save(path)
	check.call(state.foresight_charges() == 2, "reinc_2 (+1) and reinc_3 (+1) purchased grants 2 foresight_charges at run start")

	EventState.active = null
	_cleanup(path)


## ★ acceptance criterion: removing insight_always propagation turns this
## red — 'insight' (san_max=20) would stay hidden at the default san=50.
func _test_purchased_insight_always_node_lifts_san_max_gate(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"purchased": {"reinc_1": true, "reinc_2": true, "reinc_3": true, "reinc_4": true}})

	var state := _start_run_with_save(path)
	check.call(state != null, "insight_always setup: run started")

	# Walk the default chain to ev_fx_mmoa_ritual: ev_fx_mmoa_start ->
	# 'search' (adds fx_key) -> ev_fx_mmoa_alley -> 'door' (item-gated).
	var start_choices: Array = state.current_event().get("choices", [])
	var search_index := -1
	for i in range(start_choices.size()):
		if String(start_choices[i].get("id", "")) == "search":
			search_index = i
	state.choose(search_index)

	var alley_choices: Array = state.current_event().get("choices", [])
	var door_index := -1
	for i in range(alley_choices.size()):
		if String(alley_choices[i].get("id", "")) == "door":
			door_index = i
	state.choose(door_index)

	check.call(String(state.current_event().get("id", "")) == "ev_fx_mmoa_ritual", "insight_always setup: reached ev_fx_mmoa_ritual (san=%d, default, unaffected by reinc purchases)" % state.san())

	var ritual_choices: Array = state.current_event().get("choices", [])
	var insight_index := -1
	for i in range(ritual_choices.size()):
		if String(ritual_choices[i].get("id", "")) == "insight":
			insight_index = i
	# Review fix F2: without this guard, a lookup failure (insight_index
	# stays -1) would silently index ritual_choices[-1] — GDScript Array's
	# negative-index wraparound resolves that to the LAST choice, which
	# happens to still be a legal Dictionary, so the test would pass on
	# whatever that choice's "visible" happens to be instead of failing loud.
	check.call(insight_index != -1, "insight_always setup: found 'insight' among ev_fx_mmoa_ritual's choices")
	check.call(bool((ritual_choices[insight_index] as Dictionary).get("visible", false)), "reinc_4 purchased (insight_always): 'insight' (san_max=20) stays visible at san=50")

	EventState.active = null
	_cleanup(path)


func _test_equipped_spiral_sigil_grants_start_item_and_lowers_start_san(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_save(path, {"heirlooms": ["spiral_sigil"], "equipped": ["spiral_sigil"]})

	var state := _start_run_with_save(path)
	check.call(state.items().has("whisper_shard"), "equipped spiral_sigil grants the 'whisper_shard' start item")
	check.call(state.san() == 45, "equipped spiral_sigil's start_san_bonus (-5) applies against the default max_san (50 - 5 == 45)")
	check.call(state.max_san() == 50, "spiral_sigil only affects start_san, not max_san (still the default 50)")

	EventState.active = null
	_cleanup(path)
