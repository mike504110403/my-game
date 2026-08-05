class_name MemoryTree
extends RefCounted
## MemoryTree — the meta-progression skill tree players spend "memory
## points" (residue carried across runs) on, loaded from skill_tree.json.
##
## Node schema:
##   {id, name_key, desc_key, cost:int>0, requires:[node_id], effect:{op, value:int}}
##   effect.op whitelist: max_hp / max_san / item_slot / foresight / insight_always
##
## validate() checks: id uniqueness (duplicates dropped at load, same
## discipline as EventDB), every requires target exists, no cycle in the
## requires graph, effect.op is in the whitelist, cost/value are integers
## in range.
##
## Public API (the seam P2b's meta UI/settlement code will depend on):
##   can_buy(id, save) -> {ok, reason}
##   buy(id, save) -> {ok, reason}         (mutates `save` in place on success)
##   aggregate_effects(save) -> Dictionary
##   validate() -> Array[String]           (empty == data is legal)
##
## This module deliberately does NOT depend on EventDB — it re-implements
## the same JSON-load-and-validate discipline (self-contained on purpose,
## per the P2a brief: this module must be testable/usable with zero
## coupling to the P1 event engine).

const DEFAULT_PATH := "res://data/skill_tree.json"

const ALLOWED_OPS: Array[String] = ["max_hp", "max_san", "item_slot", "foresight", "insight_always"]

var _path: String
var _nodes: Dictionary = {}
var _node_order: Array = []
var _load_errors: Array = []
var _loaded := false


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


## Whether `id` can currently be bought against `save`'s state. Reasons:
## "unknown_node" / "already_purchased" / "requires_not_met" / "insufficient_points".
func can_buy(id: String, save: Dictionary) -> Dictionary:
	_load()
	if not _nodes.has(id):
		return {"ok": false, "reason": "unknown_node"}

	var purchased: Dictionary = save.get("purchased", {})
	if bool(purchased.get(id, false)):
		return {"ok": false, "reason": "already_purchased"}

	var node: Dictionary = _nodes[id]
	var requires: Array = node.get("requires", [])
	for req in requires:
		if not bool(purchased.get(String(req), false)):
			return {"ok": false, "reason": "requires_not_met"}

	var cost := int(node.get("cost", 0))
	if int(save.get("memory_points", 0)) < cost:
		return {"ok": false, "reason": "insufficient_points"}

	return {"ok": true, "reason": ""}


## Buys `id` against `save`. On success, mutates `save` in place (deducts
## cost from memory_points, marks purchased[id] = true) and returns
## {ok: true, reason: ""}. On failure, `save` is left untouched and the
## can_buy() rejection reason is returned verbatim.
func buy(id: String, save: Dictionary) -> Dictionary:
	var check := can_buy(id, save)
	if not check.get("ok", false):
		return check

	var node: Dictionary = _nodes[id]
	var cost := int(node.get("cost", 0))
	save["memory_points"] = int(save.get("memory_points", 0)) - cost

	var purchased: Dictionary = save.get("purchased", {})
	purchased[id] = true
	save["purchased"] = purchased

	return {"ok": true, "reason": ""}


## Sums the effects of every node marked purchased in `save`.
func aggregate_effects(save: Dictionary) -> Dictionary:
	_load()
	var out := {
		"max_hp_bonus": 0,
		"max_san_bonus": 0,
		"item_slots": 0,
		"foresight_charges": 0,
		"insight_always": false,
	}
	var purchased: Dictionary = save.get("purchased", {})
	for id in _node_order:
		if not bool(purchased.get(id, false)):
			continue
		var node: Dictionary = _nodes[id]
		var effect: Dictionary = node.get("effect", {})
		var op := String(effect.get("op", ""))
		var value := int(effect.get("value", 0))
		match op:
			"max_hp":
				out["max_hp_bonus"] += value
			"max_san":
				out["max_san_bonus"] += value
			"item_slot":
				out["item_slots"] += value
			"foresight":
				out["foresight_charges"] += value
			"insight_always":
				out["insight_always"] = true
	return out


## Validates the loaded skill tree. Includes any load-time errors
## (malformed entries dropped while reading skill_tree.json — nothing is
## silently discarded). Returns an array of human-readable error strings;
## empty == legal.
func validate() -> Array:
	_load()
	var errors: Array = []
	errors.append_array(_load_errors)

	if _node_order.is_empty():
		errors.append("skill_tree: no nodes loaded from %s" % _path)
		return errors

	for id in _node_order:
		var node: Dictionary = _nodes[id]
		var where := "skill node '%s'" % id

		if String(node.get("name_key", "")) == "":
			errors.append("%s: missing name_key" % where)
		if String(node.get("desc_key", "")) == "":
			errors.append("%s: missing desc_key" % where)

		var cost_v: Variant = node.get("cost", null)
		if not _is_int_value(cost_v) or int(cost_v) <= 0:
			errors.append("%s: cost must be an integer > 0 (got %s)" % [where, str(cost_v)])

		var requires: Variant = node.get("requires", null)
		if not (requires is Array):
			errors.append("%s: requires must be an array" % where)
		else:
			for req in (requires as Array):
				if not _nodes.has(String(req)):
					errors.append("%s: requires target '%s' does not exist" % [where, str(req)])

		_validate_effect(errors, where, node.get("effect", null))

	_validate_no_cycles(errors)
	MetaTranslationCheck.validate_keys(_collect_translation_keys(), errors)
	return errors


