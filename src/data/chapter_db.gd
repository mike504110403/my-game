class_name ChapterDB
extends RefCounted
## ChapterDB — loads data/chapters.json, the prewritten "手記" (chronicle)
## reading screen's data (ADR 0007: docs/adr/0007-prewritten-chronicle.md).
## Self-contained the way MemoryTree/HeirloomVault are (own JSON load +
## validate, no autoload dependency) EXCEPT for one deliberate coupling:
## unlock-condition ids and paragraph event_ids must be checked against
## EventDB's real event/ending ids (the brief requires "解鎖條件引用的 event
## id/ending id 真實存在" to be caught at validate time, and a fake reference
## can only be judged fake against the real id set). Rather than reach for
## the EventDB autoload internally — which would make this class untestable
## against a synthetic fixture id set, unlike every other check here —
## validate_data()/validate() take the known id sets as explicit
## parameters. Every production call site (scenes/main_menu.gd's start
## gate, scenes/chronicle.gd) supplies them from the real EventDB autoload;
## tests supply a synthetic fixture list directly.
##
## Chapter schema:
##   {id, title_key, art(optional, may be ""), unlock, paragraphs:[paragraph]}
##   unlock: {type:"events_any", ids:[event_id,...]} — unlocked once the
##           player has visited ANY of `ids` in some run, ever (see
##           SaveStore's "visited_events" field)
##         | {type:"ending", id:ending_id} — unlocked once the player has
##           reached `id` as a run's outcome at least once (SaveStore's
##           "achieved_endings" field)
##   paragraph: {event_id, text_key} — event_id is ADR 0007's reserved
##     "segment bound to an event id" upgrade field for a future "assemble
##     from the player's actual run" version; this wave only stores and
##     validates it (must name a real EVENT id — never an ending id, since a
##     chapter's prose is written around story beats the player lived
##     through, not the ending screen; the simplest reading of an otherwise
##     underspecified field per the brief's "拿不準的選最簡單的" guidance),
##     never reads it for assembly logic.
##
## Public API:
##   get_chapter(id) -> Dictionary             (deep copy; safe to mutate)
##   all_chapters() -> Array                    (deep copies, file order)
##   is_chapter_unlocked(id, visited_events, achieved_endings) -> bool
##   ChapterDB.is_unlocked(chapter, visited_events, achieved_endings) -> bool
##     (static, pure — the seam unlock-logic tests drive directly against a
##     hand-built chapter dict, no _load()/instance state involved)
##   validate_data(known_event_ids, known_ending_ids) -> Array[String]
##     (schema + structural + id-existence; safe against an exported build —
##     everything it reads ships in the .pck, same guarantee EventDB.
##     validate_data()'s doc comment makes)
##   validate_translations() -> Array[String]   (dev-time only: strings.csv
##     vs. compiled .translation, same split rationale as EventDB/
##     MemoryTree/HeirloomVault)
##   validate(known_event_ids, known_ending_ids) -> Array[String]
##     (union of the two above, for tests/dev tooling)
##   reload() -> void

const DEFAULT_PATH := "res://data/chapters.json"
const ART_DIR := "res://assets/art/events/"

const UNLOCK_EVENTS_ANY := "events_any"
const UNLOCK_ENDING := "ending"
const ALLOWED_UNLOCK_TYPES: Array[String] = [UNLOCK_EVENTS_ANY, UNLOCK_ENDING]

var _path: String
var _chapters: Dictionary = {}
var _chapter_order: Array = []
var _load_errors: Array = []
var _loaded := false


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


func get_chapter(id: String) -> Dictionary:
	_load()
	var chapter: Dictionary = _chapters.get(id, {})
	return chapter.duplicate(true)


func all_chapters() -> Array:
	_load()
	var out: Array = []
	for id in _chapter_order:
		out.append((_chapters[id] as Dictionary).duplicate(true))
	return out


func is_chapter_unlocked(id: String, visited_events: Array, achieved_endings: Array) -> bool:
	var chapter := get_chapter(id)
	if chapter.is_empty():
		return false
	return ChapterDB.is_unlocked(chapter, visited_events, achieved_endings)


## Pure unlock evaluation — see the class header's seam note. visited_events/
## achieved_endings are read via .has() (String equality), matching
## SaveStore's set-like array convention for those two fields.
static func is_unlocked(chapter: Dictionary, visited_events: Array, achieved_endings: Array) -> bool:
	var unlock: Variant = chapter.get("unlock", null)
	if not (unlock is Dictionary):
		return false
	var unlock_dict: Dictionary = unlock
	match String(unlock_dict.get("type", "")):
		UNLOCK_EVENTS_ANY:
			for id_v in (unlock_dict.get("ids", []) as Array):
				if visited_events.has(String(id_v)):
					return true
			return false
		UNLOCK_ENDING:
			return achieved_endings.has(String(unlock_dict.get("id", "")))
		_:
			return false


func reload() -> void:
	_loaded = false
	_chapters.clear()
	_chapter_order.clear()
	_load_errors.clear()
	_load()


