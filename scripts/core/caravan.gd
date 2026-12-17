class_name Caravan
extends RefCounted
## The player's caravan: money, cargo, food and crew.
## members[0] is always the leader; the rest are guards.
## A member is {"name": String, "weapon": String, "hp": int, "max_hp": int, "leader": bool}.

var gold: int = 0
var oxen: int = 0
var cargo: Dictionary = {}       ## good id -> units (rations included)
var members: Array[Dictionary] = []
var days_without_food: int = 0
var _data: GameData
var _name_index: int = 0

## Leader's health. Kept as a property for the trade screens.
var leader_health: int:
	get:
		return members[0]["hp"]
	set(value):
		members[0]["hp"] = value

## Number of guards. Setting it adds sword guards or removes the last ones.
var guards: int:
	get:
		return members.size() - 1
	set(value):
		while members.size() - 1 > maxi(value, 0):
			members.pop_back()
		while members.size() - 1 < value:
			add_guard("sword")


func _init(data: GameData) -> void:
	_data = data
	for gid in data.market_good_ids():
		cargo[gid] = 0
	var leader: Dictionary = data.combat["crew"]["leader"]
	members.append({
		"name": leader["name"], "weapon": leader["weapon"],
		"hp": int(leader["max_hp"]), "max_hp": int(leader["max_hp"]), "leader": true,
		"wounds": _no_wounds(),
	})


func add_guard(weapon: String) -> Dictionary:
	var crew: Dictionary = _data.combat["crew"]
	var names: Array = crew["guard_names"]
	var used := {}
	for m in members:
		used[m["name"]] = true
	var guard_name := ""
	for i in names.size():
		var candidate: String = names[(_name_index + i) % names.size()]
		if not used.has(candidate):
			guard_name = candidate
			_name_index = (_name_index + i + 1) % names.size()
			break
	if guard_name == "":
		guard_name = "Guard %d" % members.size()
	var g := {
		"name": guard_name, "weapon": weapon,
		"hp": int(crew["guard"]["max_hp"]), "max_hp": int(crew["guard"]["max_hp"]), "leader": false,
		"wounds": _no_wounds(),
	}
	members.append(g)
	return g


func remove_guard(index: int) -> void:
	if index > 0 and index < members.size():
		members.remove_at(index)


static func _no_wounds() -> Dictionary:
	return {"head": 0, "torso": 0, "arms": 0, "legs": 0}


static func wound_total(member: Dictionary) -> int:
	var total := 0
	for part in member.get("wounds", {}):
		total += member["wounds"][part]
	return total


## What the oxen can pull, capped by the wagon itself.
func capacity() -> float:
	var r: Dictionary = _data.rules["caravan"]
	return minf(float(r["wagon_capacity"]), oxen * float(r["capacity_per_ox"]))


func load_weight() -> float:
	var total := 0.0
	for gid in cargo:
		total += cargo[gid] * _data.good_weight(gid)
	return total


func free_weight() -> float:
	return capacity() - load_weight()


## Most units of [param gid] that still fit in the wagon.
func units_that_fit(gid: String) -> int:
	var w := _data.good_weight(gid)
	if w <= 0.0:
		return 1_000_000
	return maxi(0, floori(free_weight() / w + 0.0001))


func rations() -> int:
	return cargo[_data.rations["id"]]


## Leader plus guards.
func crew_size() -> int:
	return members.size()


func daily_wages() -> int:
	return guards * int(_data.rules["caravan"]["guard_daily_wage"])


func daily_rations() -> int:
	return crew_size() * int(_data.rules["caravan"]["rations_per_person_per_day"])
