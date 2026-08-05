extends Control
## Main menu — wires "Start" to a fresh EventState and the first event.
## All player-visible strings go through tr(key); no hardcoded literals.
##
## P2b open-apply: before starting a run, folds the player's meta
## progression (MemoryTree's purchased skill-tree nodes, HeirloomVault's
## equipped heirlooms) into setup_run()'s config — see _build_run_config()'s
## own doc comment for the exact formula.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const MemoryTree := preload("res://src/meta/memory_tree.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

## Test-only path injection for SaveStore (same discipline as scenes/
## ending.gd's own `_test_save_path` — see that field's doc comment). Empty
## string (default, every real play session) means "use SaveStore's real
## default user:// path".
static var _test_save_path := ""

@onready var _background: TextureRect = $BackgroundTexture
@onready var _title_label: Label = $VBoxContainer/TitleLabel
@onready var _start_button: Button = $VBoxContainer/StartButton
@onready var _reincarnate_button: Button = $VBoxContainer/ReincarnateButton
@onready var _quit_button: Button = $VBoxContainer/QuitButton


func _ready() -> void:
	_load_background()
	_title_label.text = tr("ui.main_menu.title")
	_start_button.text = tr("ui.main_menu.start")
	_reincarnate_button.text = tr("ui.main_menu.reincarnate")
	_quit_button.text = tr("ui.main_menu.quit")


## Loads the menu background art. Guarded by ResourceLoader.exists() per the
## brief's art-loading rule; a missing file hides the TextureRect rather
## than crashing (same defensive pattern as battle.gd's enemy sprite and
## reward.gd's card art).
func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Main menu background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _on_start_pressed() -> void:
	SFX.play("click")
	# validate_data() specifically, NOT validate() — validate() also checks
	# translations/strings.csv against the compiled .translation resources,
	# and strings.csv is a dev-only import source file that never ships in
	# an exported .pck. Gating on the wider validate() here soft-locked
	# every exported build's "Start" button permanently (P1 fix-round
	# BLOCKER) since the CSV read fails outright post-export. See
	# EventDB.validate_data()'s doc comment and tools/export_smoke.gd.
	var validation_errors: Array = EventDB.validate_data()
	if not validation_errors.is_empty():
		# Soft lock: refuse to start a run against known-bad data instead of
		# handing the player a broken/unreachable event chain. See fix
		# brief item T1.
		push_error("EventDB.validate_data() found errors, refusing to start a run: %s" % str(validation_errors))
		return

	var state := EventState.new()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var errors: Array = state.setup_run(rng, _build_run_config())
	if not errors.is_empty():
		push_error("EventState.setup_run() failed: %s" % str(errors))
		return

	EventState.active = state
	get_tree().change_scene_to_file("res://scenes/event.tscn")


func _on_reincarnate_pressed() -> void:
	SFX.play("click")
	get_tree().change_scene_to_file("res://scenes/meta.tscn")


func _on_quit_pressed() -> void:
	SFX.play("click")
	get_tree().quit()


## Folds the player's meta progression into a setup_run() config:
##   max_hp  = EventState.DEFAULT_MAX_HP  + tree's max_hp_bonus  + vault's max_hp_bonus
##   start_hp = max_hp
##   max_san = EventState.DEFAULT_MAX_SAN + tree's max_san_bonus + vault's max_san_bonus
##   start_san = max_san + vault's start_san_bonus, clamped to [1, max_san]
##              (start_san_bonus can be negative — e.g. spiral_sigil's -5 —
##              but a run must never start at 0 SAN, which would immediately
##              force the madness transition before the player acts)
##   start_items = vault's aggregated start_items
##   insight_always / foresight_charges = tree's aggregated values
## A fresh/default save (no purchases, nothing equipped) makes every bonus
## zero, so a new player's first run is byte-for-byte the same config a
## bare setup_run() with no config would have produced pre-P2b.
func _build_run_config() -> Dictionary:
	var save := SaveStore.new().load() if _test_save_path == "" else SaveStore.new(_test_save_path).load()
	var tree_agg: Dictionary = MemoryTree.new().aggregate_effects(save)
	var vault_agg: Dictionary = HeirloomVault.new().aggregate_equipped(save)

	var max_hp := EventState.DEFAULT_MAX_HP + int(tree_agg.get("max_hp_bonus", 0)) + int(vault_agg.get("max_hp_bonus", 0))
	var max_san := EventState.DEFAULT_MAX_SAN + int(tree_agg.get("max_san_bonus", 0)) + int(vault_agg.get("max_san_bonus", 0))
	var start_san := _clamp_start_san(max_san, int(vault_agg.get("start_san_bonus", 0)))

	return {
		EventState.CONFIG_MAX_HP: max_hp,
		EventState.CONFIG_START_HP: max_hp,
		EventState.CONFIG_MAX_SAN: max_san,
		EventState.CONFIG_START_SAN: start_san,
		EventState.CONFIG_START_ITEMS: (vault_agg.get("start_items", []) as Array),
		EventState.CONFIG_INSIGHT_ALWAYS: bool(tree_agg.get("insight_always", false)),
		EventState.CONFIG_FORESIGHT_CHARGES: int(tree_agg.get("foresight_charges", 0)),
	}


## Isolated as its own pure function so the floor-at-1 clamp is directly
## unit-testable with extreme inputs (e.g. a hypothetical future heirloom
## with a much larger negative start_san_bonus than spiral_sigil's -5) even
## though today's real heirlooms.json data can never actually drive it
## below 45 (50 + (-5)) — see tests/main_menu_open_apply_tests.gd. The
## ceiling at max_san isn't explicitly required by the brief but mirrors
## EventState.setup_run()'s own start_san <= max_san invariant, so a future
## positive start_san_bonus heirloom could never fail that validation.
static func _clamp_start_san(max_san: int, start_san_bonus: int) -> int:
	return clampi(max_san + start_san_bonus, 1, max_san)
