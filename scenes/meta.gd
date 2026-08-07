extends Control
## Reincarnation ("輪迴") screen (P2b) — spends the "memory fragments"
## (flesh/mind/vision, ADR 0009 fragment economy) residue carried across
## runs on MemoryTree's skill tree, and manages HeirloomVault's equip
## loadout. Reached from main_menu.gd's "輪迴" button; Back returns there.
## All player-visible strings go through tr(key); no hardcoded literals.
##
## Fragment-economy adaptation (ADR 0009, meta-econ wave): this is a
## MINIMAL adaptation — meta.tscn's node structure is untouched (a proper
## tree-graph visualization is explicitly the next wave's job, per the
## brief). The pre-existing MemoryPointsLabel node is repurposed to show
## all three systems' balances in one line (see _refresh()); its scene
## path/name stays "MemoryPointsLabel" even though it's no longer showing a
## single memory-points scalar, so existing get_node() call sites (tests
## included) don't need to track a renamed node.
##
## UI anti-reentrancy (reward.gd lesson, per the brief): MemoryTree.buy()/
## HeirloomVault.equip()/unequip() already refuse a second call against the
## same already-applied state at the LOGIC layer (already_purchased/
## already_equipped/not_equipped) — this screen's buttons additionally
## disable themselves the instant they're pressed, before the logic call,
## so a rapid double-click can never even dispatch a second request.