func _collect_translation_keys() -> Array:
	var keys: Array = []
	for id in _node_order:
		var node: Dictionary = _nodes[id]
		if String(node.get("name_key", "")) != "":
			keys.append(node["name_key"])
		if String(node.get("desc_key", "")) != "":
			keys.append(node["desc_key"])
	return keys


func reload() -> void:
	_loaded = false
	_nodes.clear()
	_node_order.clear()
	_load_errors.clear()
	_load()


# ---------------------------------------------------------------------------
# Internal: loading
# ---------------------------------------------------------------------------

func _load() -> void:
	if _loaded:
		return
	_nodes.clear()
	_node_order.clear()
	_load_errors.clear()

	var raw: Array = _load_json_array(_path)
	for i in range(raw.size()):
		var where := "skill_tree[%d]" % i
		var entry: Variant = raw[i]
		if not (entry is Dictionary):
			_load_errors.append("%s: not a dictionary, dropped" % where)
			continue
		var node: Dictionary = entry
		var id := String(node.get("id", ""))
		if id == "":
			_load_errors.append("%s: missing or empty id, dropped" % where)
			continue
		if _nodes.has(id):
			_load_errors.append("%s: duplicate id '%s', dropped" % [where, id])
			continue
		_normalize_node_numbers(node)
		_nodes[id] = node
		_node_order.append(id)

	_loaded = true


func _load_json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		_load_errors.append("skill_tree: file not found at %s" % path)
		return []

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_load_errors.append("skill_tree: failed to open %s (error %d)" % [path, FileAccess.get_open_error()])
		return []

	var text := f.get_as_text()
	var json := JSON.new()
	var parse_err: Error = json.parse(text)
	if parse_err != OK:
		_load_errors.append("skill_tree: JSON syntax error in %s at line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return []

	var data: Variant = json.data
	if not (data is Array):
		_load_errors.append("skill_tree: root of %s must be a JSON array (got %s)" % [path, type_string(typeof(data))])
		return []

	return data


func _normalize_node_numbers(node: Dictionary) -> void:
	if _is_int_value(node.get("cost", null)):
		node["cost"] = int(node["cost"])
	var effect: Variant = node.get("effect", null)
	if effect is Dictionary and (effect as Dictionary).has("value") and _is_int_value((effect as Dictionary)["value"]):
		(effect as Dictionary)["value"] = int((effect as Dictionary)["value"])


# ---------------------------------------------------------------------------
# Internal: validation
# ---------------------------------------------------------------------------

func _validate_effect(errors: Array, where: String, effect: Variant) -> void:
	if not (effect is Dictionary):
		errors.append("%s: effect must be a dictionary" % where)
		return
	var effect_dict: Dictionary = effect
	var op := String(effect_dict.get("op", ""))
	if not ALLOWED_OPS.has(op):
		errors.append("%s: effect.op '%s' not in whitelist %s" % [where, op, str(ALLOWED_OPS)])
	var value_v: Variant = effect_dict.get("value", null)
	if not _is_int_value(value_v):
		errors.append("%s: effect.value must be an integer (got %s)" % [where, str(value_v)])


## Cycle detection over the requires graph (a node "depends on" everything
## in its requires array). Uses the classic white/gray/black DFS coloring;
## a "gray" (in-progress) node reached again means a cycle.
func _validate_no_cycles(errors: Array) -> void:
	var state: Dictionary = {}
	for id in _node_order:
		if int(state.get(id, 0)) == 0:
			if _has_cycle(id, state):
				errors.append("skill_tree: cycle detected in requires graph involving '%s'" % id)
				return


func _has_cycle(id: String, state: Dictionary) -> bool:
	state[id] = 1
	var node: Dictionary = _nodes.get(id, {})
	var requires: Variant = node.get("requires", [])
	if requires is Array:
		for req_v in (requires as Array):
			var req := String(req_v)
			if not _nodes.has(req):
				continue
			var st := int(state.get(req, 0))
			if st == 1:
				return true
			if st == 0 and _has_cycle(req, state):
				return true
	state[id] = 2
	return false


static func _is_int_value(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return is_finite(v) and floor(v) == v
	return false
