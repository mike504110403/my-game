class_name JsonArrayLoader
extends RefCounted
## Shared "read a JSON array of dictionaries from a res:// path" routine
## (P2b debt #5). EventDB (events.json/endings.json), MemoryTree
## (skill_tree.json), and HeirloomVault (heirlooms.json) each used to
## hand-roll an identical open/parse/type-check block differing only in
## their error-message label — this is that block, extracted once.
##
## Also carries the shared "is this JSON-parsed value actually a clean
## integer" check every one of those loaders' schema-number normalization
## needs (JSON.parse() has no distinct int type, so a whole-valued float
## like 5.0 must be promoted to a real int without also accepting a
## genuinely fractional value like 5.5, which validate() should instead
## flag). This unifies on the is_finite()-guarded version MemoryTree/
## HeirloomVault/SaveStore already used independently (floor(INF) == INF is
## true, so a naive floor()-only check would have misclassified an infinite
## value as "clean" — event_db.gd's pre-extraction version had exactly that
## gap, closed here as a side effect of unifying the three).
##
## SaveData (SaveStore's schema) deliberately does NOT go through this
## loader — its root is a single JSON object, not an array, and a type
## refactor unifying it with these three is out of scope for P2b (tracked
## as backlog in .claude/wip.md).

## Loads a JSON array from `path`, appending one human-readable error to
## `errors` (labeled with `label`) for any failure — missing file, I/O
## error, JSON syntax error, or a root that isn't an array — and returning
## an empty Array in every failure case so callers never need a null check.
static func load_array(path: String, label: String, errors: Array) -> Array:
	if not FileAccess.file_exists(path):
		errors.append("%s: file not found at %s" % [label, path])
		return []

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		errors.append("%s: failed to open %s (error %d)" % [label, path, FileAccess.get_open_error()])
		return []

	var text := f.get_as_text()
	var json := JSON.new()
	var parse_err: Error = json.parse(text)
	if parse_err != OK:
		errors.append("%s: JSON syntax error in %s at line %d: %s" % [label, path, json.get_error_line(), json.get_error_message()])
		return []

	var data: Variant = json.data
	if not (data is Array):
		errors.append("%s: root of %s must be a JSON array (got %s)" % [label, path, type_string(typeof(data))])
		return []

	return data


static func is_int_value(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return is_finite(v) and floor(v) == v
	return false
