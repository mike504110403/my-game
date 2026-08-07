extends RefCounted
## Unit tests for src/meta/save_store.gd, run from tests/run_tests.gd.
##
## Style matches run_tests.gd: each test calls the shared `check` Callable
## (bound to the runner's _check) with (condition, message).
##
## CRITICAL discipline: SaveStore's real save file lives under the
## player's actual user:// data dir. Every SaveStore instance created in
## this file is constructed with an explicit unique `user://test_*.json`
## path (never the default) and cleaned up after use — run() itself
## brackets the whole suite with a guard snapshotting the real save
## path's existence AND content before/after, so a test that accidentally
## touched it (not just created/deleted it, but silently rewrote its
## bytes) would also be caught.

const SaveStore := preload("res://src/meta/save_store.gd")
const HeirloomVault := preload("res://src/meta/heirloom_vault.gd")

var _path_counter := 0


func run(check: Callable) -> void:
	var real_path := SaveStore.DEFAULT_PATH
	var real_existed_before := FileAccess.file_exists(real_path)
	var real_content_before := _read_raw(real_path) if real_existed_before else ""

	_test_load_missing_file_returns_default(check)
	_test_save_then_load_round_trips(check)
	_test_load_corrupt_json_falls_back_and_quarantines(check)
	_test_load_wrong_root_type_falls_back_and_quarantines(check)
	_test_load_unrecognized_version_falls_back_and_quarantines(check)
	_test_corrupt_quarantine_keeps_first_sample(check)

	_test_load_repairs_equipped_entry_not_in_heirlooms(check)
	_test_load_repairs_duplicate_equipped_entries(check)
	_test_load_repair_does_not_touch_disk(check)
	_test_load_repair_does_not_mask_structural_violation(check)

	# ★ fragment-economy migration (ADR 0009) — see save_store.gd's own
	# class-header note. Three-way backward-compat coverage matching the
	# brief's acceptance criterion 3 (same "visited_events 等級" bar): a
	# new-format save missing fragments, an old save with memory_points,
	# and a malformed save with BOTH.
	_test_load_migrates_memory_points_into_fragments_evenly(check)
	_test_load_migration_remainder_goes_to_flesh(check)
	_test_load_does_not_migrate_when_memory_points_is_zero(check)
	_test_load_new_format_save_missing_fragments_reads_as_zero(check)
	_test_load_does_not_migrate_when_fragments_already_present(check)

	_test_default_data_includes_zero_fragments(check)
	_test_save_then_load_round_trips_fragments(check)
	_test_save_rejects_fragments_non_dict(check)
	_test_save_rejects_fragments_negative_value(check)
	_test_save_rejects_fragments_unknown_key(check)
	_test_save_allows_fragments_with_only_some_systems_present(check)

	_test_save_rejects_negative_memory_points(check)
	_test_save_rejects_purchased_non_dict(check)
	_test_save_rejects_purchased_non_bool_value(check)
	_test_save_rejects_heirlooms_non_array(check)
	_test_save_rejects_heirlooms_non_string_entries(check)
	_test_save_rejects_equipped_non_array(check)
	_test_save_rejects_equipped_non_string_entries(check)
	_test_save_rejects_runs_completed_negative(check)
	_test_save_rejects_version_missing(check)
	_test_save_rejects_version_non_numeric(check)
	_test_save_rejects_memory_points_infinite(check)

	_test_save_rejects_duplicate_heirlooms(check)
	_test_save_rejects_duplicate_equipped(check)
	_test_save_rejects_equipped_not_subset_of_heirlooms(check)
	_test_equipped_duplicate_would_double_count_if_not_rejected(check)

	_test_save_is_atomic_via_tmp_then_rename(check)
	_test_save_replaces_poisoned_target_file(check)
	_test_save_source_never_calls_remove_on_target_path(check)
	_test_save_overwrites_existing_target_by_rename(check)
	_test_save_aborts_on_write_error_without_renaming(check)

	_test_reset_removes_save_file(check)
	_test_reset_removes_corrupt_sibling(check)

	var real_existed_after := FileAccess.file_exists(real_path)
	check.call(real_existed_after == real_existed_before, "meta_save_store_tests never altered the real save path's existence (%s)" % real_path)
	if real_existed_before and real_existed_after:
		check.call(_read_raw(real_path) == real_content_before, "meta_save_store_tests never altered the real save file's content (%s)" % real_path)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _make_path() -> String:
	_path_counter += 1
	return "user://test_savestore_%d_%d.json" % [Time.get_ticks_usec(), _path_counter]


