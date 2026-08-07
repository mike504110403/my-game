extends Control
## Event scene (P1; peek UI added P2b; centered card + resource-change
## feedback added in the ui-card-redesign wave) — thin UI over
## src/events/event_state.gd, driven by the current run (EventState.active).
## All game rules live in EventState; this script only renders state,
## forwards button presses, and — once the run reaches an ending —
## transitions to the ending scene. All player-visible strings go through
## tr(key); no hardcoded literals.
##
## P2b peek: each selectable (visible+enabled) choice gets a "peek" button
## showing the run's remaining foresight_charges, hidden once they hit 0 —
## charges are a run-wide resource (not per-choice), so every peek button on
## screen shows the same current count and the whole choices row is rebuilt
## after a successful peek to keep them all in sync.
##
## ui-card-redesign: node paths moved one level deeper, under a new "Card"
## PanelContainer (see event.tscn) that centers the parchment card on
## screen — every $Layout/... path below became $Card/Layout/....
##
## Resource-change feedback (FeedbackLabel): shows the ACTUAL clamped deltas
## from the choice just taken (EventState.choose()'s "applied" dict — see
## that method's design note), never the choice's raw declared effects, so
## a SAN hit that got clamped to less than its face value is reported
## honestly. _last_applied is held across _refresh() calls so the feedback
## from a choice stays visible on the event card it leads to, until the
## NEXT choice overwrites it (or clears it, if that choice had no delta).
## _format_feedback() is a pure function (Dictionary in, String out) so
## tests can drive it directly without touching the scene tree.

