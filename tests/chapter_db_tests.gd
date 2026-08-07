extends RefCounted
## Unit tests for src/data/chapter_db.gd (ChapterDB), run from
## tests/run_tests.gd. Chronicle-engine wave (ADR 0007).
##
## Seam: "純資料層，直接以字典/JSON 驅動測試" (brief) — every schema/
## structural test here drives ChapterDB against a scratch chapters.json
## fixture file written to user://, with a synthetic known_event_ids/
## known_ending_ids id set (never the live EventDB autoload), same
## fixture-file technique tests/main_menu_gate_tests.gd already uses for
## MemoryTree/HeirloomVault. The unlock-evaluation tests go one level purer
## still: ChapterDB.is_unlocked() is a static function that touches no
## loaded state at all, so those drive it directly against hand-built
## chapter dicts.
##
## One sanity test (_test_real_chapters_json_passes_validate) runs against
## the real res://data/chapters.json + the live EventDB autoload, proving
## the shipped placeholder content itself is legal end to end.

const ChapterDB := preload("res://src/data/chapter_db.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	_test_validate_data_passes_on_legal_fixture(check)
	_test_validate_rejects_duplicate_id(check)
	_test_validate_rejects_missing_title_key(check)
	_test_validate_rejects_unknown_unlock_type(check)
	_test_validate_rejects_events_any_empty_ids(check)
	_test_validate_rejects_events_any_fake_event_id(check)
	_test_validate_rejects_ending_fake_ending_id(check)
	_test_validate_rejects_empty_paragraphs(check)
	_test_validate_rejects_paragraph_fake_event_id(check)
	_test_validate_rejects_paragraph_missing_text_key(check)
	_test_validate_rejects_art_missing_file(check)
	_test_validate_data_passes_with_real_art_file(check)
	_test_validate_translations_flags_missing_key(check)
	_test_get_chapter_returns_independent_copy(check)
	_test_all_chapters_composition(check)
	_test_reload_smoke(check)
	_test_real_chapters_json_passes_validate(check)

	_test_is_unlocked_events_any_true_when_any_visited(check)
	_test_is_unlocked_events_any_false_when_none_visited(check)
	_test_is_unlocked_events_any_false_on_empty_visited(check)
	_test_is_unlocked_ending_true_when_achieved(check)
	_test_is_unlocked_ending_false_when_not_achieved(check)
	_test_is_unlocked_unknown_type_returns_false(check)
	_test_is_unlocked_missing_unlock_returns_false(check)
	_test_is_chapter_unlocked_unknown_chapter_returns_false(check)
	_test_is_chapter_unlocked_wraps_static_is_unlocked(check)


# ---------------------------------------------------------------------------
# Fixture plumbing (mirrors tests/main_menu_gate_tests.gd)
# ---------------------------------------------------------------------------

func _make_path(label: String) -> String:
	_path_counter += 1
	return "user://test_chapter_db_%s_%d_%d.json" % [label, Time.get_ticks_usec(), _path_counter]


func _write_chapters(path: String, chapters: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(chapters))
	f.close()


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists(path):
		dir.remove(path)


func _legal_chapter(id: String = "ch_fx_1") -> Dictionary:
	return {
		"id": id,
		"title_key": "chronicle.ch_01.title",
		"art": "",
		"unlock": {"type": "events_any", "ids": ["ev_fx_a"]},
		"paragraphs": [{"event_id": "ev_fx_a", "text_key": "chronicle.ch_01.p1"}],
	}


const KNOWN_EVENT_IDS: Array[String] = ["ev_fx_a", "ev_fx_b"]
const KNOWN_ENDING_IDS: Array[String] = ["ending_fx_good"]


# ---------------------------------------------------------------------------
# validate_data(): schema + structural + id-existence
# ---------------------------------------------------------------------------

func _test_validate_data_passes_on_legal_fixture(check: Callable) -> void:
	var path := _make_path("legal")
	_write_chapters(path, [_legal_chapter()])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	check.call(errors.is_empty(), "validate_data() reports no errors on a schema-legal fixture (got: %s)" % str(errors))
	_cleanup(path)


func _test_validate_rejects_duplicate_id(check: Callable) -> void:
	var path := _make_path("dup_id")
	_write_chapters(path, [_legal_chapter("ch_dup"), _legal_chapter("ch_dup")])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("duplicate id 'ch_dup'") != -1:
			found = true
	check.call(found, "validate_data() flags a duplicate chapter id")
	_cleanup(path)


func _test_validate_rejects_missing_title_key(check: Callable) -> void:
	var path := _make_path("no_title")
	var chapter := _legal_chapter()
	chapter.erase("title_key")
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("missing title_key") != -1:
			found = true
	check.call(found, "validate_data() flags a chapter missing title_key")
	_cleanup(path)


func _test_validate_rejects_unknown_unlock_type(check: Callable) -> void:
	var path := _make_path("bad_unlock_type")
	var chapter := _legal_chapter()
	chapter["unlock"] = {"type": "always", "ids": []}
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("unlock: type must be one of") != -1:
			found = true
	check.call(found, "validate_data() flags an unlock.type outside ('events_any'/'ending')")
	_cleanup(path)


func _test_validate_rejects_events_any_empty_ids(check: Callable) -> void:
	var path := _make_path("empty_ids")
	var chapter := _legal_chapter()
	chapter["unlock"] = {"type": "events_any", "ids": []}
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("requires a non-empty 'ids' array") != -1:
			found = true
	check.call(found, "validate_data() flags an events_any unlock with an empty ids array")
	_cleanup(path)


## Bad-data type 1/4 required by the brief: a fake event id referenced by
## an unlock condition.
func _test_validate_rejects_events_any_fake_event_id(check: Callable) -> void:
	var path := _make_path("fake_event_unlock")
	var chapter := _legal_chapter()
	chapter["unlock"] = {"type": "events_any", "ids": ["ev_does_not_exist"]}
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("events_any id 'ev_does_not_exist' does not exist") != -1:
			found = true
	check.call(found, "validate_data() flags an events_any unlock id that isn't a real event id")
	_cleanup(path)


## Bad-data type 2/4 required by the brief: a fake ending id referenced by
## an unlock condition.
func _test_validate_rejects_ending_fake_ending_id(check: Callable) -> void:
	var path := _make_path("fake_ending_unlock")
	var chapter := _legal_chapter()
	chapter["unlock"] = {"type": "ending", "id": "ending_does_not_exist"}
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("ending id 'ending_does_not_exist' does not exist") != -1:
			found = true
	check.call(found, "validate_data() flags an 'ending' unlock id that isn't a real ending id")
	_cleanup(path)


func _test_validate_rejects_empty_paragraphs(check: Callable) -> void:
	var path := _make_path("empty_paragraphs")
	var chapter := _legal_chapter()
	chapter["paragraphs"] = []
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("paragraphs must be a non-empty array") != -1:
			found = true
	check.call(found, "validate_data() flags a chapter with no paragraphs")
	_cleanup(path)


## Bad-data type 3/4: a fake event id referenced by a paragraph's event_id
## (distinct code path from the unlock-condition check above).
func _test_validate_rejects_paragraph_fake_event_id(check: Callable) -> void:
	var path := _make_path("fake_event_paragraph")
	var chapter := _legal_chapter()
	chapter["paragraphs"] = [{"event_id": "ev_does_not_exist", "text_key": "chronicle.ch_01.p1"}]
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("event_id 'ev_does_not_exist' does not exist") != -1:
			found = true
	check.call(found, "validate_data() flags a paragraph event_id that isn't a real event id")
	_cleanup(path)


func _test_validate_rejects_paragraph_missing_text_key(check: Callable) -> void:
	var path := _make_path("paragraph_no_text_key")
	var chapter := _legal_chapter()
	chapter["paragraphs"] = [{"event_id": "ev_fx_a"}]
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("missing text_key") != -1:
			found = true
	check.call(found, "validate_data() flags a paragraph missing text_key")
	_cleanup(path)


func _test_validate_rejects_art_missing_file(check: Callable) -> void:
	var path := _make_path("missing_art")
	var chapter := _legal_chapter()
	chapter["art"] = "ev_does_not_exist_as_a_file"
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	var found := false
	for e in errors:
		if String(e).find("art 'ev_does_not_exist_as_a_file' does not exist") != -1:
			found = true
	check.call(found, "validate_data() flags an art filename with no matching file under assets/art/events/")
	_cleanup(path)


## Positive counterpart to _test_validate_rejects_art_missing_file: a
## fixture chapter naming a real file that actually exists under
## assets/art/events/ (ev_dock.png, one of EventDB's real event art assets)
## must NOT be flagged — the success path had zero coverage before this.
func _test_validate_data_passes_with_real_art_file(check: Callable) -> void:
	var path := _make_path("real_art")
	var chapter := _legal_chapter()
	chapter["art"] = "ev_dock"
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_data(KNOWN_EVENT_IDS, KNOWN_ENDING_IDS)
	check.call(errors.is_empty(), "validate_data() reports no errors when art names a file that really exists under assets/art/events/ (got: %s)" % str(errors))
	_cleanup(path)


## Bad-data type 4/4 required by the brief: a "dead key" — a text_key with
## no row in translations/strings.csv. Mutation guard: if validate()/
## validate_translations() ever stops checking text_key existence, this
## goes red (acceptance criterion 3c).
func _test_validate_translations_flags_missing_key(check: Callable) -> void:
	var path := _make_path("dead_key")
	var chapter := _legal_chapter()
	chapter["title_key"] = "chronicle.ch_fx.title_does_not_exist_in_csv"
	_write_chapters(path, [chapter])
	var db := ChapterDB.new(path)
	var errors := db.validate_translations()
	var found := false
	for e in errors:
		if String(e).find("chronicle.ch_fx.title_does_not_exist_in_csv") != -1:
			found = true
	check.call(found, "validate_translations() flags a title_key with no strings.csv row")
	_cleanup(path)


func _test_get_chapter_returns_independent_copy(check: Callable) -> void:
	var path := _make_path("copy")
	_write_chapters(path, [_legal_chapter()])
	var db := ChapterDB.new(path)
	var a := db.get_chapter("ch_fx_1")
	a["title_key"] = "mutated"
	var b := db.get_chapter("ch_fx_1")
	check.call(String(b.get("title_key", "")) != "mutated", "get_chapter() returns an independent deep copy each call")
	_cleanup(path)


func _test_all_chapters_composition(check: Callable) -> void:
	var path := _make_path("composition")
	_write_chapters(path, [_legal_chapter("ch_fx_a"), _legal_chapter("ch_fx_b")])
	var db := ChapterDB.new(path)
	var all := db.all_chapters()
	var ids: Array = []
	for c in all:
		ids.append(String(c.get("id", "")))
	check.call(ids == ["ch_fx_a", "ch_fx_b"], "all_chapters() returns every chapter in file order (got %s)" % str(ids))
	_cleanup(path)


## Mutation guard: if reload() ever stops actually re-reading the file (e.g.
## an early-return no-op), this stays red — the fixture file is overwritten
## with a second chapter BETWEEN the two assertions, so a passing second
## assertion is only possible if reload() genuinely re-read disk.
func _test_reload_smoke(check: Callable) -> void:
	var path := _make_path("reload")
	_write_chapters(path, [_legal_chapter()])
	var db := ChapterDB.new(path)
	check.call(db.all_chapters().size() == 1, "reload smoke setup: 1 chapter loaded")
	_write_chapters(path, [_legal_chapter("ch_fx_1"), _legal_chapter("ch_fx_2")])
	db.reload()
	check.call(db.all_chapters().size() == 2, "reload() re-reads from disk (fixture file was overwritten with 2 chapters between assertions, now sees 2)")
	_cleanup(path)


## Sanity: the real, shipped res://data/chapters.json validates cleanly
## against the live EventDB autoload's real event/ending ids AND against
## strings.csv — proves the placeholder content itself (not just the
## engine) is legal.
func _test_real_chapters_json_passes_validate(check: Callable) -> void:
	var db_node = Engine.get_main_loop().root.get_node_or_null("EventDB")
	check.call(db_node != null, "real-content setup: EventDB autoload is reachable")
	if db_node == null:
		return

	var known_events: Array = []
	for event in (db_node.all_events() as Array):
		known_events.append(String((event as Dictionary).get("id", "")))
	var known_endings: Array = []
	for ending in (db_node.all_endings() as Array):
		known_endings.append(String((ending as Dictionary).get("id", "")))

	var db := ChapterDB.new()
	var errors := db.validate(known_events, known_endings)
	if not errors.is_empty():
		for e in errors:
			print("  ChapterDB.validate() error: %s" % e)
	check.call(errors.is_empty(), "the real data/chapters.json validates cleanly (schema + id-existence + translations)")
	check.call(db.all_chapters().size() >= 2, "the real data/chapters.json defines at least the 2 placeholder chapters this wave ships (got %d) -- this wave ships 2 chapters; more being added later is expected, not a regression" % db.all_chapters().size())


# ---------------------------------------------------------------------------
# ChapterDB.is_unlocked() / is_chapter_unlocked() — pure unlock evaluation
# ---------------------------------------------------------------------------

func _test_is_unlocked_events_any_true_when_any_visited(check: Callable) -> void:
	var chapter := {"unlock": {"type": "events_any", "ids": ["ev_a", "ev_b"]}}
	check.call(ChapterDB.is_unlocked(chapter, ["ev_x", "ev_b"], []), "is_unlocked(): 'events_any' unlocks when ANY listed id has been visited")


func _test_is_unlocked_events_any_false_when_none_visited(check: Callable) -> void:
	var chapter := {"unlock": {"type": "events_any", "ids": ["ev_a", "ev_b"]}}
	check.call(not ChapterDB.is_unlocked(chapter, ["ev_x", "ev_y"], []), "is_unlocked(): 'events_any' stays locked when none of the listed ids have been visited")


func _test_is_unlocked_events_any_false_on_empty_visited(check: Callable) -> void:
	var chapter := {"unlock": {"type": "events_any", "ids": ["ev_a"]}}
	check.call(not ChapterDB.is_unlocked(chapter, [], []), "is_unlocked(): 'events_any' stays locked against an empty visited_events set")


func _test_is_unlocked_ending_true_when_achieved(check: Callable) -> void:
	var chapter := {"unlock": {"type": "ending", "id": "ending_calm"}}
	check.call(ChapterDB.is_unlocked(chapter, [], ["ending_death", "ending_calm"]), "is_unlocked(): 'ending' unlocks when the target ending id has been achieved")


func _test_is_unlocked_ending_false_when_not_achieved(check: Callable) -> void:
	var chapter := {"unlock": {"type": "ending", "id": "ending_calm"}}
	check.call(not ChapterDB.is_unlocked(chapter, [], ["ending_death"]), "is_unlocked(): 'ending' stays locked when the target ending id has not been achieved")


func _test_is_unlocked_unknown_type_returns_false(check: Callable) -> void:
	var chapter := {"unlock": {"type": "always", "ids": []}}
	check.call(not ChapterDB.is_unlocked(chapter, ["ev_a"], ["ending_calm"]), "is_unlocked(): an unrecognized unlock.type is treated as locked, never unlocked")


func _test_is_unlocked_missing_unlock_returns_false(check: Callable) -> void:
	check.call(not ChapterDB.is_unlocked({}, ["ev_a"], ["ending_calm"]), "is_unlocked(): a chapter with no 'unlock' key at all is treated as locked")


func _test_is_chapter_unlocked_unknown_chapter_returns_false(check: Callable) -> void:
	var path := _make_path("unlock_unknown")
	_write_chapters(path, [_legal_chapter("ch_fx_1")])
	var db := ChapterDB.new(path)
	check.call(not db.is_chapter_unlocked("ch_does_not_exist", ["ev_fx_a"], []), "is_chapter_unlocked() on an unknown chapter id returns false rather than crashing")
	_cleanup(path)


func _test_is_chapter_unlocked_wraps_static_is_unlocked(check: Callable) -> void:
	var path := _make_path("unlock_wrap")
	_write_chapters(path, [_legal_chapter("ch_fx_1")])  # unlock: events_any ["ev_fx_a"]
	var db := ChapterDB.new(path)
	check.call(db.is_chapter_unlocked("ch_fx_1", ["ev_fx_a"], []), "is_chapter_unlocked() looks up the chapter and delegates to is_unlocked() correctly (positive case)")
	check.call(not db.is_chapter_unlocked("ch_fx_1", ["ev_fx_b"], []), "is_chapter_unlocked() looks up the chapter and delegates to is_unlocked() correctly (negative case)")
	_cleanup(path)
