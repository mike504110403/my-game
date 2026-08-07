extends Control
## Reincarnation ("輪迴") screen (P2b) — spends the "memory fragments"
## (flesh/mind/vision, ADR 0009 fragment economy) residue carried across
## runs on MemoryTree's skill tree, and manages HeirloomVault's equip
## loadout. Reached from main_menu.gd's "輪迴" button; Back returns there.
## All player-visible strings go through tr(key); no hardcoded literals.
##
## Tree-UI wave (meta-tree-ui brief): the skill tree is now an image-based
## graph — one TextureRect-backed icon Button per node, grouped into three
## vertical branch columns (body/mind/reinc, derived from each node id's
## "<branch>_<n>" prefix — data-driven, not a hardcoded id list) and joined
## by Line2D connectors that mirror skill_tree.json's `requires` edges.
## Node layout is computed purely from ICON_SIZE/NODE_STEP/COLUMN_WIDTH
## constants (not measured off an actual container layout pass), so it's
## correct synchronously at _ready() with no `await` needed — the existing
## test harness drives scenes via `propagate_call("_ready")`, which does not
## wait out coroutines.
##
## Node visual state (purchased/buyable/locked) is decided by the pure,
## independently-callable `Meta.node_visual_state()` static function (the
## brief's seam requirement) — it only reads MemoryTree.can_buy()'s result
## and `save.purchased`, no scene-tree access, so tests can call it directly
## against a bare MemoryTree + save dict.
##
## Clicking any node (purchased, buyable, or locked) selects it and refreshes
## the detail panel (name/desc/full cost/insufficient-fragment shortfall via
## MemoryTree.missing_for(), color per game_theme's blood-red accent — same
## hex event.gd's LOSS_COLOR uses); only the detail panel's buy button's
## enabled state depends on affordability, per the brief.

