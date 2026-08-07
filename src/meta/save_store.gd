class_name SaveStore
extends RefCounted
## SaveStore — persists player meta-progression (memory points, purchased
## skill-tree nodes, heirlooms) to a single JSON save file.
##
## The save file is UNTRUSTED external input: a player may hand-edit or
## corrupt it while the game is closed. load() treats any structural or
## schema violation as corruption, never as a crash:
##   - file missing            -> fresh default data
##   - JSON syntax error       -> quarantine (rename to '<path>.corrupt'),
##                                 push_error, fresh default data
##   - wrong root type         -> same as above
##   - fails schema validate() -> same as above (includes an unrecognized
##                                 'version'), UNLESS the only violations are
##                                 the 'equipped' cross-field ones (an id no
##                                 longer present in 'heirlooms', or a
##                                 duplicate entry) — see _repair_equipped()
##                                 below: those are repaired in place (the
##                                 offending equipped entries are dropped,
##                                 everything else including memory_points/
##                                 purchased/heirlooms/runs_completed loads
##                                 normally) rather than quarantining the
##                                 whole file. Any OTHER violation (wrong
##                                 field types, a 'heirlooms' duplicate,
##                                 etc.) still means full quarantine — this
##                                 repair path is narrowly scoped to
##                                 'equipped', not a general leniency pass.
##
## save() writes atomically: the payload is written to a '<path>.tmp'
## sibling first, then the sibling is renamed onto the real path. A reader
## can therefore never observe a half-written save file. The rename step
## overwrites an existing target file in place (verified on Godot 4.7.1:
## DirAccess.rename() onto an existing destination succeeds with err==OK)
## — there is no separate remove-then-rename step, so the target path is
## never briefly absent. save() also refuses (returns false, writes
## nothing) if the payload doesn't pass the same schema validate() load()
## uses, and if the tmp write itself reports an I/O error (checked via
## FileAccess.get_error()) the tmp file is discarded and the rename never
## happens — a partially written tmp file can never get renamed onto the
## real path.
##
## Schema v1 (SCHEMA_VERSION):
##   {
##     version: int (must equal SCHEMA_VERSION),
##     memory_points: int >= 0,      -- LEGACY, OPTIONAL (see fragment-economy
##                                   -- note below): the pre-ADR-0009 single-
##                                   -- currency total. No writer touches this
##                                   -- field anymore; it only still exists so
##                                   -- an old save can be loaded and migrated.
##     purchased: { node_id: String -> bool },
##     heirlooms: [String],   -- owned heirloom ids
##     equipped: [String],    -- equipped heirloom ids (subset of heirlooms)
##     runs_completed: int >= 0,
##     visited_events: [String],   -- OPTIONAL, set-like (no duplicates); every
##                                 -- event id the player has ever visited
##                                 -- across all runs (chronicle-engine wave,
##                                 -- ADR 0007). Written by RunSettlement.
##                                 -- settle() at run end, folded from
##                                 -- EventState.visited_events().
##     achieved_endings: [String], -- OPTIONAL, set-like (no duplicates);
##                                 -- every ending id the player has ever
##                                 -- reached across all runs. Same writer.
##     fragments: {flesh: int>=0, mind: int>=0, vision: int>=0}, -- OPTIONAL
##                                 -- (fragment-economy wave, ADR 0009): the
##                                 -- three-system currency MemoryTree.buy()
##                                 -- now spends. Any of the three keys may be
##                                 -- absent (absent == 0, same "缺=零"
##                                 -- convention as visited_events); unknown
##                                 -- keys are rejected. Written by
##                                 -- RunSettlement.settle() at run end
##                                 -- (folded from MemoryPoints.fragments_for_
##                                 -- run()) and by SaveStore.load()'s own
##                                 -- memory_points migration below.
##   }
##
## visited_events/achieved_endings/fragments are OPTIONAL fields,
## deliberately: they were added after v1 saves already existed in the
## wild, and requiring their presence would quarantine (and thereby wipe
## purchased/heirlooms/equipped/runs_completed) every pre-existing save the
## instant each wave shipped. validate() only checks their SHAPE when
## present — a save that omits them entirely is legal, and every reader
## treats "absent" the same as "empty"/"zero" (see src/meta/run_settlement.gd
## / scenes/chronicle.gd / scenes/meta.gd, which all read via
## save.get(key, <empty>) rather than assuming the key exists). memory_points
## is likewise now OPTIONAL (downgraded from required, same reasoning) — see
## the fragment-economy migration note below. SCHEMA_VERSION is NOT bumped
## for any of this — it stays backward-compatible within v1.
##
## ── Fragment-economy migration (ADR 0009) ──────────────────────────────
## load() converts an old points-economy save into the fragment economy the
## FIRST time it's loaded after this wave shipped: if the parsed data has
## memory_points > 0 AND no 'fragments' key at all, its memory_points are
## exchanged 1:1 into fragments split evenly across the three systems
## (floor(points/3) each), with the remainder (0..2) added onto 'flesh',
## and the 'memory_points' key is then dropped from the returned Dictionary
## entirely. A save that already has a 'fragments' key is never migrated
## (fragments is authoritative the instant it exists, regardless of
## whatever memory_points still says) — see _migrate_fragments()'s own doc
## comment for the exact three-way case split this implements.
##
## Path is injectable via the constructor (default: the real user save
## path) precisely so tests never touch the real player's save file.

