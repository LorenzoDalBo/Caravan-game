class_name GameData
extends RefCounted
## Static game content loaded from the JSON files in res://data/.
## Holds no run state: everything here is read-only after loading.

const DATA_DIR := "res://data/"

var goods: Array[Dictionary] = []          ## Trade goods, in display order.
var goods_by_id: Dictionary = {}           ## id -> good dictionary (includes rations).
var rations: Dictionary = {}               ## The rations entry (food for the crew).
var towns: Array[Dictionary] = []
var towns_by_id: Dictionary = {}
var routes: Array[Dictionary] = []
var rules: Dictionary = {}


static func load_default() -> GameData:
	var data := GameData.new()
	data.load_from_dir(DATA_DIR)
	return data


func load_from_dir(dir: String) -> void:
	var goods_json: Dictionary = _read_json(dir.path_join("goods.json"))
	var towns_json: Dictionary = _read_json(dir.path_join("towns.json"))
	rules = _read_json(dir.path_join("rules.json"))

	goods.clear()
	goods_by_id.clear()
	for g in goods_json.get("goods", []):
		goods.append(g)
		goods_by_id[g["id"]] = g
	rations = goods_json.get("rations", {})
	goods_by_id[rations["id"]] = rations

	towns.clear()
	towns_by_id.clear()
	for t in towns_json.get("towns", []):
		towns.append(t)
		towns_by_id[t["id"]] = t

	routes.clear()
	for r in towns_json.get("routes", []):
		routes.append(r)

	var problems := validate()
	for p in problems:
		push_error("Game data: " + p)


## Ids of every good a market trades: the trade goods, then rations.
func market_good_ids() -> Array[String]:
	var ids: Array[String] = []
	for g in goods:
		ids.append(g["id"])
	ids.append(rations["id"])
	return ids


func good_name(id: String) -> String:
	return goods_by_id.get(id, {}).get("name", id)


func good_weight(id: String) -> float:
	return float(goods_by_id.get(id, {}).get("weight", 0.0))


func town_name(id: String) -> String:
	return towns_by_id.get(id, {}).get("name", id)


## Towns reachable directly from [param town_id], as {town_id: days}.
func neighbours(town_id: String) -> Dictionary:
	var result := {}
	for r in routes:
		if r["from"] == town_id:
			result[r["to"]] = int(r["days"])
		elif r["to"] == town_id:
			result[r["from"]] = int(r["days"])
	return result


## Returns a list of human-readable problems; empty when the data is consistent.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if rations.is_empty():
		problems.append("goods.json has no 'rations' entry")
	for t in towns:
		for key in ["produces", "consumes"]:
			for gid in t.get(key, []):
				if not goods_by_id.has(gid):
					problems.append("town %s %s unknown good '%s'" % [t["id"], key, gid])
	for r in routes:
		for key in ["from", "to"]:
			if not towns_by_id.has(r[key]):
				problems.append("route references unknown town '%s'" % r[key])
		if int(r.get("days", 0)) <= 0:
			problems.append("route %s-%s must take at least 1 day" % [r["from"], r["to"]])
	var start_town: String = rules.get("start", {}).get("town", "")
	if not towns_by_id.has(start_town):
		problems.append("rules.json start town '%s' does not exist" % start_town)
	return problems


static func _read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read %s" % path)
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Invalid JSON in %s" % path)
		return {}
	return parsed
