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
##                                 'version')
##
## save() writes atomically: the payload is written to a '<path>.tmp'
## sibling first, then the sibling is renamed onto the real path. A reader
## can therefore never observe a half-written save file. save() also
## refuses (returns false, writes nothing) if the payload doesn't pass the
## same schema validate() load() uses.
##
## Schema v1 (SCHEMA_VERSION):
##   {
##     version: int (must equal SCHEMA_VERSION),
##     memory_points: int >= 0,
##     purchased: { node_id: String -> bool },
##     heirlooms: [String],   -- owned heirloom ids
##     equipped: [String],    -- equipped heirloom ids (subset of heirlooms)
##     runs_completed: int >= 0,
##   }
##
## Path is injectable via the constructor (default: the real user save
## path) precisely so tests never touch the real player's save file.

const DEFAULT_PATH := "user://sanity_toll_save.json"
const SCHEMA_VERSION := 1

var _path: String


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
		push_error("SaveStore: %s failed validation, quarantining: %s" % [_path, str(errors)])
		_quarantine_corrupt()
		return default_data()

	return _normalize(data)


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

	if not _is_nonneg_int(d.get("memory_points", null)):
		errors.append("memory_points must be an integer >= 0 (got %s)" % str(d.get("memory_points", null)))

	var purchased_v: Variant = d.get("purchased", null)
	if not (purchased_v is Dictionary):
		errors.append("purchased must be a dictionary (got %s)" % type_string(typeof(purchased_v)))
	else:
		for key in (purchased_v as Dictionary).keys():
			if not (key is String):
				errors.append("purchased: keys must be strings (got %s)" % type_string(typeof(key)))
			elif not ((purchased_v as Dictionary)[key] is bool):
				errors.append("purchased['%s'] must be a bool" % str(key))

	_validate_string_array(errors, d.get("heirlooms", null), "heirlooms")
	_validate_string_array(errors, d.get("equipped", null), "equipped")

	if not _is_nonneg_int(d.get("runs_completed", null)):
		errors.append("runs_completed must be an integer >= 0 (got %s)" % str(d.get("runs_completed", null)))

	return errors


## Atomically writes `data` to the save path. Refuses (returns false,
## writes nothing) if `data` fails validate(). Returns true on success.
func save(data: Dictionary) -> bool:
	var errors := validate(data)
	if not errors.is_empty():
		push_error("SaveStore: refusing to save invalid data: %s" % str(errors))
		return false

	var tmp_path := _path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("SaveStore: failed to open %s for write (error %d)" % [tmp_path, FileAccess.get_open_error()])
		return false
	f.store_string(JSON.stringify(_normalize(data)))
	f.close()

	var dir := DirAccess.open("user://")
	if dir == null:
		push_error("SaveStore: failed to open user:// directory for atomic rename")
		return false
	if dir.file_exists(_path):
		var rm_err := dir.remove(_path)
		if rm_err != OK:
			push_error("SaveStore: failed to remove existing %s before rename (error %d)" % [_path, rm_err])
			return false
	var rename_err := dir.rename(tmp_path, _path)
	if rename_err != OK:
		push_error("SaveStore: failed to rename %s -> %s (error %d)" % [tmp_path, _path, rename_err])
		return false
	return true


## Deletes the save file, if present. Test/debug use only.
func reset() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	if dir.file_exists(_path):
		dir.remove(_path)
	if dir.file_exists(_path + ".tmp"):
		dir.remove(_path + ".tmp")


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Renames a corrupt save file aside to '<path>.corrupt' so it's preserved
## for inspection instead of silently discarded. Overwrites any previous
## quarantine file (only the latest corruption matters).
func _quarantine_corrupt() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	var corrupt_path := _path + ".corrupt"
	if dir.file_exists(corrupt_path):
		dir.remove(corrupt_path)
	if dir.file_exists(_path):
		dir.rename(_path, corrupt_path)


func _validate_string_array(errors: Array, value: Variant, field: String) -> void:
	if not (value is Array):
		errors.append("%s must be an array (got %s)" % [field, type_string(typeof(value))])
		return
	for item in (value as Array):
		if not (item is String):
			errors.append("%s: entries must be strings (got %s)" % [field, type_string(typeof(item))])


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
	return out


static func _is_int_value(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return floor(v) == v
	return false


static func _is_nonneg_int(v: Variant) -> bool:
	if not _is_int_value(v):
		return false
	return v >= 0