const DEFAULT_PATH := "user://sanity_toll_save.json"
const SCHEMA_VERSION := 1
const FRAGMENT_SYSTEMS: Array[String] = ["flesh", "mind", "vision"]

var _path: String

## White-box instrumentation only, scoped to a single save() call (cleared
## at the top of save() every time — see there). Records exactly three
## event kinds save() itself appends: "open_write:<path>", "write_error:
## <path>", "rename:<from>-><to>". Nothing else populates this (reset()
## and _quarantine_corrupt() do NOT log to it) and it does not claim to
## cover every filesystem operation SaveStore performs — it exists only
## to let a test assert save() actually reached its rename step (or
## didn't, after a write error), not as a general fs-operation audit
## trail. It is NOT a substitute for asserting on save()'s own source
## text where self-reporting could be defeated by a mutation that simply
## doesn't log itself (see meta_save_store_tests.gd's source-text guard
## for the remove-then-rename regression, which deliberately does NOT
## rely on this log for exactly that reason).
var _op_log: Array = []

## Test-only fault injection seam. Normally save() opens the tmp file
## with FileAccess.WRITE. A test can override this to FileAccess.READ
## (after pre-seeding the tmp file, since opening a nonexistent file in
## READ mode fails outright) to force a *genuine* engine-reported error
## from f.get_error() when store_string() is subsequently called on a
## read-only handle — this exercises the real ERR_FILE_CANT_WRITE path
## through actual FileAccess behavior instead of faking a boolean.
## Always FileAccess.WRITE outside tests.
var _debug_tmp_open_mode: FileAccess.ModeFlags = FileAccess.WRITE


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


## Returns a fresh, schema-legal default save Dictionary.
func default_data() -> Dictionary:
	return {
		"version": SCHEMA_VERSION,
		"memory_points": 0,
		"purchased": {},
		"heirlooms": [],
		"equipped": [],
		"runs_completed": 0,
		"visited_events": [],
		"achieved_endings": [],
		"fragments": {"flesh": 0, "mind": 0, "vision": 0},
	}


