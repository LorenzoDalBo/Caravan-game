class_name GameData
extends RefCounted
## Static game content loaded from the JSON files in res://data/.
## Holds no run state: everything here is read-only after loading.

const DATA_DIR := "res://data/"

var goods: Array[Dictionary] = []          ## Trade goods, in display order.
var goods_by_id: Dictionary = {}           ## id -> good dictionary (includes rations).
var rations: Dictionary = {}               ## The rations entry (food for the crew).
var water: Dictionary = {}                 ## The water entry (drink on the road).
var factions: Dictionary = {}
var towns: Array[Dictionary] = []
var towns_by_id: Dictionary = {}
var routes: Array[Dictionary] = []
var rules: Dictionary = {}
var combat: Dictionary = {}               ## Contents of combat.json.
var events: Dictionary = {}               ## Contents of events.json.


static func load_default() -> GameData:
	var data := GameData.new()
	data.load_from_dir(DATA_DIR)
	return data


func load_from_dir(dir: String) -> void:
	var goods_json: Dictionary = _read_json(dir.path_join("goods.json"))
	var towns_json: Dictionary = _read_json(dir.path_join("towns.json"))
	rules = _read_json(dir.path_join("rules.json"))
	combat = _read_json(dir.path_join("combat.json"))
	events = _read_json(dir.path_join("events.json"))

	goods.clear()
	goods_by_id.clear()
	for g in goods_json.get("goods", []):
		goods.append(g)
		goods_by_id[g["id"]] = g
	rations = goods_json.get("rations", {})
	goods_by_id[rations["id"]] = rations
	water = goods_json.get("water", {})
	if not water.is_empty():
		goods_by_id[water["id"]] = water
	factions = towns_json.get("factions", {})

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
	if not water.is_empty():
		ids.append(water["id"])
	return ids


## Supplies the crew uses up (not trade goods).
func is_supply(id: String) -> bool:
	return id == rations.get("id", "") or id == water.get("id", "")


func town_faction(town_id: String) -> String:
	return towns_by_id.get(town_id, {}).get("faction", "")


func faction_name(faction_id: String) -> String:
	return factions.get(faction_id, {}).get("name", faction_id)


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


## Danger of the road between two towns (0 = safe, 1 = deadly), or 0 if none.
func route_danger(a: String, b: String) -> float:
	for r in routes:
		if (r["from"] == a and r["to"] == b) or (r["from"] == b and r["to"] == a):
			return float(r.get("danger", 0.0))
	return 0.0


## Fewest travel days between two towns over the road network.
func shortest_days(a: String, b: String) -> int:
	var best := {a: 0}
	var open := [a]
	while not open.is_empty():
		open.sort_custom(func(x, y): return best[x] < best[y])
		var cur: String = open.pop_front()
		if cur == b:
			return best[cur]
		var nb := neighbours(cur)
		for n in nb:
			var d: int = best[cur] + nb[n]
			if not best.has(n) or d < best[n]:
				best[n] = d
				if not open.has(n):
					open.append(n)
	return -1


## Terrain of the road between two towns ("road", "forest", "plain").
func route_terrain(a: String, b: String) -> String:
	for r in routes:
		if (r["from"] == a and r["to"] == b) or (r["from"] == b and r["to"] == a):
			return r.get("terrain", "road")
	return "road"


## Returns a list of human-readable problems; empty when the data is consistent.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if rations.is_empty():
		problems.append("goods.json has no 'rations' entry")
	for t in towns:
		if t.has("faction") and not factions.has(t["faction"]):
			problems.append("town %s has unknown faction '%s'" % [t["id"], t["faction"]])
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
	for wid in combat.get("weapons", {}):
		for sid in combat["weapons"][wid]["skills"]:
			if not combat.get("skills", {}).has(sid):
				problems.append("weapon %s uses unknown skill '%s'" % [wid, sid])
	for aid in combat.get("ambushes", {}):
		for eid in combat["ambushes"][aid]["weights"]:
			if not combat.get("enemies", {}).has(eid):
				problems.append("ambush %s references unknown enemy '%s'" % [aid, eid])
	for terrain in combat.get("terrain_ambushes", {}):
		if not combat.get("maps", {}).has(terrain):
			problems.append("terrain '%s' has no battle map" % terrain)
		for aid in combat["terrain_ambushes"][terrain]:
			if not combat.get("ambushes", {}).has(aid):
				problems.append("terrain %s references unknown ambush '%s'" % [terrain, aid])
	for e in events.get("events", []):
		for c in e.get("choices", []):
			for fx in [c.get("effects", {}), c.get("fail", {})]:
				if fx.has("ambush") and not combat.get("ambushes", {}).has(fx["ambush"]):
					problems.append("event %s uses unknown ambush '%s'" % [e["id"], fx["ambush"]])
				for gid in fx.get("good", {}):
					if not goods_by_id.has(gid):
						problems.append("event %s uses unknown good '%s'" % [e["id"], gid])
	for r in routes:
		if not combat.get("maps", {}).has(r.get("terrain", "road")):
			problems.append("route %s-%s has unknown terrain" % [r["from"], r["to"]])
	for map_id in combat.get("maps", {}):
		var rows: Array = combat["maps"][map_id]
		for row in rows:
			if row.length() != rows[0].length():
				problems.append("map %s rows have different lengths" % map_id)
				break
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