func _cleanup(path: String) -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(path + suffix):
			dir.remove(path + suffix)


func _write_raw(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read_raw(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	return text


## Extracts the text of a single top-level function from GDScript source,
## from `func_signature` up to (but not including) the next line that
## starts a new top-level function ("\nfunc "). Top-level functions in this
## codebase's style are never indented, so a bare "\nfunc " is an
## unambiguous "next function starts here" marker. Returns "" if
## `func_signature` isn't found.
func _extract_function_body(source: String, func_signature: String) -> String:
	var start := source.find(func_signature)
	if start == -1:
		return ""
	var next := source.find("\nfunc ", start + func_signature.length())
	if next == -1:
		return source.substr(start)
	return source.substr(start, next - start)


# ---------------------------------------------------------------------------
# load()
# ---------------------------------------------------------------------------

func _test_load_missing_file_returns_default(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() on a missing file returns default_data()")
	check.call(not FileAccess.file_exists(path), "load() on a missing file does not create one")

	_cleanup(path)


func _test_save_then_load_round_trips(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var store := SaveStore.new(path)

	var data := store.default_data()
	data["memory_points"] = 42
	data["purchased"] = {"body_1": true}
	data["heirlooms"] = ["pallid_mask"]
	data["equipped"] = ["pallid_mask"]
	data["runs_completed"] = 3

	var ok := store.save(data)
	check.call(ok, "save() with a schema-legal payload returns true")

	var reloaded := store.load()
	check.call(int(reloaded.get("memory_points", -1)) == 42, "round-tripped memory_points survives save()+load()")
	check.call(bool((reloaded.get("purchased", {}) as Dictionary).get("body_1", false)), "round-tripped purchased map survives save()+load()")
	check.call((reloaded.get("heirlooms", []) as Array) == ["pallid_mask"], "round-tripped heirlooms array survives save()+load()")
	check.call(int(reloaded.get("runs_completed", -1)) == 3, "round-tripped runs_completed survives save()+load()")

	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ corrupt-save fallback
# ---------------------------------------------------------------------------

func _test_load_corrupt_json_falls_back_and_quarantines(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var garbage := "{not valid json at all"
	_write_raw(path, garbage)
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() on malformed JSON returns default_data() instead of crashing")
	check.call(not FileAccess.file_exists(path), "load() on malformed JSON removes the bad file from its original path")
	check.call(FileAccess.file_exists(path + ".corrupt"), "load() on malformed JSON renames the bad file to '<path>.corrupt'")
	check.call(_read_raw(path + ".corrupt") == garbage, "the quarantined '.corrupt' file preserves the original bad bytes")

	_cleanup(path)


func _test_load_wrong_root_type_falls_back_and_quarantines(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_raw(path, "[1, 2, 3]")
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() on a JSON array root (wrong type) returns default_data()")
	check.call(FileAccess.file_exists(path + ".corrupt"), "load() on a wrong-root-type file quarantines it to '.corrupt'")

	_cleanup(path)


func _test_load_unrecognized_version_falls_back_and_quarantines(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var bad := {"version": 999, "memory_points": 5, "purchased": {}, "heirlooms": [], "equipped": [], "runs_completed": 0}
	_write_raw(path, JSON.stringify(bad))
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() on an unrecognized schema version returns default_data()")
	check.call(FileAccess.file_exists(path + ".corrupt"), "load() on an unrecognized schema version quarantines the file to '.corrupt'")

	_cleanup(path)


## Review fix #5: a '.corrupt' quarantine file already sitting there (from
## an earlier corruption) must NOT be clobbered by a newer one — the first
## forensic sample is what matters. The live path must still end up clear
## either way (load() still falls back to default_data()).
func _test_corrupt_quarantine_keeps_first_sample(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var first_sample := "FIRST_CORRUPT_SAMPLE"
	_write_raw(path + ".corrupt", first_sample)
	_write_raw(path, "{second broken json")
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() still falls back to default_data() when a '.corrupt' sample already exists")
	check.call(_read_raw(path + ".corrupt") == first_sample, "an existing '.corrupt' quarantine file is not overwritten by a newer corruption")
	check.call(not FileAccess.file_exists(path), "the live path is still cleared even when the new corruption isn't the one quarantined")

	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ load() repairable equipped violation (P2b debt #1)
#
# save()'s validate() gate still refuses to WRITE an equipped violation (see
# the rejection matrix below and _test_save_rejects_equipped_not_subset_of_
# heirlooms / _test_save_rejects_duplicate_equipped) — repair is a load()-
# only fallback for a save file that already has one on disk (hand-edited,
# or written by a since-fixed older build), so a player's memory_points/
# purchased progress isn't nuked over a stale/dangling equipped entry.
# Structural violations (wrong types, missing fields, unrecognized version,
# etc.) are NOT repaired — those still fall through to full quarantine, same
# as before this feature existed.
# ---------------------------------------------------------------------------

func _test_load_repairs_equipped_entry_not_in_heirlooms(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 15,
		"purchased": {"body_1": true},
		"heirlooms": ["pallid_mask"],
		"equipped": ["pallid_mask", "ghost_heirloom_no_longer_held"],
		"runs_completed": 2,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	# Fragment-economy migration (ADR 0009) runs on the REPAIRED candidate
	# too (load() calls _migrate_fragments() on both the clean-validate and
	# repair-then-revalidate paths) — memory_points=15 has no 'fragments'
	# key, so it migrates to an even 3-way split (15/3==5, no remainder)
	# and memory_points is dropped, same as the non-repair migration path.
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 5 and int(fragments.get("mind", -1)) == 5 and int(fragments.get("vision", -1)) == 5, "load() repair: memory_points=15 is migrated to an even fragment split (5/5/5) (got %s)" % str(fragments))
	check.call(not data.has("memory_points"), "load() repair: the migrated memory_points key is dropped")
	check.call(bool((data.get("purchased", {}) as Dictionary).get("body_1", false)), "load() repair: purchased map is preserved")
	check.call(int(data.get("runs_completed", -1)) == 2, "load() repair: runs_completed is preserved (2)")
	check.call((data.get("heirlooms", []) as Array) == ["pallid_mask"], "load() repair: heirlooms is untouched")
	check.call((data.get("equipped", []) as Array) == ["pallid_mask"], "load() repair: the dangling 'ghost_heirloom_no_longer_held' equipped entry is stripped, valid entries kept")
	check.call(not FileAccess.file_exists(path + ".corrupt"), "load() repair: does NOT quarantine a repairable equipped violation")

	_cleanup(path)


func _test_load_repairs_duplicate_equipped_entries(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 3,
		"purchased": {},
		"heirlooms": ["pallid_mask", "grave_frost"],
		"equipped": ["pallid_mask", "pallid_mask", "grave_frost"],
		"runs_completed": 0,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	var equipped: Array = data.get("equipped", [])
	check.call(equipped.size() == 2 and equipped.has("pallid_mask") and equipped.has("grave_frost"), "load() repair: duplicate equipped entries are deduped, unique legal entries kept (got %s)" % str(equipped))
	# memory_points=3 has no 'fragments' key, so it migrates too (3/3==1,
	# no remainder) — same fragment-economy migration note as the sibling
	# repair test above.
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 1 and int(fragments.get("mind", -1)) == 1 and int(fragments.get("vision", -1)) == 1, "load() repair: memory_points=3 is migrated across a duplicate-equipped repair (1/1/1) (got %s)" % str(fragments))

	_cleanup(path)


## The repair path must never touch the file on disk — it only affects what
## load() returns in memory. A caller that wants the repaired shape
## persisted must explicitly save() it (which re-validates and would now
## pass, since the returned dict is already legal).
func _test_load_repair_does_not_touch_disk(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 7,
		"purchased": {},
		"heirlooms": ["pallid_mask"],
		"equipped": ["pallid_mask", "dangling_id"],
		"runs_completed": 0,
	}
	var raw_text := JSON.stringify(raw)
	_write_raw(path, raw_text)
	var store := SaveStore.new(path)

	store.load()
	check.call(FileAccess.file_exists(path), "load() repair: the original file is still present at its live path (not quarantined)")
	check.call(_read_raw(path) == raw_text, "load() repair: the on-disk bytes are byte-for-byte untouched — repair is in-memory only")

	_cleanup(path)


## A structural violation (here: memory_points < 0, same rule save() itself
## refuses to write) sitting alongside an otherwise-repairable equipped
## violation must NOT be silently repaired away — the whole payload is still
## corrupt and falls through to full quarantine, same as any other
## structural failure.
func _test_load_repair_does_not_mask_structural_violation(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": -5,
		"purchased": {},
		"heirlooms": ["pallid_mask"],
		"equipped": ["pallid_mask", "dangling_id"],
		"runs_completed": 0,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(data == store.default_data(), "load() with a structural violation (negative memory_points) alongside a repairable equipped violation still falls back to default_data()")
	check.call(FileAccess.file_exists(path + ".corrupt"), "load() with a structural violation still quarantines, even when an equipped-only fix would otherwise have been possible")

	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ fragment-economy migration (ADR 0009)
# ---------------------------------------------------------------------------

## Old save, memory_points > 0, no 'fragments' key: 42 / 3 == 14 exactly (no
## remainder) — migrates to an even three-way split with memory_points
## dropped entirely from the returned Dictionary.
func _test_load_migrates_memory_points_into_fragments_evenly(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 42,
		"purchased": {"body_1": true},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 1,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 14 and int(fragments.get("mind", -1)) == 14 and int(fragments.get("vision", -1)) == 14, "load() migrates memory_points=42 into an even 14/14/14 fragment split (got %s)" % str(fragments))
	check.call(not data.has("memory_points"), "load() removes the now-stale memory_points key once migrated")
	check.call(bool((data.get("purchased", {}) as Dictionary).get("body_1", false)), "migration preserves unrelated fields (purchased) untouched")

	_cleanup(path)


## memory_points=10: 10/3 == 3 remainder 1 — the remainder goes to flesh
## (flesh=3+1=4, mind=3, vision=3), per the brief's "餘數給血肉" rule.
func _test_load_migration_remainder_goes_to_flesh(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 10,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 4, "load() migration remainder (10%%3==1) goes to flesh (3+1==4) (got %s)" % str(fragments))
	check.call(int(fragments.get("mind", -1)) == 3 and int(fragments.get("vision", -1)) == 3, "load() migration gives mind/vision the even floor share (3 each, no remainder) (got %s)" % str(fragments))

	_cleanup(path)


## ★ mutation guard (brief acceptance criterion a): a save with
## memory_points <= 0 and no 'fragments' key has nothing to migrate — this
## is the "缺 fragments 的新格式檔" case (a legal v1 save that simply never
## had a fragments key, e.g. never earned/spent under the points economy).
## fragments stays absent (reads as 0 via the OPTIONAL-field convention),
## and memory_points is left as-is rather than synthesizing a fragments key
## out of nothing.
func _test_load_does_not_migrate_when_memory_points_is_zero(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(not data.has("fragments"), "load() does not synthesize a fragments key when memory_points is 0 (nothing to migrate)")
	check.call((data.get("fragments", {}) as Dictionary).is_empty() or int((data.get("fragments", {}) as Dictionary).get("flesh", 0)) == 0, "an absent fragments key still reads as 0 via the get(key, {}) convention every reader uses")

	_cleanup(path)


## Same "nothing to migrate" case as above, but via a save that never had a
## memory_points key at all (a genuinely new-format save) — this is the
## other half of the "缺 fragments 的新格式檔" acceptance criterion.
func _test_load_new_format_save_missing_fragments_reads_as_zero(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	check.call(not data.has("fragments"), "load() does not synthesize a fragments key for a save that never had memory_points either")
	check.call(int((data.get("fragments", {}) as Dictionary).get("flesh", 0)) == 0, "the missing fragments key reads back as 0 for every system via the get(key, {}) convention")

	_cleanup(path)


## ★ mutation guard (brief acceptance criterion 3's "畸形檔以 fragments 為
## 準"): a save carrying BOTH a stale memory_points AND a real fragments key
## (hand-edited, or written by a since-migrated build) must never be
## re-migrated on top of already-real fragment progress — fragments wins,
## memory_points is left exactly as found.
func _test_load_does_not_migrate_when_fragments_already_present(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var raw := {
		"version": 1,
		"memory_points": 999,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
		"fragments": {"flesh": 1, "mind": 2, "vision": 3},
	}
	_write_raw(path, JSON.stringify(raw))
	var store := SaveStore.new(path)

	var data := store.load()
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 1 and int(fragments.get("mind", -1)) == 2 and int(fragments.get("vision", -1)) == 3, "load() leaves an already-present fragments key completely untouched, ignoring memory_points=999 entirely (got %s)" % str(fragments))
	check.call(int(data.get("memory_points", -1)) == 999, "memory_points is left exactly as found when fragments already exists — no migration attempted")

	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ fragments shape (ADR 0009, OPTIONAL field, same treatment as
# visited_events)
# ---------------------------------------------------------------------------

func _test_default_data_includes_zero_fragments(check: Callable) -> void:
	var store := SaveStore.new(_make_path())
	var data := store.default_data()
	var fragments: Dictionary = data.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 0 and int(fragments.get("mind", -1)) == 0 and int(fragments.get("vision", -1)) == 0, "default_data() starts every fragment system at 0 (got %s)" % str(fragments))


func _test_save_then_load_round_trips_fragments(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["fragments"] = {"flesh": 7, "mind": 12, "vision": 3}

	check.call(store.save(data), "save() accepts a schema-legal fragments payload")
	var reloaded := store.load()
	var fragments: Dictionary = reloaded.get("fragments", {})
	check.call(int(fragments.get("flesh", -1)) == 7 and int(fragments.get("mind", -1)) == 12 and int(fragments.get("vision", -1)) == 3, "round-tripped fragments survive save()+load() (got %s)" % str(fragments))

	_cleanup(path)


func _test_save_rejects_fragments_non_dict(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["fragments"] = [1, 2, 3]
	check.call(not store.save(data), "save() rejects fragments as a non-dictionary (Array)")
	_cleanup(path)


func _test_save_rejects_fragments_negative_value(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["fragments"] = {"flesh": -1, "mind": 0, "vision": 0}
	check.call(not store.save(data), "save() rejects a negative fragment value")
	_cleanup(path)


func _test_save_rejects_fragments_unknown_key(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["fragments"] = {"flesh": 1, "soul": 5}
	check.call(not store.save(data), "save() rejects a fragments dictionary with an unrecognized system key")
	_cleanup(path)


## A fragments dict missing one or more systems is legal (missing == 0,
## same "0 的系省略" convention skill_tree.json's cost dicts use).
func _test_save_allows_fragments_with_only_some_systems_present(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["fragments"] = {"flesh": 5}
	check.call(store.save(data), "save() accepts a fragments dictionary with only one of the three systems present")
	var reloaded := store.load()
	check.call(int((reloaded.get("fragments", {}) as Dictionary).get("mind", 0)) == 0, "a system absent from a legally-saved fragments dict reads back as 0")
	_cleanup(path)


# ---------------------------------------------------------------------------
# validate() / save() rejection matrix
# ---------------------------------------------------------------------------

func _test_save_rejects_negative_memory_points(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["memory_points"] = -1
	check.call(not store.save(data), "save() rejects memory_points == -1")
	check.call(not FileAccess.file_exists(path), "save() rejecting invalid data writes nothing")
	_cleanup(path)


func _test_save_rejects_purchased_non_dict(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["purchased"] = []
	check.call(not store.save(data), "save() rejects purchased as a non-dictionary (Array)")
	_cleanup(path)


func _test_save_rejects_purchased_non_bool_value(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["purchased"] = {"body_1": "yes"}
	check.call(not store.save(data), "save() rejects a purchased[id] value that isn't a bool")
	_cleanup(path)


func _test_save_rejects_heirlooms_non_array(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["heirlooms"] = "pallid_mask"
	check.call(not store.save(data), "save() rejects heirlooms as a non-array (String)")
	_cleanup(path)


func _test_save_rejects_heirlooms_non_string_entries(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["heirlooms"] = [1, 2]
	check.call(not store.save(data), "save() rejects heirlooms entries that aren't strings")
	_cleanup(path)


func _test_save_rejects_equipped_non_array(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["equipped"] = {}
	check.call(not store.save(data), "save() rejects equipped as a non-array (Dictionary)")
	_cleanup(path)


func _test_save_rejects_equipped_non_string_entries(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["equipped"] = [1, 2]
	check.call(not store.save(data), "save() rejects equipped entries that aren't strings")
	_cleanup(path)


func _test_save_rejects_runs_completed_negative(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["runs_completed"] = -3
	check.call(not store.save(data), "save() rejects runs_completed == -3")
	_cleanup(path)


func _test_save_rejects_version_missing(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data.erase("version")
	check.call(not store.save(data), "save() rejects a payload with no 'version' key")
	_cleanup(path)


func _test_save_rejects_version_non_numeric(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["version"] = "one"
	check.call(not store.save(data), "save() rejects a non-numeric 'version'")
	_cleanup(path)


## Review fix #7: is_finite() rejects inf, which floor(inf) == inf would
## otherwise let slip through as a "clean integer-valued float".
func _test_save_rejects_memory_points_infinite(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["memory_points"] = 1.0 / 0.0
	check.call(not store.save(data), "save() rejects memory_points == inf")
	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ equipped/heirlooms set-like invariants (review fix #3)
# ---------------------------------------------------------------------------

func _test_save_rejects_duplicate_heirlooms(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["heirlooms"] = ["pallid_mask", "pallid_mask"]
	check.call(not store.save(data), "save() rejects a heirlooms array with a duplicate entry")
	_cleanup(path)


func _test_save_rejects_duplicate_equipped(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["heirlooms"] = ["pallid_mask"]
	data["equipped"] = ["pallid_mask", "pallid_mask"]
	check.call(not store.save(data), "save() rejects an equipped array with a duplicate entry")
	_cleanup(path)


func _test_save_rejects_equipped_not_subset_of_heirlooms(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var data := store.default_data()
	data["heirlooms"] = []
	data["equipped"] = ["pallid_mask"]
	check.call(not store.save(data), "save() rejects an equipped id that isn't present in heirlooms")
	_cleanup(path)


## Regression stake: demonstrates WHY the duplicate-equipped rejection
## above matters, not just that it fires. HeirloomVault.aggregate_equipped()
## sums per list entry, not per unique id — so if a duplicate-equipped
## save ever slipped past validate(), the player's bonus would silently
## double. This nails down that SaveStore.validate() is the actual guard:
## it rejects the data validate() sees before it ever reaches
## aggregate_equipped(), even though aggregate_equipped() itself has no
## dedup logic of its own (it doesn't need any, given this invariant).
func _test_equipped_duplicate_would_double_count_if_not_rejected(check: Callable) -> void:
	var path := _make_path()
	var store := SaveStore.new(path)
	var dubious_data := {
		"version": 1,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": ["pallid_mask"],
		"equipped": ["pallid_mask", "pallid_mask"],
		"runs_completed": 0,
	}

	check.call(not store.validate(dubious_data).is_empty(), "SaveStore.validate() rejects the duplicate-equipped payload before it can reach HeirloomVault")

	var vault := HeirloomVault.new()
	var agg := vault.aggregate_equipped(dubious_data)
	check.call(int(agg.get("max_san_bonus", 0)) == 10, "if such data ever bypassed validate(), aggregate_equipped() would double pallid_mask's +5 max_san to +10 — proof the validate() rejection above is load-bearing, not decorative")

	_cleanup(path)


# ---------------------------------------------------------------------------
# ★ atomic write (tmp + rename-overwrite, no remove-then-rename)
# ---------------------------------------------------------------------------

## Seeds the '<path>.tmp' sibling with a garbage sentinel BEFORE calling
## save(). A correct tmp-then-rename implementation always overwrites that
## sibling with fresh data and then renames it onto `path` — so the tmp
## sibling never survives a successful save(). A mutant that writes
## directly to `path` (skipping the tmp step entirely, review target
## "save() 改直寫目標檔") would never touch the pre-seeded tmp file, so it
## would still be sitting there afterward with the garbage sentinel intact
## — this assertion is what catches that mutation.
func _test_save_is_atomic_via_tmp_then_rename(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var sentinel := "GARBAGE_SENTINEL_NOT_JSON"
	_write_raw(path + ".tmp", sentinel)

	var store := SaveStore.new(path)
	var data := store.default_data()
	data["memory_points"] = 7
	var ok := store.save(data)

	check.call(ok, "save() succeeds even when a stale '.tmp' sibling pre-exists")
	check.call(not FileAccess.file_exists(path + ".tmp"), "save() leaves no '.tmp' sibling behind (the pre-seeded garbage sentinel is gone, proving the tmp path was actually written+renamed, not skipped)")
	check.call(_read_raw(path).find(sentinel) == -1, "the final save file never contains the stale tmp sentinel")

	var reloaded := store.load()
	check.call(int(reloaded.get("memory_points", -1)) == 7, "the final save file holds the real payload after the tmp sibling was consumed")

	_cleanup(path)


## Pre-seeds the FINAL target path with a "poisoned" (different, stale)
## payload before calling save() with fresh data — proves rename fully
## replaces the target's content rather than merging/appending onto it.
func _test_save_replaces_poisoned_target_file(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_raw(path, "POISONED_STALE_TARGET_CONTENT")

	var store := SaveStore.new(path)
	var data := store.default_data()
	data["memory_points"] = 13
	var ok := store.save(data)

	check.call(ok, "save() succeeds when the target path pre-exists with stale/poisoned content")
	check.call(_read_raw(path).find("POISONED") == -1, "save() fully replaces a poisoned pre-existing target file (rename semantics, not append/merge)")
	var reloaded := store.load()
	check.call(int(reloaded.get("memory_points", -1)) == 13, "load() after save() over a poisoned target resolves the fresh payload only")

	_cleanup(path)


## ★ Review fix #1 (re-fixed after a review round found the first version
## vacuous): save() must overwrite an existing target via DirAccess.rename()
## directly — NOT remove(_path) then rename(). The first version of this
## guard asserted on `_op_log`, which is populated by the very code under
## test — a mutation that reintroduces a bare `dir.remove(_path)` WITHOUT
## also adding a matching `_op_log.append(...)` call (exactly what
## reverting to the old pre-_op_log code looks like) sails through
## undetected, since the self-report simply never mentions it. Verified
## empirically: adding a bare `dir.remove(_path)` back in kept the whole
## suite green.
##
## Fixed by reading save_store.gd's own SOURCE TEXT instead — a reference
## independent of what the running code chooses to report about itself,
## the same "compare against an independent source" principle behind this
## repo's CSV-vs-compiled-.translation dual-source check in event_db.gd.
## Scoped to just the save() function body (not the whole file) so the
## legitimate `dir.remove(_path)` calls in reset()/_quarantine_corrupt()
## don't trip it.
func _test_save_source_never_calls_remove_on_target_path(check: Callable) -> void:
	var source := _read_raw("res://src/meta/save_store.gd")
	check.call(source != "", "loaded save_store.gd's own source text for the independent-of-runtime guard below")

	var save_body := _extract_function_body(source, "func save(data: Dictionary) -> bool:")
	check.call(save_body != "", "located save()'s function body within save_store.gd's source")
	check.call(save_body.find("remove(_path)") == -1, "save()'s source text never calls remove(_path) directly — the tmp+rename atomic-write design forbids removing the target path at all, and this reads the actual source rather than trusting the code's own self-reported op log")


func _test_save_overwrites_existing_target_by_rename(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_raw(path, "OLD_CONTENT_BEFORE_OVERWRITE")

	var store := SaveStore.new(path)
	var data := store.default_data()
	data["memory_points"] = 21
	var ok := store.save(data)

	check.call(ok, "save() succeeds when overwriting a pre-existing target")
	check.call(FileAccess.file_exists(path), "the target path exists after save() overwrites it")
	var reloaded := store.load()
	check.call(int(reloaded.get("memory_points", -1)) == 21, "the overwritten target holds the fresh payload")

	_cleanup(path)


## ★ Review fix #2 (re-fixed): the original version faked the error via a
## `_debug_force_write_error` boolean, which meant `f.get_error()`'s
## return value was thrown away and replaced — the line existed but wasn't
## actually load-bearing to the assertion. Re-done via a `_debug_tmp_open_mode`
## seam instead: forcing the tmp file open in READ mode (after pre-seeding
## it, since opening a nonexistent path in READ mode fails outright) makes
## the subsequent store_string() call genuinely fail inside the engine, so
## `f.get_error()` now has to actually observe and report a real
## ERR_FILE_CANT_WRITE for this test to pass — deleting that line (or the
## `if write_err != OK` check after it) is what turns this red.
func _test_save_aborts_on_write_error_without_renaming(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_raw(path, "ORIGINAL_UNTOUCHED_CONTENT")
	_write_raw(path + ".tmp", "PRESEEDED_SO_READ_OPEN_SUCCEEDS")

	var store := SaveStore.new(path)
	store._debug_tmp_open_mode = FileAccess.READ
	var data := store.default_data()
	data["memory_points"] = 99
	var ok := store.save(data)

	check.call(not ok, "save() returns false when the tmp write reports a genuine engine I/O error (READ-mode handle)")
	check.call(not FileAccess.file_exists(path + ".tmp"), "save() discards the tmp file after a write error instead of leaving it behind")
	check.call(_read_raw(path) == "ORIGINAL_UNTOUCHED_CONTENT", "save() never renames onto the target after a write error — the original content is untouched")

	var renamed := false
	for op in store._op_log:
		if String(op).begins_with("rename:"):
			renamed = true
	check.call(not renamed, "save()'s fs-operation log never records a rename() after a write error")

	_cleanup(path)


# ---------------------------------------------------------------------------
# reset()
# ---------------------------------------------------------------------------

func _test_reset_removes_save_file(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	var store := SaveStore.new(path)
	store.save(store.default_data())
	check.call(FileAccess.file_exists(path), "save() created the file reset() is about to remove (sanity check)")

	store.reset()
	check.call(not FileAccess.file_exists(path), "reset() removes the save file")

	_cleanup(path)


func _test_reset_removes_corrupt_sibling(check: Callable) -> void:
	var path := _make_path()
	_cleanup(path)
	_write_raw(path + ".corrupt", "STALE_CORRUPT_SIBLING")
	var store := SaveStore.new(path)

	store.reset()
	check.call(not FileAccess.file_exists(path + ".corrupt"), "reset() also removes a '.corrupt' sibling, not just the live save file")

	_cleanup(path)
