extends Control
## Event scene (P1; peek UI added P2b) — thin UI over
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

const EventState := preload("res://src/events/event_state.gd")

const BACKGROUND_PATH := "res://assets/art/bg/menu.png"
const ART_DIR := "res://assets/art/events/"

@onready var _background: TextureRect = $BackgroundTexture
@onready var _hp_label: Label = $Layout/ResourceRow/HPLabel
@onready var _san_label: Label = $Layout/ResourceRow/SANLabel
@onready var _items_label: Label = $Layout/ResourceRow/ItemsLabel
@onready var _art: TextureRect = $Layout/EventArt
@onready var _text_label: Label = $Layout/TextLabel
@onready var _choices_container: VBoxContainer = $Layout/ChoicesContainer
@onready var _peek_summary_label: Label = $Layout/PeekSummaryLabel

var _state: EventState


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


func _on_choice_pressed(index: int) -> void:
	SFX.play("click")
	var result: Dictionary = _state.choose(index)
	if not result.get("ok", false):
		push_error("EventState.choose(%d) failed: %s" % [index, str(result.get("reason", ""))])
		return
	_play_result_sfx(result.get("applied", {}))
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
		lines.append(tr("ui.event.peek_item_gain") % add_item)

	var remove_item := String(summary.get("remove_item", ""))
	if remove_item != "":
		lines.append(tr("ui.event.peek_item_loss") % remove_item)

	if bool(summary.get("sets_flag", false)):
		lines.append(tr("ui.event.peek_flag"))

	if String(summary.get("transition_type", "")) == "ending":
		lines.append(tr("ui.event.peek_ending"))
	else:
		lines.append(tr("ui.event.peek_goto"))

	return "\n".join(lines)


func _signed(value: int) -> String:
	return "+%d" % value if value > 0 else str(value)


## Reads choose()'s "applied" dict (see EventState's design note) for the
## actual clamped hp/san deltas rather than diffing before/after stats here.
func _play_result_sfx(applied: Dictionary) -> void:
	if int(applied.get("hp_delta", 0)) < 0:
		SFX.play("hit")
	if int(applied.get("san_delta", 0)) < 0:
		SFX.play("san_loss")
