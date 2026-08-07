extends Control
## Main menu — wires "Start" to a fresh EventState and the first event.
## All player-visible strings go through tr(key); no hardcoded literals.
##
## P2b open-apply: before starting a run, folds the player's meta
## progression (MemoryTree's purchased skill-tree nodes, HeirloomVault's
## equipped heirlooms) into setup_run()'s config — see _build_run_config()'s
## own doc comment for the exact formula.
##
## P2b three-way start gate (debt #3; main's decision after an initial brief
## discrepancy — see docs/adr or the P2b completion report for the full
## exchange): gates on EventDB.validate_data() + MemoryTree.validate_data()
## + HeirloomVault.validate_data() — validate_data() SPECIFICALLY on all
## three, never the wider validate() (which also cross-checks translations/
## strings.csv, a dev-only file that never ships in an exported .pck — see
## EventDB.validate_data()'s own doc comment for the P1 BLOCKER this
## distinction originally fixed, and MemoryTree/HeirloomVault's matching
## doc comments for why they needed the identical split before joining this
## gate). Chronicle-engine wave (ADR 0007) extends this to a FOUR-way gate:
## ChapterDB.validate_data(known_event_ids, known_ending_ids) joins the same
## way, for the same reason — see that method's own doc comment.

const EventState := preload("res://src/events/event_state.gd")
const SaveStore := preload("res://src/meta/save_store.gd")
const MemoryTree := preload("res://src/meta/memory_tree.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")
const ChapterDB := preload("res://src/data/chapter_db.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

## Test-only path injection for SaveStore (same discipline as scenes/
## ending.gd's own `_test_save_path` — see that field's doc comment). Empty
## string (default, every real play session) means "use SaveStore's real
## default user:// path".
static var _test_save_path := ""

## Test-only path injection for MemoryTree/HeirloomVault's own data files
## (skill_tree.json / heirlooms.json) — lets a test point THIS scene's
## internal MemoryTree/HeirloomVault instances at a scratch fixture file, to
## black-box-test the three-way gate blocking Start on bad meta data the
## same way scene_smoke_tests.gd's T1 tests already do for EventDB (which
## can fixture-inject directly into the live EventDB autoload singleton;
## MemoryTree/HeirloomVault aren't autoloads, so this is the equivalent
## seam). Empty string (default, every real play session) means "use each
## module's real default res:// path".
static var _test_skill_tree_path := ""
static var _test_heirlooms_path := ""
## Chronicle-engine wave (ADR 0007) addition — same seam idea as
## _test_skill_tree_path/_test_heirlooms_path above, for ChapterDB's fourth
## gate check.
static var _test_chapters_path := ""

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
	# validate_data() specifically, on all three sources, NEVER validate()
	# — see this scene's class-header doc comment for the full P1/P2b
	# CSV-coupling rationale this gate's shape depends on. Soft lock: refuse
	# to start a run against known-bad data instead of handing the player a
	# broken/unreachable event chain or a broken meta-progression seam. See
	# fix brief item T1 (original EventDB-only version) and P2b debt #3.
	var validation_errors: Array = EventDB.validate_data()
	validation_errors.append_array(_make_memory_tree().validate_data())
	validation_errors.append_array(_make_heirloom_vault().validate_data())
	# Chronicle-engine wave (ADR 0007) — fourth gate check. ChapterDB.
	# validate_data() needs the real event/ending id sets to catch a
	# chapter's unlock condition or paragraph referencing a nonexistent
	# id (see that method's own doc comment for why they're explicit
	# parameters rather than an internal EventDB lookup).
	validation_errors.append_array(_make_chapter_db().validate_data(_known_event_ids(), _known_ending_ids()))
	if not validation_errors.is_empty():
		push_error("Start gate: validate_data() found errors, refusing to start a run: %s" % str(validation_errors))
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
	var tree_agg: Dictionary = _make_memory_tree().aggregate_effects(save)
	var vault_agg: Dictionary = _make_heirloom_vault().aggregate_equipped(save)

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


## Both the start gate and _build_run_config() go through these two
## factories so a test's `_test_skill_tree_path`/`_test_heirlooms_path`
## override is honored consistently everywhere this scene touches
## MemoryTree/HeirloomVault, not just at the gate.
static func _make_memory_tree() -> MemoryTree:
	return MemoryTree.new() if _test_skill_tree_path == "" else MemoryTree.new(_test_skill_tree_path)


static func _make_heirloom_vault() -> HeirloomVault:
	return HeirloomVault.new() if _test_heirlooms_path == "" else HeirloomVault.new(_test_heirlooms_path)


static func _make_chapter_db() -> ChapterDB:
	return ChapterDB.new() if _test_chapters_path == "" else ChapterDB.new(_test_chapters_path)


static func _known_event_ids() -> Array:
	var ids: Array = []
	for event in EventDB.all_events():
		ids.append(String((event as Dictionary).get("id", "")))
	return ids


static func _known_ending_ids() -> Array:
	var ids: Array = []
	for ending in EventDB.all_endings():
		ids.append(String((ending as Dictionary).get("id", "")))
	return ids