## Loads and validates the save file. Never raises/crashes on bad input —
## see the class header for the fallback rules.
func load() -> Dictionary:
	if not FileAccess.file_exists(_path):
		return default_data()

	var f := FileAccess.open(_path, FileAccess.READ)
	if f == null:
		push_error("SaveStore: failed to open %s (error %d)" % [_path, FileAccess.get_open_error()])
		return default_data()
	var text := f.get_as_text()
	f.close()

	var json := JSON.new()
	var parse_err: Error = json.parse(text)
	if parse_err != OK:
		push_error("SaveStore: JSON syntax error in %s at line %d: %s" % [_path, json.get_error_line(), json.get_error_message()])
		_quarantine_corrupt()
		return default_data()

	var data: Variant = json.data
	var errors := validate(data)
	if not errors.is_empty():
		var repaired: Variant = _repair_equipped(data)
		if repaired != null:
			return _migrate_fragments(_normalize(repaired as Dictionary))
		push_error("SaveStore: %s failed validation, quarantining: %s" % [_path, str(errors)])
		_quarantine_corrupt()
		return default_data()

	return _migrate_fragments(_normalize(data))


## Validates a candidate save payload against the v1 schema. Returns an
## array of human-readable error strings; empty == legal. Used by both
## load() (to detect corruption) and save() (to refuse writing garbage).
func validate(data: Variant) -> Array:
	var errors: Array = []
	if not (data is Dictionary):
		errors.append("save data root must be a dictionary (got %s)" % type_string(typeof(data)))
		return errors

	var d: Dictionary = data

	var version_v: Variant = d.get("version", null)
	if not _is_int_value(version_v) or int(version_v) != SCHEMA_VERSION:
		errors.append("version must be %d (got %s)" % [SCHEMA_VERSION, str(version_v)])

	# memory_points is LEGACY/OPTIONAL (fragment-economy wave, ADR 0009,
	# same "absence is legal, shape only checked when present" treatment as
	# visited_events/achieved_endings below) — no writer sets this field
	# anymore, but an old save that still has it must not be rejected
	# purely for having it, and a PRESENT-but-malformed value (e.g.
	# negative) is still an error.
	var memory_points_v: Variant = d.get("memory_points", null)
	if memory_points_v != null and not _is_nonneg_int(memory_points_v):
		errors.append("memory_points must be an integer >= 0 (got %s)" % str(memory_points_v))

	var purchased_v: Variant = d.get("purchased", null)
	if not (purchased_v is Dictionary):
		errors.append("purchased must be a dictionary (got %s)" % type_string(typeof(purchased_v)))
	else:
		for key in (purchased_v as Dictionary).keys():
			if not (key is String):
				errors.append("purchased: keys must be strings (got %s)" % type_string(typeof(key)))
			elif not ((purchased_v as Dictionary)[key] is bool):
				errors.append("purchased['%s'] must be a bool" % str(key))

	var heirlooms_v: Variant = d.get("heirlooms", null)
	var equipped_v: Variant = d.get("equipped", null)
	_validate_string_array(errors, heirlooms_v, "heirlooms")
	_validate_string_array(errors, equipped_v, "equipped")

	# Cross-field invariants below only make sense once both fields are at
	# least shaped correctly (arrays) — a shape error above already covers
	# the "not an array" case, so these are additional checks layered on
	# top of that, not a replacement for it.
	if heirlooms_v is Array:
		_validate_no_duplicates(errors, heirlooms_v as Array, "heirlooms")
	if equipped_v is Array:
		_validate_no_duplicates(errors, equipped_v as Array, "equipped")
		if heirlooms_v is Array:
			for id in (equipped_v as Array):
				if not (heirlooms_v as Array).has(id):
					errors.append("equipped: '%s' is equipped but not present in heirlooms (equipped must be a subset of heirlooms)" % str(id))

	if not _is_nonneg_int(d.get("runs_completed", null)):
		errors.append("runs_completed must be an integer >= 0 (got %s)" % str(d.get("runs_completed", null)))

	# visited_events/achieved_endings are OPTIONAL (see the class header's
	# backward-compat note) — absence is legal and treated as an empty set
	# by every reader; only a PRESENT-but-malformed value is an error.
	var visited_v: Variant = d.get("visited_events", null)
	if visited_v != null:
		_validate_string_array(errors, visited_v, "visited_events")
		if visited_v is Array:
			_validate_no_duplicates(errors, visited_v as Array, "visited_events")

	var achieved_v: Variant = d.get("achieved_endings", null)
	if achieved_v != null:
		_validate_string_array(errors, achieved_v, "achieved_endings")
		if achieved_v is Array:
			_validate_no_duplicates(errors, achieved_v as Array, "achieved_endings")

	# fragments is OPTIONAL, same treatment (fragment-economy wave, ADR
	# 0009) — absence means every system reads as 0 (see MemoryTree.buy()/
	# missing_for(), RunSettlement.settle()). When present it must be a
	# Dictionary containing only the three known systems, each a
	# non-negative int; a missing system within the dict is legal (also
	# reads as 0), an unknown key is not.
	var fragments_v: Variant = d.get("fragments", null)
	if fragments_v != null:
		_validate_fragments(errors, fragments_v)

	return errors


