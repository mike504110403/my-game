extends Control
## Ending scene (P1, settlement wiring added P2b) — shown once a run reaches
## an ending (EventState's outcome() != ""). Reads the ending's data
## straight from the EventDB autoload (global singleton access — this scene
## is reached through the normal main_scene tree, not a custom -s entry
## point, so EventDB resolves the same way the old card/enemy registry used
## to in the pre-pivot battle scenes). Clears EventState.active on the way
## back to the main menu so a finished run is never reused for a new one.
## All player-visible strings go through tr(key); no hardcoded literals.
##
## P2b settlement: on first reaching this scene for a given finished run,
## converts it into meta-progression via RunSettlement.settle() and
## persists the result with SaveStore.save() in the same beat — see
## _settle_once()'s own doc comment for the double-settlement guard.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const RunSettlement := preload("res://src/meta/run_settlement.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

## Test-only path injection for SaveStore (same "存檔測試走路徑注入，不碰真
## 存檔" discipline P2a's meta_save_store_tests.gd established) — empty
## string (the default, and every real play session) means "use SaveStore's
## real default user:// path". Never set outside tests.
static var _test_save_path := ""

## Guards against double settlement — keyed to a specific EventState.active
## RefCounted instance's identity (not scene-instance lifecycle), so it
## holds regardless of how many times _ready() runs against the same
## finished run (a re-entrant _ready() call, or any future path that could
## reinstantiate this scene without EventState.active having changed to a
## new run). One run == one EventState instance for its whole lifetime
## (main_menu.gd only ever assigns a fresh EventState.new() at the start of
## setup_run()), so this can never falsely skip settling a genuinely new run.
static var _last_settled_instance_id: int = -1

@onready var _background: TextureRect = $BackgroundTexture
@onready var _outcome_label: Label = $Layout/OutcomeLabel
@onready var _settlement_label: Label = $Layout/SettlementLabel
@onready var _back_button: Button = $Layout/BackButton


func _ready() -> void:
	_load_background()

	var state := EventState.active
	var ending_id := state.outcome() if state != null else ""
	if ending_id == "":
		# Defensive: this scene should only ever be reached via event.gd's
		# hand-off once outcome() != "" — same defense-in-depth as the old
		# the pre-pivot reward scene's active-run null handling. No
		# settlement happens on this path (no finished run to settle).
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return

	var ending: Dictionary = EventDB.get_ending(ending_id)
	_outcome_label.text = tr(String(ending.get("text_key", "")))
	_back_button.text = tr("ui.ending.back")
	_settlement_label.text = _settle_once(state, ending_id)

	var is_good_tone := String(ending.get("tone", "")) == "good"
	SFX.play("victory" if is_good_tone else "defeat")


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Ending background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


## Runs RunSettlement.settle() exactly once per distinct `state` instance
## and immediately persists the result via SaveStore.save() — settlement
## and the write share one atomic moment, per run_settlement.gd's own
## documented contract that IT never touches SaveStore. Returns the tr()'d
## summary text to show (this run's per-system fragment haul plus any newly
## granted heirlooms' translated names — ADR 0009 fragment economy), or ""
## if this instance already settled (a re-entrant _ready() call shows
## nothing rather than re-announcing/re-computing the same result, since
## only the first call's text is ever produced).
##
## ★ review fix F2: SaveStore.save()'s return value used to be discarded —
## a write failure (disk full, permission denied, ...) would still mark
## `_last_settled_instance_id` and show the player a "+N" summary for
## points that were never actually persisted, with no way to retry (the
## double-settlement guard would then permanently skip this run instance).
## On a save failure this now leaves `_last_settled_instance_id` untouched
## (a later _ready() call for the SAME still-unsettled instance will retry
## settlement from scratch) and shows a failure message instead of a
## fabricated summary.
func _settle_once(state: EventState, ending_id: String) -> String:
	if state.get_instance_id() == _last_settled_instance_id:
		return ""

	var store := SaveStore.new() if _test_save_path == "" else SaveStore.new(_test_save_path)
	var save := store.load()
	var result: Dictionary = RunSettlement.settle(state.encounter_count(), ending_id, save, state.visited_events())
	if not store.save(save):
		push_error("Ending: SaveStore.save() failed after settling this run — not marking it settled, so it can be retried")
		return tr("ui.ending.save_failed")

	_last_settled_instance_id = state.get_instance_id()
	return _format_settlement_text(result)


## Fragment economy (ADR 0009): renders a line per system via the same
## `ui.meta.fragment.*` labels + `ui.meta.fragment_amount` format scenes/
## meta.gd's own balance/cost display uses (no new ui.ending.* keys —
## "最小改動" per the brief, reusing what's already registered). Always
## emits all three system lines (even a system earning 0) rather than only
## non-zero ones, so a genuine settlement's return text is never
## byte-for-byte "" — that emptiness is reserved for _settle_once()'s
## already-settled skip, and callers (see the reentrancy test) rely on
## being able to tell the two apart.
func _format_settlement_text(result: Dictionary) -> String:
	var fragments_earned: Dictionary = result.get("fragments_earned", {})
	var labels := {"flesh": "ui.meta.fragment.flesh", "mind": "ui.meta.fragment.mind", "vision": "ui.meta.fragment.vision"}
	var lines: Array[String] = []
	for system in ["flesh", "mind", "vision"]:
		lines.append(tr("ui.meta.fragment_amount") % [tr(String(labels[system])), int(fragments_earned.get(system, 0))])

	var vault := HeirloomVault.new()
	for heirloom_id in (result.get("new_heirlooms", []) as Array):
		var item: Dictionary = vault.get_item(String(heirloom_id))
		lines.append(tr("ui.ending.new_heirloom") % tr(String(item.get("name_key", ""))))
	return "\n".join(lines)


func _on_back_pressed() -> void:
	SFX.play("click")
	EventState.active = null
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