const SaveStore := preload("res://src/meta/save_store.gd")
const MemoryTree := preload("res://src/meta/memory_tree.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"
const SKILL_ICON_DIR := "res://assets/art/skill_tree/"

## Tree-graph visual parameters (brief: "自行取捨但要在回報列出關鍵值").
const ICON_SIZE := 88.0
const NODE_STEP := 132.0
const COLUMN_WIDTH := 150.0
const NODE_BORDER_WIDTH := 3

## Blood-red accent — same value as game_theme.tres's Button hover/pressed
## font color and event.gd's LOSS_COLOR ("#8b1a1a"), not a new color.
const NODE_BORDER_COLOR := Color(0.545098, 0.101961, 0.101961, 1)
const NODE_BORDER_COLOR_HEX := "#8b1a1a"
const NODE_MODULATE_LOCKED := Color(0.42, 0.42, 0.42, 1)
const NODE_MODULATE_NORMAL := Color(1, 1, 1, 1)
const CONNECTOR_COLOR_ACTIVE := NODE_BORDER_COLOR
const CONNECTOR_COLOR_INACTIVE := Color(0.4, 0.36, 0.34, 1)

## Card panel chrome — same bg/border values as event.tscn's
## StyleBoxFlat_card (the event-card redesign this screen aligns with), not
## newly invented colors.
const CARD_BG_COLOR := Color(0.168627, 0.141176, 0.12549, 1)
const CARD_BORDER_COLOR := Color(0.101961, 0.082353, 0.070588, 1)

const BRANCH_ORDER: Array[String] = ["body", "mind", "reinc"]

## Test-only path injection for SaveStore — same discipline as
## scenes/main_menu.gd's / scenes/ending.gd's own `_test_save_path`.
static var _test_save_path := ""

@onready var _background: TextureRect = $BackgroundTexture
@onready var _title_label: Label = $Layout/TitleLabel
@onready var _flesh_icon: TextureRect = $Layout/StatsRow/FleshIcon
@onready var _flesh_amount_label: Label = $Layout/StatsRow/FleshAmountLabel
@onready var _mind_icon: TextureRect = $Layout/StatsRow/MindIcon
@onready var _mind_amount_label: Label = $Layout/StatsRow/MindAmountLabel
@onready var _vision_icon: TextureRect = $Layout/StatsRow/VisionIcon
@onready var _vision_amount_label: Label = $Layout/StatsRow/VisionAmountLabel
@onready var _runs_completed_label: Label = $Layout/StatsRow/RunsCompletedLabel
@onready var _tree_title_label: Label = $Layout/ScrollContainer/ContentVBox/TreeTitleLabel
@onready var _body_column: Control = $Layout/ScrollContainer/ContentVBox/TreeArea/BodyColumn
@onready var _mind_column: Control = $Layout/ScrollContainer/ContentVBox/TreeArea/MindColumn
@onready var _reinc_column: Control = $Layout/ScrollContainer/ContentVBox/TreeArea/ReincColumn
@onready var _detail_panel: PanelContainer = $Layout/ScrollContainer/ContentVBox/DetailPanel
@onready var _detail_name_label: Label = $Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailNameLabel
@onready var _detail_desc_label: Label = $Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailDescLabel
@onready var _detail_cost_label: Label = $Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailCostLabel
@onready var _detail_missing_label: RichTextLabel = $Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailMissingLabel
@onready var _detail_buy_button: Button = $Layout/ScrollContainer/ContentVBox/DetailPanel/DetailVBox/DetailBuyButton
@onready var _vault_title_label: Label = $Layout/ScrollContainer/ContentVBox/VaultTitleLabel
@onready var _vault_list: VBoxContainer = $Layout/ScrollContainer/ContentVBox/VaultList
@onready var _chronicle_button: Button = $Layout/ChronicleButton
@onready var _back_button: Button = $Layout/BackButton

var _store: SaveStore
var _tree: MemoryTree
var _vault: HeirloomVault
var _save: Dictionary

var _columns_by_branch: Dictionary = {}
## id -> Button (the clickable node icon), rebuilt every _rebuild_tree_area().
var _node_buttons: Dictionary = {}
## id -> node Dictionary (from MemoryTree.all_nodes()), rebuilt alongside
## _node_buttons — the detail panel's data source (avoids re-querying
## _tree.all_nodes() on every selection).
var _node_by_id: Dictionary = {}
## Currently selected node id ("" = nothing selected yet — detail panel
## shows the hint placeholder).
var _selected_node_id := ""
## Id of the node icon the mouse is currently over ("" = none) — only a
## "buyable" node's hover shows the blood-red border (brief: "可購（全彩、
## hover 血紅）"); a "locked" node's dimmed modulate does not react to hover.
var _hovered_node_id := ""

var _node_border_style: StyleBoxFlat
var _node_no_border_style: StyleBoxFlat
var _card_style: StyleBoxFlat

## ★ review fix F2: id of the tree node / heirloom whose SaveStore.save()
## call just failed (buy/equip/unequip each set this right before calling
## _refresh()), or "" the rest of the time. _refresh_detail_panel()/
## _rebuild_vault_list() check this to show a failure message on that one
## row instead of the button text their normal status logic would compute
## — and clear it the moment they've shown it, so it never survives past
## the single _refresh() call that reports the failure.
var _save_failed_id := ""


func _ready() -> void:
	_columns_by_branch = {"body": _body_column, "mind": _mind_column, "reinc": _reinc_column}
	_node_border_style = _build_node_style(true)
	_node_no_border_style = _build_node_style(false)
	_card_style = _build_card_style()

	_load_background()
	_title_label.text = tr("ui.meta.title")
	_tree_title_label.text = tr("ui.meta.tree_title")
	_vault_title_label.text = tr("ui.meta.vault_title")
	# Chronicle-engine wave (ADR 0007): entry into the "手記" reading screen.
	# Its own string keys live under ui.chronicle.* (not ui.meta.*) per the
	# brief — see scenes/chronicle.gd.
	_chronicle_button.text = tr("ui.chronicle.entry_button")
	_back_button.text = tr("ui.meta.back")
	_detail_panel.add_theme_stylebox_override("panel", _card_style)

	_flesh_icon.texture = load(SKILL_ICON_DIR + "fragment_flesh.png")
	_mind_icon.texture = load(SKILL_ICON_DIR + "fragment_mind.png")
	_vision_icon.texture = load(SKILL_ICON_DIR + "fragment_vision.png")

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
	_refresh_stats_row()
	_rebuild_tree_area()
	_refresh_detail_panel()
	_rebuild_vault_list()


func _refresh_stats_row() -> void:
	var fragments: Dictionary = _save.get("fragments", {})
	_flesh_amount_label.text = tr("ui.meta.fragment_amount") % [tr(_fragment_label_key("flesh")), int(fragments.get("flesh", 0))]
	_mind_amount_label.text = tr("ui.meta.fragment_amount") % [tr(_fragment_label_key("mind")), int(fragments.get("mind", 0))]
	_vision_amount_label.text = tr("ui.meta.fragment_amount") % [tr(_fragment_label_key("vision")), int(fragments.get("vision", 0))]
	_runs_completed_label.text = tr("ui.meta.runs_completed") % int(_save.get("runs_completed", 0))


## Fragment economy (ADR 0009): a node's cost dictionary may span 1-3
## systems (skill_tree.json's "0 的系省略" convention — an absent system
## contributes nothing to the price) — renders only the systems the node
## actually costs, joined with a space via the same ui.meta.fragment.* +
## ui.meta.fragment_amount keys _refresh_stats_row() uses for balances.
func _format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for system in ["flesh", "mind", "vision"]:
		if not cost.has(system):
			continue
		parts.append(tr("ui.meta.fragment_amount") % [tr(_fragment_label_key(system)), int(cost.get(system, 0))])
	return " ".join(parts)


## Same join discipline as _format_cost(), but over MemoryTree.missing_for()'s
## per-system shortfall dict (already contains only the short systems).
func _format_missing(missing: Dictionary) -> String:
	var parts: Array[String] = []
	for system in ["flesh", "mind", "vision"]:
		if not missing.has(system):
			continue
		parts.append(tr("ui.meta.fragment_amount") % [tr(_fragment_label_key(system)), int(missing.get(system, 0))])
	return " ".join(parts)


func _fragment_label_key(system: String) -> String:
	match system:
		"flesh":
			return "ui.meta.fragment.flesh"
		"mind":
			return "ui.meta.fragment.mind"
		_:
			return "ui.meta.fragment.vision"


## Pure three-state classifier (the brief's testable seam): "purchased" /
## "buyable" / "locked" (both insufficient_fragments and requires_not_met
## collapse into "locked" — the brief's three VISUAL states — the detail
## panel distinguishes the two reasons separately via missing_for()/
## can_buy()'s own reason string). Takes a MemoryTree instance + save dict
## only — no scene-tree access — so it's callable standalone from tests.
static func node_visual_state(tree: MemoryTree, id: String, save: Dictionary) -> String:
	var purchased: Dictionary = save.get("purchased", {})
	if bool(purchased.get(id, false)):
		return "purchased"
	if tree.can_buy(id, save).get("ok", false):
		return "buyable"
	return "locked"


## Rebuilds the entire three-column tree graph from MemoryTree.all_nodes(),
## grouped by branch (each node id's "<branch>_<n>" prefix — data-driven,
## matches skill_tree.json's body_*/mind_*/reinc_* convention, not a
## hardcoded id list). Node position within a column is a pure function of
## its index (ICON_SIZE/NODE_STEP/COLUMN_WIDTH) so it never needs to measure
## an actual layout pass.
func _rebuild_tree_area() -> void:
	var groups := _group_nodes_by_branch(_tree.all_nodes())
	_node_buttons.clear()
	_node_by_id.clear()

	for branch in BRANCH_ORDER:
		var column: Control = _columns_by_branch[branch]
		_clear_children(column)
		_populate_column(column, groups.get(branch, []))


func _group_nodes_by_branch(nodes: Array) -> Dictionary:
	var groups := {}
	for node in nodes:
		var id := String(node.get("id", ""))
		var branch := id.split("_")[0]
		if not groups.has(branch):
			groups[branch] = []
		(groups[branch] as Array).append(node)
	return groups


func _populate_column(column: Control, nodes: Array) -> void:
	var height := 0.0
	if not nodes.is_empty():
		height = float(nodes.size() - 1) * NODE_STEP + ICON_SIZE
	column.custom_minimum_size = Vector2(COLUMN_WIDTH, height)

	# Connectors are added FIRST so later sibling icon buttons draw on top of
	# the line endpoints (a continuous-looking chain, per the brief's
	# "節點間畫連線表現 requires 前置關係"). mouse_filter = ignore so the
	# overlay never blocks node clicks.
	var connectors := Control.new()
	connectors.name = "Connectors"
	connectors.mouse_filter = Control.MOUSE_FILTER_IGNORE
	connectors.anchor_right = 1.0
	connectors.anchor_bottom = 1.0
	column.add_child(connectors)

	for i in range(nodes.size()):
		var node: Dictionary = nodes[i]
		var id := String(node.get("id", ""))
		_node_by_id[id] = node
		var button := _build_node_button(node, i)
		column.add_child(button)
		_node_buttons[id] = button
		_apply_node_visual_state(id)

	_build_connectors(connectors, nodes)


func _build_node_button(node: Dictionary, index: int) -> Button:
	var id := String(node.get("id", ""))
	var button := Button.new()
	button.name = "NodeButton_%s" % id
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	button.position = Vector2((COLUMN_WIDTH - ICON_SIZE) / 2.0, float(index) * NODE_STEP)
	button.size = Vector2(ICON_SIZE, ICON_SIZE)
	button.pressed.connect(_on_node_pressed.bind(id))
	button.mouse_entered.connect(_on_node_hover.bind(id, true))
	button.mouse_exited.connect(_on_node_hover.bind(id, false))

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.anchor_right = 1.0
	icon.anchor_bottom = 1.0
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_path := "%s%s.png" % [SKILL_ICON_DIR, id]
	if ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	else:
		# Defensive: same discipline as event.gd's _load_art() for missing
		# event art — logs instead of crashing, leaves the TextureRect with
		# a null texture rather than hiding the (still clickable) node.
		push_error("Skill tree icon missing for '%s': %s" % [id, icon_path])
	button.add_child(icon)

	return button


## One Line2D per requires edge (from -> to), skipping any requires target
## outside this column (skill_tree.json's current data never crosses
## branches, but this stays defensive rather than assuming it never will).
## Named "Connector_<from>_<to>" — a concrete, countable scene-tree
## observation point tests can assert on (the brief's "連線存在性要有可測
## 觀察點" requirement) that goes to zero if this method (or its call from
## _populate_column()) is ever deleted.
func _build_connectors(connectors: Control, nodes: Array) -> void:
	var index_by_id := {}
	for i in range(nodes.size()):
		index_by_id[String(nodes[i].get("id", ""))] = i

	for i in range(nodes.size()):
		var node: Dictionary = nodes[i]
		var id := String(node.get("id", ""))
		var requires: Array = node.get("requires", [])
		for req_v in requires:
			var req_id := String(req_v)
			if not index_by_id.has(req_id):
				continue
			var from_index: int = index_by_id[req_id]
			var line := Line2D.new()
			line.name = "Connector_%s_%s" % [req_id, id]
			line.width = 3.0
			line.default_color = _connector_color(req_id, id)
			var center_x := COLUMN_WIDTH / 2.0
			line.points = PackedVector2Array([
				Vector2(center_x, float(from_index) * NODE_STEP + ICON_SIZE / 2.0),
				Vector2(center_x, float(i) * NODE_STEP + ICON_SIZE / 2.0),
			])
			connectors.add_child(line)


## A connector between two already-purchased nodes reads as an unbroken
## blood-red chain; anything else (either end still locked/buyable) stays a
## muted parchment-brown so the "completed path" reads at a glance.
func _connector_color(from_id: String, to_id: String) -> Color:
	var purchased: Dictionary = _save.get("purchased", {})
	if bool(purchased.get(from_id, false)) and bool(purchased.get(to_id, false)):
		return CONNECTOR_COLOR_ACTIVE
	return CONNECTOR_COLOR_INACTIVE


func _apply_node_visual_state(id: String) -> void:
	var button: Button = _node_buttons.get(id)
	if button == null:
		return
	var icon: TextureRect = button.get_node("Icon")
	var state := node_visual_state(_tree, id, _save)
	icon.modulate = NODE_MODULATE_LOCKED if state == "locked" else NODE_MODULATE_NORMAL
	var show_border := state == "purchased" or (state == "buyable" and _hovered_node_id == id)
	_apply_node_border(button, show_border)


func _apply_node_border(button: Button, show_border: bool) -> void:
	var style := _node_border_style if show_border else _node_no_border_style
	for style_name in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(style_name, style)


func _build_node_style(bordered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.set_border_width_all(NODE_BORDER_WIDTH if bordered else 0)
	style.border_color = NODE_BORDER_COLOR
	style.set_corner_radius_all(6)
	return style


## Same bg/border values as event.tscn's StyleBoxFlat_card (see CARD_BG_COLOR/
## CARD_BORDER_COLOR doc comments) — shared by the detail panel and every
## vault card (brief item 3: "維持列表但套新視覺（卡面 panel...)").
func _build_card_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_BG_COLOR
	style.border_color = CARD_BORDER_COLOR
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	return style


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _on_node_pressed(id: String) -> void:
	SFX.play("click")
	_selected_node_id = id
	_refresh_detail_panel()


func _on_node_hover(id: String, entered: bool) -> void:
	_hovered_node_id = id if entered else ""
	_apply_node_visual_state(id)


## Detail panel: name/desc/full cost always shown once a node is selected;
## the missing-fragments label is "" (hidden) unless MemoryTree.missing_for()
## reports a shortfall, in which case it shows the blood-red "還缺 X" text
## per the brief. The buy button is enabled only when can_buy() says ok;
## a requires_not_met node shows the "locked" label (distinct from a merely
## unaffordable one, which still reads "Purchase" but disabled, with its
## shortfall spelled out in the missing label instead).
func _refresh_detail_panel() -> void:
	if _selected_node_id == "" or not _node_by_id.has(_selected_node_id):
		_detail_name_label.text = tr("ui.meta.select_node_hint")
		_detail_desc_label.text = ""
		_detail_cost_label.text = ""
		_detail_missing_label.text = ""
		_detail_buy_button.text = tr("ui.meta.buy_button")
		_detail_buy_button.disabled = true
		return

	var node: Dictionary = _node_by_id[_selected_node_id]
	_detail_name_label.text = tr(String(node.get("name_key", "")))
	_detail_desc_label.text = tr(String(node.get("desc_key", "")))
	_detail_cost_label.text = _format_cost(node.get("cost", {}))

	var purchased: Dictionary = _save.get("purchased", {})
	if bool(purchased.get(_selected_node_id, false)):
		_detail_missing_label.text = ""
		_detail_buy_button.text = tr("ui.meta.node_status_purchased")
		_detail_buy_button.disabled = true
	else:
		var missing := _tree.missing_for(_selected_node_id, _save)
		if missing.is_empty():
			_detail_missing_label.text = ""
		else:
			_detail_missing_label.text = "[color=%s]%s[/color]" % [NODE_BORDER_COLOR_HEX, tr("ui.meta.missing_prefix") % _format_missing(missing)]

		var check := _tree.can_buy(_selected_node_id, _save)
		if check.get("ok", false):
			_detail_buy_button.text = tr("ui.meta.buy_button")
			_detail_buy_button.disabled = false
		elif String(check.get("reason", "")) == "requires_not_met":
			_detail_buy_button.text = tr("ui.meta.node_status_locked")
			_detail_buy_button.disabled = true
		else:
			_detail_buy_button.text = tr("ui.meta.buy_button")
			_detail_buy_button.disabled = true

	if _selected_node_id == _save_failed_id:
		_detail_buy_button.text = tr("ui.meta.save_failed")
		_detail_buy_button.disabled = true
		_save_failed_id = ""


## One row per heirloom (all 3, regardless of ownership — see the brief's
## "傳承庫（3 件：未獲得顯示剪影名「???」...)"), each wrapped in a PanelContainer
## card styled like the tree/event redesign (brief item 3). slots = 1 + the
## tree's aggregated item_slot bonus.
func _rebuild_vault_list() -> void:
	_clear_children(_vault_list)

	var slots := 1 + int(_tree.aggregate_effects(_save).get("item_slots", 0))
	var held: Array = _save.get("heirlooms", [])
	var equipped: Array = _save.get("equipped", [])

	for item in _vault.all_items():
		var id := String(item.get("id", ""))
		var card := PanelContainer.new()
		card.name = "VaultCard_%s" % id
		card.add_theme_stylebox_override("panel", _card_style)

		var row := HBoxContainer.new()
		row.name = "Row"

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
		card.add_child(row)
		_vault_list.add_child(card)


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
## matches what's actually on disk, and the detail panel's buy button shows
## a failure message.
func _on_detail_buy_pressed() -> void:
	if _selected_node_id == "":
		return
	var id := _selected_node_id
	_detail_buy_button.disabled = true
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


## See _on_detail_buy_pressed()'s doc comment — same save-failure discipline.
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


## See _on_detail_buy_pressed()'s doc comment — same save-failure discipline.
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