## Schema + structural + id-existence validation. known_event_ids/
## known_ending_ids are the real EventDB event/ending id sets (or a test
## fixture's) — see the class header for why they're explicit parameters
## rather than an internal EventDB lookup. Never reads translations/
## strings.csv (see validate_translations() for that, dev-only). Returns an
## array of human-readable error strings; empty == legal.
func validate_data(known_event_ids: Array, known_ending_ids: Array) -> Array:
	_load()
	var errors: Array = []
	errors.append_array(_load_errors)

	if _chapter_order.is_empty():
		errors.append("chapters: no chapters loaded from %s" % _path)
		return errors

	for id in _chapter_order:
		var chapter: Dictionary = _chapters[id]
		var where := "chapter '%s'" % id

		if String(chapter.get("title_key", "")) == "":
			errors.append("%s: missing title_key" % where)

		var art := String(chapter.get("art", ""))
		if art != "" and not ResourceLoader.exists("%s%s.png" % [ART_DIR, art]):
			errors.append("%s: art '%s' does not exist at %s%s.png" % [where, art, ART_DIR, art])

		_validate_unlock(errors, where, chapter.get("unlock", null), known_event_ids, known_ending_ids)
		_validate_paragraphs(errors, where, chapter.get("paragraphs", null), known_event_ids)

	return errors


## Validates translation completeness: title_key + every paragraph's
## text_key against translations/strings.csv. Dev-time only — see
## validate_data()'s doc comment / EventDB.validate_translations()'s for the
## exported-build rationale this split exists for. Returns an array of
## human-readable error strings; empty == legal.
func validate_translations() -> Array:
	_load()
	var errors: Array = []
	TranslationCheck.validate_keys(_collect_translation_keys(), errors)
	return errors


## Union of validate_data() and validate_translations() for callers that
## want "is everything legal" in one call (tests, dev tooling). Production
## code should reach for validate_data() specifically — see its doc comment
## for why main_menu.gd's start gate must never depend on this wider check.
func validate(known_event_ids: Array, known_ending_ids: Array) -> Array:
	var errors := validate_data(known_event_ids, known_ending_ids)
	errors.append_array(validate_translations())
	return errors


# ---------------------------------------------------------------------------
# Internal: loading
# ---------------------------------------------------------------------------

func _load() -> void:
	if _loaded:
		return
	_chapters.clear()
	_chapter_order.clear()
	_load_errors.clear()

	var raw: Array = JsonArrayLoader.load_array(_path, "chapters", _load_errors)
	for i in range(raw.size()):
		var where := "chapters[%d]" % i
		var entry: Variant = raw[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var chapter: Dictionary = entry
		var id := String(chapter.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _chapters.has(id):
			_load_errors.append("%s: duplicate id '%s', dropped" % [where, id])
			continue
		_chapters[id] = chapter
		_chapter_order.append(id)

	_loaded = true


# ---------------------------------------------------------------------------
# Internal: validation
# ---------------------------------------------------------------------------

func _validate_unlock(errors: Array, where: String, unlock: Variant, known_event_ids: Array, known_ending_ids: Array) -> void:
	if not (unlock is Dictionary) or (unlock as Dictionary).is_empty():
		errors.append("%s unlock: must be a non-empty dictionary" % where)
		return
	var unlock_dict: Dictionary = unlock
	var type := String(unlock_dict.get("type", ""))
	if not ALLOWED_UNLOCK_TYPES.has(type):
		errors.append("%s unlock: type must be one of %s (got '%s')" % [where, str(ALLOWED_UNLOCK_TYPES), type])
		return

	if type == UNLOCK_EVENTS_ANY:
		var ids: Variant = unlock_dict.get("ids", null)
		if not (ids is Array) or (ids as Array).is_empty():
			errors.append("%s unlock: 'events_any' requires a non-empty 'ids' array" % where)
			return
		for id_v in (ids as Array):
			var event_id := String(id_v)
			if event_id == "" or not known_event_ids.has(event_id):
				errors.append("%s unlock: events_any id '%s' does not exist" % [where, event_id])
	elif type == UNLOCK_ENDING:
		var ending_id := String(unlock_dict.get("id", ""))
		if ending_id == "" or not known_ending_ids.has(ending_id):
			errors.append("%s unlock: ending id '%s' does not exist" % [where, ending_id])


func _validate_paragraphs(errors: Array, where: String, paragraphs: Variant, known_event_ids: Array) -> void:
	if not (paragraphs is Array) or (paragraphs as Array).is_empty():
		errors.append("%s: paragraphs must be a non-empty array" % where)
		return
	for i in range((paragraphs as Array).size()):
		var p_where := "%s paragraphs[%d]" % [where, i]
		var entry: Variant = (paragraphs as Array)[i]
		if not (entry is Dictionary):
			errors.append("%s: not a dictionary" % p_where)
			continue
		var paragraph: Dictionary = entry
		var event_id := String(paragraph.get("event_id", ""))
		if event_id == "":
			errors.append("%s: missing event_id" % p_where)
		elif not known_event_ids.has(event_id):
			errors.append("%s: event_id '%s' does not exist" % [p_where, event_id])
		if String(paragraph.get("text_key", "")) == "":
			errors.append("%s: missing text_key" % p_where)


func _collect_translation_keys() -> Array:
	var keys: Array = []
	for id in _chapter_order:
		var chapter: Dictionary = _chapters[id]
		if String(chapter.get("title_key", "")) != "":
			keys.append(chapter["title_key"])
		var paragraphs: Variant = chapter.get("paragraphs", null)
		if paragraphs is Array:
			for p in (paragraphs as Array):
				if p is Dictionary and String((p as Dictionary).get("text_key", "")) != "":
					keys.append((p as Dictionary)["text_key"])
	return keys