const EventState := preload("res://src/events/event_state.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"
const ART_DIR := "res://assets/art/events/"
const LOSS_COLOR := "#8b1a1a"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _hp_label: Label = $Card/Layout/ResourceRow/HPLabel
@onready var _san_label: Label = $Card/Layout/ResourceRow/SANLabel
@onready var _items_label: Label = $Card/Layout/ResourceRow/ItemsLabel
@onready var _feedback_label: RichTextLabel = $Card/Layout/FeedbackLabel
@onready var _art: TextureRect = $Card/Layout/EventArt
@onready var _text_label: Label = $Card/Layout/TextLabel
@onready var _choices_container: VBoxContainer = $Card/Layout/ChoicesContainer
@onready var _peek_summary_label: Label = $Card/Layout/PeekSummaryLabel

var _state: EventState
## The most recent choose()'s "applied" dict; {} before the run's first
## choice, which is exactly when the feedback label must start hidden.
var _last_applied: Dictionary = {}


func _ready() -> void:
	_load_background()
	_state = EventState.active
	if _state == null:
		# Defensive: this scene should only ever be reached via main_menu.gd's
		# hand-off, which always sets EventState.active first — same defense-
		# in-depth as the pre-pivot reward scene's active-run null handling.
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return
	_refresh()


func _load_background() -> void:
	if ResourceLoader.exists(BACKGROUND_PATH):
		_background.texture = load(BACKGROUND_PATH)
	else:
		push_error("Event background missing: %s" % BACKGROUND_PATH)
		_background.visible = false


func _refresh() -> void:
	if _state.outcome() != "":
		get_tree().change_scene_to_file("res://scenes/ending.tscn")
		return

	var event: Dictionary = _state.current_event()
	if event.is_empty():
		# Defensive: outcome() is "" (not an ending) yet current_event() came
		# back empty — the run is pointed at an event id EventDB doesn't
		# have. EventDB.validate() at main_menu.gd's start gate should have
		# already caught this at data-load time; reaching it here means a
		# runtime data error slipped through, so bail out to the menu
		# instead of rendering a blank/broken event screen.
		push_error("EventState.current_event() is empty while outcome() is still \"\" — data error, returning to main menu")
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return

	_hp_label.text = tr("ui.event.hp") % [_state.hp(), _state.max_hp()]
	_san_label.text = tr("ui.event.san") % [_state.san(), _state.max_san()]
	_items_label.text = tr("ui.event.items") % _state.items().size()

	var feedback_text := _format_feedback(_last_applied)
	_feedback_label.visible = feedback_text != ""
	_feedback_label.text = "[center]%s[/center]" % feedback_text if feedback_text != "" else ""

	_load_art(String(event.get("art", "")))
	_text_label.text = tr(String(event.get("text_key", "")))
	_peek_summary_label.text = ""
	_rebuild_choices(event.get("choices", []))


## art empty or the file missing (e.g. a P3 event added without matching
## art yet) hides the TextureRect and logs a push_error instead of
## crashing — same defensive pattern as the old battle.gd's enemy sprite.
func _load_art(art_name: String) -> void:
	if art_name == "":
		_art.visible = false
		return
	var path := ART_DIR + art_name + ".png"
	if ResourceLoader.exists(path):
		_art.texture = load(path)
		_art.visible = true
	else:
		push_error("Event art missing for '%s': %s" % [art_name, path])
		_art.visible = false


## Only visible choices get a button; hidden ones (san_max gate) are skipped
## entirely rather than shown disabled — see EventState's gating design
## note. Disabled-but-visible choices show their locked_reason inline in the
## button label so the reason is always on-screen, not hidden behind a
## hover tooltip. Each row is an HBoxContainer so the P2b "peek" button (see
## class header) sits alongside its choice instead of on its own line.
func _rebuild_choices(choices: Array) -> void:
	for child in _choices_container.get_children():
		_choices_container.remove_child(child)
		child.queue_free()

	var charges := _state.foresight_charges()

	for i in range(choices.size()):
		var choice: Dictionary = choices[i]
		if not bool(choice.get("visible", true)):
			continue

		var enabled: bool = bool(choice.get("enabled", true))
		var label_text := tr(String(choice.get("text_key", "")))
		if not enabled:
			var reason := String(choice.get("locked_reason", ""))
			if reason != "":
				label_text = tr("ui.event.locked_suffix") % [label_text, tr(reason)]

		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

		var button := Button.new()
		button.text = label_text
		button.disabled = not enabled
		button.pressed.connect(_on_choice_pressed.bind(i))
		row.add_child(button)

		if enabled and charges > 0:
			var peek_button := Button.new()
			peek_button.text = tr("ui.event.peek_button") % charges
			peek_button.pressed.connect(_on_peek_pressed.bind(i))
			row.add_child(peek_button)

		_choices_container.add_child(row)


## Snapshots held items BEFORE choose() so an add_item effect for an item the
## player already carries can be told apart from a genuinely new pickup —
## EventState.choose()'s "applied" dict always reports added_item on an
## add_item effect (see EventState._apply_effects()'s design note), even
## when the item was already in the player's satchel, so a "Taken: X"
## feedback segment would otherwise show up for something that changed
## nothing.
func _on_choice_pressed(index: int) -> void:
	SFX.play("click")
	var items_before: Array[String] = _state.items()
	var result: Dictionary = _state.choose(index)
	if not result.get("ok", false):
		push_error("EventState.choose(%d) failed: %s" % [index, str(result.get("reason", ""))])
		return
	var applied: Dictionary = result.get("applied", {})
	var added_item := String(applied.get("added_item", ""))
	if added_item != "" and items_before.has(added_item):
		applied = applied.duplicate()
		applied["added_item"] = ""
	_last_applied = applied
	_play_result_sfx(_last_applied)
	_refresh()


func _on_peek_pressed(index: int) -> void:
	SFX.play("click")
	var result: Dictionary = _state.peek(index)
	if not result.get("ok", false):
		push_error("EventState.peek(%d) failed: %s" % [index, str(result.get("reason", ""))])
		return
	_peek_summary_label.text = _format_peek_summary(result.get("summary", {}))
	# Charges are a run-wide resource, not per-choice — rebuild every row so
	# all peek buttons' remaining-count labels stay in sync (and disappear
	# together once charges hit 0), not just the one just pressed.
	_rebuild_choices(_state.current_event().get("choices", []))


## Builds the peek summary text from EventState.peek()'s redacted-of-target
## summary dict (see that method's own doc comment for exactly what it
## does/doesn't reveal) — one tr()'d line per non-zero/non-empty field, plus
## exactly one "continues"/"may end" line for the transition kind.
func _format_peek_summary(summary: Dictionary) -> String:
	var lines: Array[String] = []

	var hp_delta := int(summary.get("hp_delta", 0))
	if hp_delta != 0:
		lines.append(tr("ui.event.peek_hp") % _signed(hp_delta))

	var san_delta := int(summary.get("san_delta", 0))
	if san_delta != 0:
		lines.append(tr("ui.event.peek_san") % _signed(san_delta))

	var add_item := String(summary.get("add_item", ""))
	if add_item != "":
		lines.append(tr("ui.event.peek_item_gain") % tr("item.%s.name" % add_item))

	var remove_item := String(summary.get("remove_item", ""))
	if remove_item != "":
		lines.append(tr("ui.event.peek_item_loss") % tr("item.%s.name" % remove_item))

	if bool(summary.get("sets_flag", false)):
		lines.append(tr("ui.event.peek_flag"))

	if String(summary.get("transition_type", "")) == "ending":
		lines.append(tr("ui.event.peek_ending"))
	else:
		lines.append(tr("ui.event.peek_goto"))

	return "\n".join(lines)


func _signed(value: int) -> String:
	return "+%d" % value if value > 0 else str(value)


## Pure assembly: EventState.choose()'s "applied" dict (the actual CLAMPED
## deltas — see EventState._apply_effects()'s design note, src/events/
## event_state.gd:424-462) in, one "·"-joined feedback line out. Reads
## applied's hp_delta/san_delta/added_item/removed_item only — never a
## choice's raw declared effects — so a SAN hit that got clamped down (e.g.
## san:-7 against 2 remaining SAN) is reported as the -2 that actually
## landed, not the -7 that was declared. A field whose value is zero/empty
## (untouched by this choice, whether the key is present with a zero/empty
## default or absent entirely — get()'s default covers both) contributes no
## segment; an applied dict with no real changes yields "" so the caller
## hides the label instead of showing an empty card.
func _format_feedback(applied: Dictionary) -> String:
	var segments: Array[String] = []

	var hp_delta := int(applied.get("hp_delta", 0))
	if hp_delta < 0:
		segments.append(_loss(tr("ui.event.feedback.hp_loss") % [-hp_delta]))
	elif hp_delta > 0:
		segments.append(tr("ui.event.feedback.hp_gain") % [hp_delta])

	var san_delta := int(applied.get("san_delta", 0))
	if san_delta < 0:
		segments.append(_loss(tr("ui.event.feedback.san_loss") % [-san_delta]))
	elif san_delta > 0:
		segments.append(tr("ui.event.feedback.san_gain") % [san_delta])

	var added_item := String(applied.get("added_item", ""))
	if added_item != "":
		segments.append(tr("ui.event.feedback.item_gained") % tr("item.%s.name" % added_item))

	var removed_item := String(applied.get("removed_item", ""))
	if removed_item != "":
		segments.append(_loss(tr("ui.event.feedback.item_lost") % tr("item.%s.name" % removed_item)))

	return " · ".join(segments)


## Wraps a loss segment in BBCode so it renders in the blood-red accent
## color on FeedbackLabel (a RichTextLabel with bbcode_enabled = true) —
## gains stay in the theme's default parchment-beige text color untouched.
func _loss(text: String) -> String:
	return "[color=%s]%s[/color]" % [LOSS_COLOR, text]


## Reads choose()'s "applied" dict (see EventState's design note) for the
## actual clamped hp/san deltas rather than diffing before/after stats here.
func _play_result_sfx(applied: Dictionary) -> void:
	if int(applied.get("hp_delta", 0)) < 0:
		SFX.play("hit")
	if int(applied.get("san_delta", 0)) < 0:
		SFX.play("san_loss")
