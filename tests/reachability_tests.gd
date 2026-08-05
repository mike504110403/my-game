extends RefCounted
## Exhaustive reachability guard for the P1 placeholder event chain
## (data/events.json + data/endings.json), run from tests/run_tests.gd.
##
## Technique (per the P1 fix-round review): a memoized exhaustive search
## over EventState's own public seam — current_event() to enumerate enabled
## choices, choose() to transition — starting from the DEFAULT entry (no
## setup_run() config), the actual player-facing starting condition. Each
## branch is forked via a field-level clone of EventState (GDScript has no
## built-in deep-copy for custom RefCounted objects) instead of replaying
## the whole path from scratch, which keeps the search fast: the state
## space is small on purpose (hp/san are bounded ints, items/flags are tiny
## finite sets, current_event_id is one of six ids), so this finishes in a
## fraction of a second even though it is a full exhaustive search, not a
## sampled one.
##
## This is a content-shape guard, not a rule-engine test: it guards exactly
## the three placeholder-content reachability claims the P1 fix brief
## requires — that the default start can reach ev_madness_onset, that it
## can end at both 'death' and 'ending_madness', and that ev_ritual's
## 'insight' choice can become visible (san <= its san_max) at some
## reachable state. A content edit to events.json that removes or shortens
## ev_alley's resource-draining loop (listen/pry_door) enough to make any
## of these unreachable turns this red. EventState's rule logic itself
## (gating, clamping, settlement order, forced transitions) is unit-tested
## separately in event_state_tests.gd — this file never duplicates that.

const EventState := preload("res://src/events/event_state.gd")


func run(check: Callable) -> void:
	var result := _explore()
	check.call(
		result.get("reached_events", {}).has("ev_madness_onset"),
		"reachability: default start (no config) can reach 'ev_madness_onset' (%d states explored)" % result.get("explored", 0)
	)
	check.call(
		result.get("reached_endings", {}).has("death"),
		"reachability: default start (no config) can end the run at 'death'"
	)
	check.call(
		result.get("reached_endings", {}).has("ending_madness"),
		"reachability: default start (no config) can end the run at 'ending_madness'"
	)
	check.call(
		result.get("insight_visible", false),
		"reachability: ev_ritual's 'insight' choice becomes visible (san <= san_max) at some reachable state"
	)


## Copies just the fields choose()/current_event() actually read — the
## whole point of forking instead of replaying. _rng is shared by
## reference on purpose: no P1 rule ever rolls dice (see event_state.gd's
## header note), so its identity doesn't affect reachability.
func _clone(state: EventState) -> EventState:
	var clone := EventState.new()
	clone._rng = state._rng
	clone._hp = state._hp
	clone._max_hp = state._max_hp
	clone._san = state._san
	clone._max_san = state._max_san
	clone._items = state._items.duplicate()
	clone._flags = state._flags.duplicate()
	clone._current_event_id = state._current_event_id
	clone._outcome = state._outcome
	clone._encounter_count = state._encounter_count
	return clone


## encounter_count is deliberately excluded from the key: it never affects
## future gating/effects, so folding it in would make the memoization
## useless (every state would look "new" forever along a looping choice).
func _state_key(state: EventState) -> String:
	var items: Array = state._items.duplicate()
	items.sort()
	var flags: Array = state._flags.keys()
	flags.sort()
	return "%s|%d|%d|%s|%s|%s" % [
		state._current_event_id, state._hp, state._san,
		",".join(items), ",".join(flags), state._outcome,
	]


func _explore() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var start := EventState.new()
	var setup_errors: Array = start.setup_run(rng)
	if not setup_errors.is_empty():
		push_error("reachability: default setup_run() failed unexpectedly: %s" % str(setup_errors))
		return {"explored": 0, "reached_events": {}, "reached_endings": {}, "insight_visible": false}

	var visited: Dictionary = {}
	var reached_events: Dictionary = {}
	var reached_endings: Dictionary = {}
	var insight_visible := false

	var stack: Array = [start]
	visited[_state_key(start)] = true

	while not stack.is_empty():
		var state: EventState = stack.pop_back()

		if state.outcome() != "":
			reached_endings[state.outcome()] = true
			continue

		var event: Dictionary = state.current_event()
		var event_id := String(event.get("id", ""))
		reached_events[event_id] = true

		var choices: Array = event.get("choices", [])
		for i in range(choices.size()):
			var choice: Dictionary = choices[i]
			if event_id == "ev_ritual" and String(choice.get("id", "")) == "insight" and bool(choice.get("visible", false)):
				insight_visible = true

			if not bool(choice.get("enabled", false)):
				continue

			var branch := _clone(state)
			var result: Dictionary = branch.choose(i)
			if not result.get("ok", false):
				continue

			var key := _state_key(branch)
			if visited.has(key):
				continue
			visited[key] = true
			stack.append(branch)

	return {
		"explored": visited.size(),
		"reached_events": reached_events,
		"reached_endings": reached_endings,
		"insight_visible": insight_visible,
	}