## Atomically writes `data` to the save path. Refuses (returns false,
## writes nothing) if `data` fails validate(). Returns true on success.
func save(data: Dictionary) -> bool:
	_op_log.clear()  # per-save: only this call's fs ops, never unbounded growth

	var errors := validate(data)
	if not errors.is_empty():
		push_error("SaveStore: refusing to save invalid data: %s" % str(errors))
		return false

	var tmp_path := _path + ".tmp"
	var f := FileAccess.open(tmp_path, _debug_tmp_open_mode)
	if f == null:
		push_error("SaveStore: failed to open %s for write (error %d)" % [tmp_path, FileAccess.get_open_error()])
		return false
	_op_log.append("open_write:%s" % tmp_path)

	f.store_string(JSON.stringify(_normalize(data)))
	var write_err := f.get_error()
	f.close()
	if write_err != OK:
		push_error("SaveStore: I/O error while writing %s (error %d); discarding tmp file, not renaming" % [tmp_path, write_err])
		_op_log.append("write_error:%s" % tmp_path)
		var cleanup_dir := DirAccess.open(_path.get_base_dir())
		if cleanup_dir != null and cleanup_dir.file_exists(tmp_path):
			cleanup_dir.remove(tmp_path)
		return false

	var dir := DirAccess.open(_path.get_base_dir())
	if dir == null:
		push_error("SaveStore: failed to open '%s' for atomic rename" % _path.get_base_dir())
		return false
	# No remove-then-rename here on purpose: DirAccess.rename() overwrites
	# an existing destination directly (verified on Godot 4.7.1, err==OK),
	# so the target path is never briefly absent mid-save. A prior version
	# of this method deleted the target first — that reopened exactly the
	# "reader observes a half-written/missing save" window save() exists
	# to close, so it's gone. meta_save_store_tests.gd guards against this
	# regression by reading this method's own source text (not by watching
	# _op_log, since a reintroduced deletion call that skips logging itself
	# would otherwise defeat a self-reported check) — see that test for
	# the exact pattern it scans for; deliberately not spelled out
	# literally in this comment so the guard doesn't match its own prose.
	_op_log.append("rename:%s->%s" % [tmp_path, _path])
	var rename_err := dir.rename(tmp_path, _path)
	if rename_err != OK:
		push_error("SaveStore: failed to rename %s -> %s (error %d)" % [tmp_path, _path, rename_err])
		return false
	return true


