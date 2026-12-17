class_name Market
extends RefCounted
## One town's market. Prices come from supply and demand:
## each good has a target stock; when the stock is below target the price
## rises, when above it falls. Every day the stock drifts back to the target.

var town_id: String
var _data: GameData
var _equilibrium_price: Dictionary = {}   ## good id -> price when stock == target
var _target_stock: Dictionary = {}        ## good id -> target stock
var stock: Dictionary = {}                ## good id -> current stock (float)
## Price edge from the player's reputation here: buy cheaper, sell dearer.
var reputation_bonus: float = 0.0


func _init(data: GameData, p_town_id: String) -> void:
	_data = data
	town_id = p_town_id
	var town: Dictionary = data.towns_by_id[town_id]
	var m: Dictionary = data.rules["market"]
	for gid in data.market_good_ids():
		var base := float(data.goods_by_id[gid]["base_price"])
		var mod := float(m["neutral_price_mod"])
		var target := float(m["neutral_stock"])
		if gid == data.rations["id"]:
			mod = float(town.get("ration_price_mod", 1.0))
			target = float(m["produced_stock"])
		elif gid == data.water.get("id", ""):
			mod = float(town.get("water_price_mod", 1.0))
			target = float(m["produced_stock"])
		elif gid in town.get("produces", []):
			mod = float(m["produced_price_mod"])
			target = float(m["produced_stock"])
		elif gid in town.get("consumes", []):
			mod = float(m["consumed_price_mod"])
			target = float(m["consumed_stock"])
		_equilibrium_price[gid] = base * mod
		_target_stock[gid] = target
		stock[gid] = target


## Mid price before the buy/sell spread, for the current stock level.
func mid_price(gid: String, stock_offset: float = 0.0) -> float:
	var m: Dictionary = _data.rules["market"]
	var eq: float = _equilibrium_price[gid]
	var s: float = max(stock[gid] + stock_offset, 1.0)
	var factor := pow(_target_stock[gid] / s, float(m["price_elasticity"]))
	factor = clampf(factor, float(m["min_price_factor"]), float(m["max_price_factor"]))
	return eq * factor


## What the player pays for the next unit.
func buy_price(gid: String, stock_offset: float = 0.0) -> int:
	var spread := float(_data.rules["market"]["buy_sell_spread"])
	return maxi(1, roundi(mid_price(gid, stock_offset) * (1.0 + spread / 2.0) * (1.0 - reputation_bonus)))


## What the player receives for the next unit.
func sell_price(gid: String, stock_offset: float = 0.0) -> int:
	var spread := float(_data.rules["market"]["buy_sell_spread"])
	return maxi(1, roundi(mid_price(gid, stock_offset) * (1.0 - spread / 2.0) * (1.0 + reputation_bonus)))


## Whole units the market can still sell.
func available(gid: String) -> int:
	return maxi(0, floori(stock[gid]) - 1)


## Total cost of buying [param qty] units, priced one unit at a time.
func quote_buy(gid: String, qty: int) -> int:
	var total := 0
	for i in qty:
		total += buy_price(gid, -i)
	return total


## Total revenue from selling [param qty] units, priced one unit at a time.
func quote_sell(gid: String, qty: int) -> int:
	var total := 0
	for i in qty:
		total += sell_price(gid, i)
	return total


func apply_buy(gid: String, qty: int) -> void:
	stock[gid] -= qty


func apply_sell(gid: String, qty: int) -> void:
	stock[gid] += qty


## Advance one day: stock moves part of the way back to its target.
func tick_day() -> void:
	var rate := float(_data.rules["market"]["daily_restock_rate"])
	for gid in stock.keys():
		stock[gid] += (_target_stock[gid] - stock[gid]) * rate


func target_stock(gid: String) -> float:
	return _target_stock[gid]


func to_dict() -> Dictionary:
	return {"town_id": town_id, "stock": stock.duplicate()}
