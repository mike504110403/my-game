class_name HeirloomVault
extends RefCounted
## HeirloomVault — the trophy case of "heirloom" items granted for reaching
## specific story endings, loaded from heirlooms.json. Held heirlooms can
## be equipped (within a slot budget) to bring a passive bonus into the
## next run.
##
## Item schema:
##   {id, name_key, desc_key, source_ending:str, effects:[{op, value}]}
##   effect.op whitelist: max_hp / max_san / start_san_bonus / start_item
##   start_item is the one exception: instead of a numeric 'value' it
##   carries an item id string under the 'item' key (effect shape
##   {op:"start_item", item:str}), since "value" has no numeric meaning
##   there.
##
## effects is an ARRAY (not a single dict) because one heirloom can carry
## more than one effect at once (e.g. spiral_sigil: a SAN penalty bundled
## with a starting item) — validate() checks every array entry.
##
## Public API (the seam P2b's meta UI/run-start code will depend on):
##   grant_for_ending(ending_id, save) -> Array[String]   (newly granted ids)
##   can_equip(id, save, slots) -> {ok, reason}
##   equip(id, save, slots) -> {ok, reason}                (mutates `save` on success)
##   unequip(id, save) -> {ok, reason}                     (mutates `save` on success)
##   aggregate_equipped(save) -> Dictionary
##   get_item(id) -> Dictionary                            (deep copy; {} if unknown)
##   all_items() -> Array                                  (deep copies, file order)
##   validate_data() -> Array[String]        (schema + structural only; safe
##                                            against an exported build — see
##                                            its own doc comment. This is
##                                            what main_menu.gd's three-way
##                                            start gate calls, P2b)
##   validate_translations() -> Array[String] (dev-time only: strings.csv vs.
##                                             compiled .translation)
##   validate() -> Array[String]           (validate_data() + validate_translations();
##                                          kept for tests/dev tooling that want
##                                          "is everything legal" in one call)
##
## Self-contained on purpose (no EventDB dependency) — same discipline as
## MemoryTree, see that file's header for the rationale. TranslationCheck
## (src/data/translation_check.gd) is the one shared exception, per P2b
## debt #4.

const DEFAULT_PATH := "res://data/heirlooms.json"

const ALLOWED_OPS: Array[String] = ["max_hp", "max_san", "start_san_bonus", "start_item"]

var _path: String
var _items: Dictionary = {}
var _item_order: Array = []
var _load_errors: Array = []
var _loaded := false


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


## Returns `id`'s full item dict (deep copy; safe to mutate), or {} if `id`
## isn't a known heirloom — same shape/contract as EventDB.get_event(). Added
## in P2b for the UI seam (ending.gd's newly-granted-heirloom display,
## scenes/meta.gd's vault listing) — P2a never needed to look up a single
## item's display fields (name_key/desc_key) outside validate()'s own loop.
func get_item(id: String) -> Dictionary:
	_load()
	var item: Dictionary = _items.get(id, {})
	return item.duplicate(true)


## Returns every heirloom (deep copies, file order; safe to mutate) — same
## shape/contract as EventDB.all_events(). Added in P2b for scenes/meta.gd's
## vault listing, which must show all 3 heirlooms (owned or not, per the
## brief's "未獲得顯示剪影名「???」" rule) rather than just the ones a save
## happens to hold.
func all_items() -> Array:
	_load()
	var out: Array = []
	for id in _item_order:
		out.append((_items[id] as Dictionary).duplicate(true))
	return out


## Grants every heirloom sourced from `ending_id` that `save` doesn't
## already hold. Mutates save["heirlooms"] in place and returns the ids
## newly granted (empty if none, e.g. the player already holds everything
## tied to this ending — reaching the same ending again never re-grants).
func grant_for_ending(ending_id: String, save: Dictionary) -> Array:
	_load()
	var held: Array = save.get("heirlooms", [])
	var granted: Array = []
	for id in _item_order:
		var item: Dictionary = _items[id]
		if String(item.get("source_ending", "")) != ending_id:
			continue
		if held.has(id):
			continue
		held.append(id)
		granted.append(id)
	save["heirlooms"] = held
	return granted


## Reasons: "unknown_heirloom" / "not_owned" / "already_equipped" / "no_free_slots".
func can_equip(id: String, save: Dictionary, slots: int) -> Dictionary:
	_load()
	if not _items.has(id):
		return {"ok": false, "reason": "unknown_heirloom"}

	var held: Array = save.get("heirlooms", [])
	if not held.has(id):
		return {"ok": false, "reason": "not_owned"}

	var equipped: Array = save.get("equipped", [])
	if equipped.has(id):
		return {"ok": false, "reason": "already_equipped"}
	if equipped.size() >= slots:
		return {"ok": false, "reason": "no_free_slots"}

	return {"ok": true, "reason": ""}


func equip(id: String, save: Dictionary, slots: int) -> Dictionary:
	var check := can_equip(id, save, slots)
	if not check.get("ok", false):
		return check
	var equipped: Array = save.get("equipped", [])
	equipped.append(id)
	save["equipped"] = equipped
	return {"ok": true, "reason": ""}


## Reason on failure: "not_equipped".
func unequip(id: String, save: Dictionary) -> Dictionary:
	var equipped: Array = save.get("equipped", [])
	if not equipped.has(id):
		return {"ok": false, "reason": "not_equipped"}
	equipped.erase(id)
	save["equipped"] = equipped
	return {"ok": true, "reason": ""}


