class_name Caravan
extends RefCounted
## The player's caravan: money, cargo, food and crew.
## members[0] is always the leader; the rest are guards.
## A member is {"name": String, "weapon": String, "hp": int, "max_hp": int, "leader": bool}.

var gold: int = 0
var oxen: int = 0
var sealed_cargo_kg: float = 0.0   ## contract crates: count toward load, cannot be sold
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


## Adds a guard. With no [param guard_name] the next free name is used.
func add_guard(weapon: String, trait_id: String = "steady", guard_name: String = "") -> Dictionary:
	var g := make_guard(weapon, trait_id, guard_name)
	members.append(g)
	return g


## Builds a guard record without adding it (used for recruits in town).
func make_guard(weapon: String, trait_id: String = "steady", guard_name: String = "", taken: Array = []) -> Dictionary:
	var crew: Dictionary = _data.combat["crew"]
	if guard_name == "":
		guard_name = next_free_name(taken)
	var t: Dictionary = _data.combat["traits"].get(trait_id, {})
	var max_hp := int(crew["guard"]["max_hp"]) + int(t.get("max_hp_bonus", 0))
	return {
		"name": guard_name, "weapon": weapon, "trait": trait_id,
		"hp": max_hp, "max_hp": max_hp, "leader": false,
		"wounds": _no_wounds(), "order": "attack",
		"morale": int(_data.combat["morale"]["start"]),
	}


func next_free_name(taken: Array = []) -> String:
	var names: Array = _data.combat["crew"]["guard_names"]
	var used := {}
	for m in members:
		used[m["name"]] = true
	for n in taken:
		used[n] = true
	for i in names.size():
		var candidate: String = names[(_name_index + i) % names.size()]
		if not used.has(candidate):
			_name_index = (_name_index + i + 1) % names.size()
			return candidate
	return "Guard %d" % (members.size() + taken.size())


func trait_of(member: Dictionary) -> Dictionary:
	return _data.combat["traits"].get(member.get("trait", "steady"), {})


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


## What the oxen can pull (or the crew by hand, with no oxen), capped by the wagon itself.
func capacity() -> float:
	var r: Dictionary = _data.rules["caravan"]
	var pulled := maxf(float(r.get("hand_capacity", 0)), oxen * float(r["capacity_per_ox"]))
	return minf(float(r["wagon_capacity"]), pulled)


func load_weight() -> float:
	var total := sealed_cargo_kg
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


func water() -> int:
	return cargo.get(_data.water.get("id", ""), 0)


## Water barrels the crew drinks per day on a road of the given terrain.
func daily_water(terrain: String = "road") -> int:
	var r: Dictionary = _data.rules["caravan"]
	var mult := float(r.get("terrain_water_mult", {}).get(terrain, 1.0))
	return ceili(crew_size() * int(r.get("water_per_person_per_day", 1)) * mult)


func sick_count() -> int:
	var n := 0
	for m in members:
		if int(m.get("sick", 0)) > 0:
			n += 1
	return n


## Leader plus guards.
func crew_size() -> int:
	return members.size()


func daily_wages() -> int:
	return guards * int(_data.rules["caravan"]["guard_daily_wage"])


func daily_rations() -> int:
	var per := int(_data.rules["caravan"]["rations_per_person_per_day"])
	var total := 0
	for m in members:
		total += int(trait_of(m).get("rations", per))
	return total


## Changes a guard's morale, applying their trait (loss multiplier, floor).
func change_morale(member: Dictionary, delta: int) -> void:
	if member.get("leader", false):
		return
	var t := trait_of(member)
	var mo: Dictionary = _data.combat["morale"]
	if delta < 0:
		delta = roundi(delta * float(t.get("morale_loss_mult", 1.0)))
	var floor_value := int(t.get("morale_floor", 0))
	member["morale"] = clampi(int(member.get("morale", mo["start"])) + delta, floor_value, int(mo["max"]))