const SaveStore := preload("res://src/meta/save_store.gd")
const MemoryTree := preload("res://src/meta/memory_tree.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"

## Test-only path injection for SaveStore — same discipline as
## scenes/main_menu.gd's / scenes/ending.gd's own `_test_save_path`.
static var _test_save_path := ""

@onready var _background: TextureRect = $BackgroundTexture
@onready var _title_label: Label = $Layout/TitleLabel
@onready var _memory_points_label: Label = $Layout/StatsRow/MemoryPointsLabel
@onready var _runs_completed_label: Label = $Layout/StatsRow/RunsCompletedLabel
@onready var _tree_title_label: Label = $Layout/ScrollContainer/ContentVBox/TreeTitleLabel
@onready var _tree_list: VBoxContainer = $Layout/ScrollContainer/ContentVBox/TreeList
@onready var _vault_title_label: Label = $Layout/ScrollContainer/ContentVBox/VaultTitleLabel
@onready var _vault_list: VBoxContainer = $Layout/ScrollContainer/ContentVBox/VaultList
@onready var _chronicle_button: Button = $Layout/ChronicleButton
@onready var _back_button: Button = $Layout/BackButton

var _store: SaveStore
var _tree: MemoryTree
var _vault: HeirloomVault
var _save: Dictionary

## ★ review fix F2: id of the tree node / heirloom whose SaveStore.save()
## call just failed (buy/equip/unequip each set this right before calling
## _refresh()), or "" the rest of the time. _rebuild_tree_list()/
## _rebuild_vault_list() check this to show a failure message on that one
## row instead of the button text their normal status logic would compute
## — and clear it the moment they've shown it, so it never survives past
## the single _refresh() call that reports the failure.
var _save_failed_id := ""


func _ready() -> void:
	_load_background()
	_title_label.text = tr("ui.meta.title")
	_tree_title_label.text = tr("ui.meta.tree_title")
	_vault_title_label.text = tr("ui.meta.vault_title")
	# Chronicle-engine wave (ADR 0007): entry into the "手記" reading screen.
	# Its own string keys live under ui.chronicle.* (not ui.meta.*) per the
	# brief — see scenes/chronicle.gd.
	_chronicle_button.text = tr("ui.chronicle.entry_button")
	_back_button.text = tr("ui.meta.back")

	_store = SaveStore.new() if _test_save_path == "" else SaveStore.new(_test_save_path)
	_tree = MemoryTree.new()
	_vault = HeirloomVault.new()
	_save = _store.load()

	_refresh()


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Meta background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _refresh() -> void:
	_memory_points_label.text = _format_fragment_balance(_save.get("fragments", {}))
	_runs_completed_label.text = tr("ui.meta.runs_completed") % int(_save.get("runs_completed", 0))
	_rebuild_tree_list()
	_rebuild_vault_list()


## Fragment economy (ADR 0009): one "label amount" pair per system, joined
## with a space — e.g. "血肉12 心神5 預視3" — via the same ui.meta.fragment.*
## + ui.meta.fragment_amount keys _format_cost() below uses for node prices.
func _format_fragment_balance(fragments: Dictionary) -> String:
	var parts: Array[String] = []
	for system in ["flesh", "mind", "vision"]:
		parts.append(tr("ui.meta.fragment_amount") % [tr(_fragment_label_key(system)), int(fragments.get(system, 0))])
	return " ".join(parts)


## Fragment economy (ADR 0009): a node's cost dictionary may span 1-3
## systems (skill_tree.json's "0 的系省略" convention — an absent system
## contributes nothing to the price) — renders only the systems the node
## actually costs, joined the same way _format_fragment_balance() joins a
## full three-system balance.
func _format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for system in ["flesh", "mind", "vision"]:
		if not cost.has(system):
			continue
		parts.append(tr("ui.meta.fragment_amount") % [tr(_fragment_label_key(system)), int(cost.get(system, 0))])
	return " ".join(parts)


func _fragment_label_key(system: String) -> String:
	match system:
		"flesh":
			return "ui.meta.fragment.flesh"
		"mind":
			return "ui.meta.fragment.mind"
		_:
			return "ui.meta.fragment.vision"


## One row per skill-tree node (all 12, regardless of status — see the
## brief's "技能樹 12 節點清單...狀態：已購/可購/鎖定"), each an
## HBoxContainer with an info Label and a status/action Button.
func _rebuild_tree_list() -> void:
	for child in _tree_list.get_children():
		_tree_list.remove_child(child)
		child.queue_free()

	var purchased: Dictionary = _save.get("purchased", {})

	for node in _tree.all_nodes():
		var id := String(node.get("id", ""))
		var row := HBoxContainer.new()

		var info_label := Label.new()
		info_label.text = "%s — %s" % [tr(String(node.get("name_key", ""))), tr(String(node.get("desc_key", "")))]
		row.add_child(info_label)

		var buy_button := Button.new()
		if bool(purchased.get(id, false)):
			buy_button.text = tr("ui.meta.node_status_purchased")
			buy_button.disabled = true
		elif _tree.can_buy(id, _save).get("ok", false):
			buy_button.text = _format_cost(node.get("cost", {}))
			buy_button.pressed.connect(_on_buy_pressed.bind(id, buy_button))
		else:
			buy_button.text = tr("ui.meta.node_status_locked")
			buy_button.disabled = true

		if id == _save_failed_id:
			buy_button.text = tr("ui.meta.save_failed")
			_save_failed_id = ""
		row.add_child(buy_button)

		_tree_list.add_child(row)


## One row per heirloom (all 3, regardless of ownership — see the brief's
## "傳承庫（3 件：未獲得顯示剪影名「???」...)"). slots = 1 + the tree's
## aggregated item_slot bonus.
func _rebuild_vault_list() -> void:
	for child in _vault_list.get_children():
		_vault_list.remove_child(child)
		child.queue_free()

	var slots := 1 + int(_tree.aggregate_effects(_save).get("item_slots", 0))
	var held: Array = _save.get("heirlooms", [])
	var equipped: Array = _save.get("equipped", [])

	for item in _vault.all_items():
		var id := String(item.get("id", ""))
		var row := HBoxContainer.new()
		var info_label := Label.new()
		var action_button := Button.new()

		if not held.has(id):
			info_label.text = tr("ui.meta.heirloom_unknown")
			action_button.visible = false
		else:
			info_label.text = "%s — %s" % [tr(String(item.get("name_key", ""))), tr(String(item.get("desc_key", "")))]
			if equipped.has(id):
				action_button.text = tr("ui.meta.unequip")
				action_button.pressed.connect(_on_unequip_pressed.bind(id, action_button))
			else:
				var check := _vault.can_equip(id, _save, slots)
				if check.get("ok", false):
					action_button.text = tr("ui.meta.equip")
					action_button.pressed.connect(_on_equip_pressed.bind(id, slots, action_button))
				else:
					action_button.text = _equip_denied_text(String(check.get("reason", "")))
					action_button.disabled = true

		if id == _save_failed_id:
			action_button.text = tr("ui.meta.save_failed")
			_save_failed_id = ""

		row.add_child(info_label)
		row.add_child(action_button)
		_vault_list.add_child(row)


## Only "no_free_slots" and "already_equipped" are reachable through this
## screen's own flow (equip is only offered for owned-but-unequipped items,
## via can_equip() itself — see _rebuild_vault_list() above); the fallback
## covers can_equip()'s other reasons ("not_owned"/"unknown_heirloom")
## defensively even though this UI never constructs a state that could
## trigger them.
func _equip_denied_text(reason: String) -> String:
	if reason == "already_equipped":
		return tr("ui.meta.equip_denied_already_equipped")
	return tr("ui.meta.equip_denied_no_free_slots")


## ★ review fix F2: MemoryTree.buy() mutates `_save` in memory (deducting
## points, marking purchased) BEFORE this ever touches disk — a SaveStore
## write failure after that point used to be silently discarded, leaving
## the UI showing a purchase that was never actually persisted (a later
## reload would revert it, but the player had no way to know that until
## then). On a save failure, `_save` is reloaded from disk (discarding the
## in-memory mutation MemoryTree.buy() just made) so the refreshed UI
## matches what's actually on disk, and that row shows a failure message.
func _on_buy_pressed(id: String, button: Button) -> void:
	button.disabled = true
	SFX.play("click")
	var result := _tree.buy(id, _save)
	if not result.get("ok", false):
		push_error("MemoryTree.buy(%s) failed: %s" % [id, str(result.get("reason", ""))])
		return
	if not _store.save(_save):
		push_error("MemoryTree.buy(%s): SaveStore.save() failed, reverting in-memory state to match disk" % id)
		_save = _store.load()
		_save_failed_id = id
		_refresh()
		return
	_refresh()


## See _on_buy_pressed()'s doc comment — same save-failure discipline.
func _on_equip_pressed(id: String, slots: int, button: Button) -> void:
	button.disabled = true
	SFX.play("click")
	var result := _vault.equip(id, _save, slots)
	if not result.get("ok", false):
		push_error("HeirloomVault.equip(%s) failed: %s" % [id, str(result.get("reason", ""))])
		return
	if not _store.save(_save):
		push_error("HeirloomVault.equip(%s): SaveStore.save() failed, reverting in-memory state to match disk" % id)
		_save = _store.load()
		_save_failed_id = id
		_refresh()
		return
	_refresh()


## See _on_buy_pressed()'s doc comment — same save-failure discipline.
func _on_unequip_pressed(id: String, button: Button) -> void:
	button.disabled = true
	SFX.play("click")
	var result := _vault.unequip(id, _save)
	if not result.get("ok", false):
		push_error("HeirloomVault.unequip(%s) failed: %s" % [id, str(result.get("reason", ""))])
		return
	if not _store.save(_save):
		push_error("HeirloomVault.unequip(%s): SaveStore.save() failed, reverting in-memory state to match disk" % id)
		_save = _store.load()
		_save_failed_id = id
		_refresh()
		return
	_refresh()


func _on_chronicle_pressed() -> void:
	SFX.play("click")
	get_tree().change_scene_to_file("res://scenes/chronicle.tscn")


func _on_back_pressed() -> void:
	SFX.play("click")
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