## Deletes the save file (and any '.tmp'/'.corrupt' siblings), if present.
## Test/debug use only.
func reset() -> void:
	var dir := DirAccess.open(_path.get_base_dir())
	if dir == null:
		return
	for suffix in ["", ".tmp", ".corrupt"]:
		if dir.file_exists(_path + suffix):
			dir.remove(_path + suffix)


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Fragment-economy migration (ADR 0009) — see the class header's own
## section for the summary. Three-way case split, in priority order:
##   1. `data` already has a 'fragments' key -> returned untouched, no
##      matter what 'memory_points' still says (fragments is authoritative
##      the instant it exists; this is the "畸形檔以 fragments 為準" case —
##      a save that was hand-edited or written by a transitional build to
##      carry BOTH fields never gets re-migrated on top of real progress).
##   2. no 'fragments' key, and memory_points > 0 -> migrate: exchange the
##      points 1:1 into fragments split evenly across all three systems
##      (floor(points/3) each), remainder (0..2, from points % 3) added
##      onto 'flesh', then the now-stale 'memory_points' key is DROPPED
##      from the returned Dictionary (not just zeroed — see the class
##      header note on why memory_points had to become optional for this
##      to round-trip through a later save() call cleanly).
##   3. no 'fragments' key, and memory_points <= 0 (or absent) -> nothing to
##      migrate (points economy contributed nothing); returned untouched.
## Called from load() only, on data that has ALREADY passed validate() (or
## _repair_equipped()'s own re-validation) — so 'fragments'/'memory_points',
## if present, are already known to be shape-legal.
func _migrate_fragments(data: Dictionary) -> Dictionary:
	if data.has("fragments"):
		return data
	var points := int(data.get("memory_points", 0))
	if points <= 0:
		return data

	var each := points / 3
	var remainder := points % 3
	var out := data.duplicate(true)
	out["fragments"] = {
		"flesh": each + remainder,
		"mind": each,
		"vision": each,
	}
	out.erase("memory_points")
	return out


## Attempts a narrow repair for a payload whose ONLY validate() violations
## are 'equipped' cross-field ones (an entry no longer present in
## 'heirlooms', or a duplicate entry within 'equipped' itself) — see the
## class header's load() fallback rules. Returns the repaired Dictionary on
## success, or null if repair does not apply (every field OTHER than
## 'equipped's cross-field invariants must already be independently legal —
## a wrong type, a missing field, an unrecognized version, or even a
## duplicate WITHIN 'heirlooms' itself, are all still full-quarantine
## territory; this function does not touch any of those).
##
## Re-validates the repaired candidate before returning it (rather than
## trusting this function's own pre-checks to exactly mirror validate()'s
## rules forever) — if the repair doesn't actually produce something legal,
## this returns null and load() falls through to quarantine as before.
func _repair_equipped(data: Variant) -> Variant:
	if not (data is Dictionary):
		return null
	var d: Dictionary = data

	if not _is_int_value(d.get("version", null)) or int(d.get("version", null)) != SCHEMA_VERSION:
		return null
	# memory_points is OPTIONAL now (see validate()'s own comment) — only a
	# PRESENT-but-invalid value disqualifies repair, not its mere absence.
	var memory_points_v: Variant = d.get("memory_points", null)
	if memory_points_v != null and not _is_nonneg_int(memory_points_v):
		return null
	if not _is_nonneg_int(d.get("runs_completed", null)):
		return null

	var purchased_v: Variant = d.get("purchased", null)
	if not (purchased_v is Dictionary):
		return null
	for key in (purchased_v as Dictionary).keys():
		if not (key is String) or not ((purchased_v as Dictionary)[key] is bool):
			return null

	var heirlooms_v: Variant = d.get("heirlooms", null)
	if not (heirlooms_v is Array):
		return null
	var heirlooms: Array = heirlooms_v
	var seen_heirlooms: Dictionary = {}
	for item in heirlooms:
		if not (item is String):
			return null
		if seen_heirlooms.has(item):
			return null  # a 'heirlooms' duplicate is NOT in this repair's scope
		seen_heirlooms[item] = true

	var equipped_v: Variant = d.get("equipped", null)
	if not (equipped_v is Array):
		return null
	for item in (equipped_v as Array):
		if not (item is String):
			return null

	# Every field is independently legal at this point — the only possible
	# remaining validate() failures are 'equipped's cross-field invariants
	# (not-a-subset-of-heirlooms, or a duplicate within 'equipped'). Repair
	# by dropping any entry not held and deduping, preserving order.
	var repaired_equipped: Array = []
	var seen_equipped: Dictionary = {}
	for item in (equipped_v as Array):
		if not heirlooms.has(item):
			continue
		if seen_equipped.has(item):
			continue
		seen_equipped[item] = true
		repaired_equipped.append(item)

	var out := d.duplicate(true)
	out["equipped"] = repaired_equipped
	if not validate(out).is_empty():
		return null
	return out