## Sums the effects of every heirloom currently equipped in `save`.
## Shape mirrors MemoryTree.aggregate_effects() in spirit (a flat
## Dictionary summing effect values by kind, defaulting to zero/empty) —
## the keys differ because heirloom ops differ from skill-tree ops.
func aggregate_equipped(save: Dictionary) -> Dictionary:
	_load()
	var out := {
		"max_hp_bonus": 0,
		"max_san_bonus": 0,
		"start_san_bonus": 0,
		"start_items": [],
	}
	var equipped: Array = save.get("equipped", [])
	for id in equipped:
		if not _items.has(id):
			continue
		var item: Dictionary = _items[id]
		for effect_v in (item.get("effects", []) as Array):
			if not (effect_v is Dictionary):
				continue
			var effect: Dictionary = effect_v
			var op := String(effect.get("op", ""))
			match op:
				"max_hp":
					out["max_hp_bonus"] += int(effect.get("value", 0))
				"max_san":
					out["max_san_bonus"] += int(effect.get("value", 0))
				"start_san_bonus":
					out["start_san_bonus"] += int(effect.get("value", 0))
				"start_item":
					out["start_items"].append(String(effect.get("item", "")))
	return out


## Validates schema + structural rules only (id uniqueness/load errors,
## effect whitelist, source_ending shape) — NEVER reads translations/
## strings.csv, so this is safe to call against a real exported build. This
## is what main_menu.gd's three-way start gate calls (see that scene's doc
## comment) — mirrors EventDB.validate_data()'s exact split rationale, see
## MemoryTree.validate_data()'s doc comment for the full explanation (this
## module's split was added at the same time, for the same reason).
## Includes any load-time errors. Returns an array of human-readable error
## strings; empty == legal.
func validate_data() -> Array:
	_load()
	var errors: Array = []
	errors.append_array(_load_errors)

	if _item_order.is_empty():
		errors.append("heirlooms: no heirlooms loaded from %s" % _path)
		return errors

	for id in _item_order:
		var item: Dictionary = _items[id]
		var where := "heirloom '%s'" % id

		if String(item.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)
		if String(item.get("desc_key", "")) == "":
			errors.append("%s: missing desc_key" % where)

		var source := String(item.get("source_ending", ""))
		if source == "":
			errors.append("%s: missing source_ending" % where)
		elif not source.begins_with("ending_"):
			errors.append("%s: source_ending '%s' does not look like an ending id (expected 'ending_*')" % [where, source])

		var effects: Variant = item.get("effects", null)
		if not (effects is Array) or (effects as Array).is_empty():
			errors.append("%s: effects must be a non-empty array" % where)
		else:
			for j in range((effects as Array).size()):
				_validate_effect(errors, "%s effects[%d]" % [where, j], (effects as Array)[j])

	return errors


## Validates translation completeness: name_key/desc_key sets against
## translations/strings.csv (dev-time only — see validate_data()'s doc
## comment for why). Returns an array of human-readable error strings;
## empty == legal.
func validate_translations() -> Array:
	_load()
	var errors: Array = []
	TranslationCheck.validate_keys(_collect_translation_keys(), errors)
	return errors


## Union of validate_data() and validate_translations() for callers that
## want "is everything legal" in one call (tests, dev tooling). Production
## code should reach for validate_data() specifically — see its doc comment
## for why main_menu.gd's start gate must never depend on this wider check.
func validate() -> Array:
	var errors := validate_data()
	errors.append_array(validate_translations())
	return errors


func _collect_translation_keys() -> Array:
	var keys: Array = []
	for id in _item_order:
		var item: Dictionary = _items[id]
		if String(item.get("name_key", "")) != "":
			keys.append(item["name_key"])
		if String(item.get("desc_key", "")) != "":
			keys.append(item["desc_key"])
	return keys


func reload() -> void:
	_loaded = false
	_items.clear()
	_item_order.clear()
	_load_errors.clear()
	_load()


# ---------------------------------------------------------------------------
# Internal: loading
# ---------------------------------------------------------------------------

func _load() -> void:
	if _loaded:
		return
	_items.clear()
	_item_order.clear()
	_load_errors.clear()

	var raw: Array = JsonArrayLoader.load_array(_path, "heirlooms", _load_errors)
	for i in range(raw.size()):
		var where := "heirlooms[%d]" % i
		var entry: Variant = raw[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var item: Dictionary = entry
		var id := String(item.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _items.has(id):
			_load_errors.append("%s: duplicate id '%s', dropped" % [where, id])
			continue
		_normalize_item_numbers(item)
		_items[id] = item
		_item_order.append(id)

	_loaded = true


func _normalize_item_numbers(item: Dictionary) -> void:
	var effects: Variant = item.get("effects", null)
	if not (effects is Array):
		return
	for effect_v in (effects as Array):
		if not (effect_v is Dictionary):
			continue
		var effect: Dictionary = effect_v
		if effect.has("value") and JsonArrayLoader.is_int_value(effect["value"]):
			effect["value"] = int(effect["value"])


# ---------------------------------------------------------------------------
# Internal: validation
# ---------------------------------------------------------------------------

func _validate_effect(errors: Array, where: String, effect_v: Variant) -> void:
	if not (effect_v is Dictionary):
		errors.append("%s: not a dictionary" % where)
		return
	var effect: Dictionary = effect_v
	var op := String(effect.get("op", ""))
	if not ALLOWED_OPS.has(op):
		errors.append("%s: op '%s' not in whitelist %s" % [where, op, str(ALLOWED_OPS)])
		return
	if op == "start_item":
		if String(effect.get("item", "")) == "":
			errors.append("%s: start_item effect requires a non-empty 'item'" % where)
	else:
		var value_v: Variant = effect.get("value", null)
		if not JsonArrayLoader.is_int_value(value_v):
			errors.append("%s: value must be an integer (got %s)" % [where, str(value_v)])
