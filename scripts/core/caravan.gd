class_name Caravan
extends RefCounted
## The player's caravan: money, cargo, food and crew.

var gold: int = 0
var cargo: Dictionary = {}       ## good id -> units (rations included)
var guards: int = 0
var leader_health: int = 100
var days_without_food: int = 0
var _data: GameData


func _init(data: GameData) -> void:
	_data = data
	for gid in data.market_good_ids():
		cargo[gid] = 0


func capacity() -> float:
	return float(_data.rules["caravan"]["wagon_capacity"])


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
	return 1 + guards


func daily_wages() -> int:
	return guards * int(_data.rules["caravan"]["guard_daily_wage"])


func daily_rations() -> int:
	return crew_size() * int(_data.rules["caravan"]["rations_per_person_per_day"])