## Renames a corrupt save file aside to '<path>.corrupt' so it's preserved
## for inspection instead of silently discarded. Keeps the FIRST quarantine
## sample if one already exists — repeated corruption on subsequent runs
## must not clobber the forensic evidence from the first — and simply
## discards the new corrupt file from the live path in that case (the live
## path still ends up clear either way, which is all load()'s fallback to
## default_data() needs).
func _quarantine_corrupt() -> void:
	var dir := DirAccess.open(_path.get_base_dir())
	if dir == null:
		return
	var corrupt_path := _path + ".corrupt"
	if dir.file_exists(corrupt_path):
		if dir.file_exists(_path):
			dir.remove(_path)
		return
	if dir.file_exists(_path):
		dir.rename(_path, corrupt_path)


func _validate_string_array(errors: Array, value: Variant, field: String) -> void:
	if not (value is Array):
		errors.append("%s must be an array (got %s)" % [field, type_string(typeof(value))])
		return
	for item in (value as Array):
		if not (item is String):
			errors.append("%s: entries must be strings (got %s)" % [field, type_string(typeof(item))])


## `equipped`/`heirlooms` are set-like — a duplicate entry would otherwise
## silently double an heirloom's aggregated effect (HeirloomVault sums per
## entry in the list, not per unique id) the moment such data reached
## HeirloomVault.aggregate_equipped(). Rejecting duplicates here is what
## keeps that scenario from ever reaching a real save file.
func _validate_no_duplicates(errors: Array, arr: Array, field: String) -> void:
	var seen: Dictionary = {}
	for item in arr:
		var key := str(item)
		if seen.has(key):
			errors.append("%s: duplicate entry '%s'" % [field, key])
		else:
			seen[key] = true


## See validate()'s fragments block for when this runs and what it checks.
func _validate_fragments(errors: Array, fragments_v: Variant) -> void:
	if not (fragments_v is Dictionary):
		errors.append("fragments must be a dictionary (got %s)" % type_string(typeof(fragments_v)))
		return
	var fragments: Dictionary = fragments_v
	for key in fragments.keys():
		if not (key is String) or not FRAGMENT_SYSTEMS.has(String(key)):
			errors.append("fragments: unknown system key '%s' (allowed: %s)" % [str(key), str(FRAGMENT_SYSTEMS)])
			continue
		if not _is_nonneg_int(fragments[key]):
			errors.append("fragments['%s'] must be an integer >= 0 (got %s)" % [str(key), str(fragments[key])])


## Promotes clean integer-valued floats (as produced by JSON.parse, which
## has no distinct int type) into real GDScript ints for the int-typed
## schema fields, so callers get real ints back from load().
func _normalize(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	if _is_int_value(out.get("version", null)):
		out["version"] = int(out["version"])
	if _is_int_value(out.get("memory_points", null)):
		out["memory_points"] = int(out["memory_points"])
	if _is_int_value(out.get("runs_completed", null)):
		out["runs_completed"] = int(out["runs_completed"])
	var fragments_v: Variant = out.get("fragments", null)
	if fragments_v is Dictionary:
		for key in (fragments_v as Dictionary).keys():
			if _is_int_value((fragments_v as Dictionary)[key]):
				(fragments_v as Dictionary)[key] = int((fragments_v as Dictionary)[key])
	return out


static func _is_int_value(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return is_finite(v) and floor(v) == v
	return false


static func _is_nonneg_int(v: Variant) -> bool:
	if not _is_int_value(v):
		return false
	return v >= 0
