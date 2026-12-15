class_name GameState
extends RefCounted
## All the state of one run, plus the actions the player can take.
## Pure logic with no nodes, so it can be tested headless.
## Every action returns {"ok": bool, "message": String}.

signal changed
signal message_logged(text: String)

var data: GameData
var day: int = 1
var current_town: String = ""
var caravan: Caravan
var markets: Dictionary = {}     ## town id -> Market
var notebook: Dictionary = {}    ## town id -> {"day": int, "prices": {gid: {"buy": int, "sell": int}}}
var log_lines: Array[String] = []
var game_over: bool = false


func _init(p_data: GameData) -> void:
	data = p_data
	var start: Dictionary = data.rules["start"]
	current_town = start["town"]
	caravan = Caravan.new(data)
	caravan.gold = int(start["gold"])
	caravan.guards = int(start["guards"])
	caravan.cargo[data.rations["id"]] = int(start["rations"])
	for t in data.towns:
		markets[t["id"]] = Market.new(data, t["id"])
	_record_prices(current_town)
	_log("Day %d. Your caravan stands in %s." % [day, data.town_name(current_town)])


func market() -> Market:
	return markets[current_town]


# --- Trading -----------------------------------------------------------------

## Largest quantity the player could buy right now (money, stock and space).
func max_buyable(gid: String) -> int:
	var m := market()
	var limit := mini(m.available(gid), caravan.units_that_fit(gid))
	var qty := 0
	var spent := 0
	while qty < limit:
		var next := m.buy_price(gid, -qty)
		if spent + next > caravan.gold:
			break
		spent += next
		qty += 1
	return qty


func buy(gid: String, qty: int) -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	if qty <= 0:
		return _fail("Nothing to buy.")
	var m := market()
	if qty > m.available(gid):
		return _fail("%s has only %d %s for sale." % [data.town_name(current_town), m.available(gid), data.good_name(gid)])
	if qty > caravan.units_that_fit(gid):
		return _fail("Not enough room in the wagon.")
	var cost := m.quote_buy(gid, qty)
	if cost > caravan.gold:
		return _fail("You need %d gold but have %d." % [cost, caravan.gold])
	caravan.gold -= cost
	caravan.cargo[gid] += qty
	m.apply_buy(gid, qty)
	_record_prices(current_town)
	return _ok("Bought %d %s for %d gold." % [qty, data.good_name(gid), cost])


func sell(gid: String, qty: int) -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	if qty <= 0:
		return _fail("Nothing to sell.")
	if qty > caravan.cargo.get(gid, 0):
		return _fail("You only carry %d %s." % [caravan.cargo.get(gid, 0), data.good_name(gid)])
	var m := market()
	var revenue := m.quote_sell(gid, qty)
	caravan.gold += revenue
	caravan.cargo[gid] -= qty
	m.apply_sell(gid, qty)
	_record_prices(current_town)
	return _ok("Sold %d %s for %d gold." % [qty, data.good_name(gid), revenue])


# --- Crew --------------------------------------------------------------------

func hire_guard() -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	var rules: Dictionary = data.rules["caravan"]
	if caravan.guards >= int(rules["max_guards"]):
		return _fail("The wagon cannot carry more guards.")
	var cost := int(rules["guard_hire_cost"])
	if caravan.gold < cost:
		return _fail("Hiring a guard costs %d gold." % cost)
	caravan.gold -= cost
	caravan.guards += 1
	return _ok("A new guard joins for %d gold." % cost)


func dismiss_guard() -> Dictionary:
	if caravan.guards <= 0:
		return _fail("You have no guards.")
	caravan.guards -= 1
	return _ok("A guard collects their things and leaves.")


# --- Time and travel ---------------------------------------------------------

func travel_days(to_town: String) -> int:
	return int(data.neighbours(current_town).get(to_town, -1))


func can_travel(to_town: String) -> Dictionary:
	if game_over:
		return _fail("The journey is over.", false)
	if to_town == current_town:
		return _fail("You are already here.", false)
	if travel_days(to_town) < 0:
		return _fail("No road leads there from here.", false)
	return {"ok": true, "message": ""}


func travel(to_town: String) -> Dictionary:
	var check := can_travel(to_town)
	if not check["ok"]:
		_log(check["message"])
		return check
	var days := travel_days(to_town)
	_log("You set out for %s (%d days)." % [data.town_name(to_town), days])
	for i in days:
		_advance_day()
		if game_over:
			changed.emit()
			return {"ok": false, "message": "The caravan never reached %s." % data.town_name(to_town)}
	current_town = to_town
	_record_prices(current_town)
	return _ok("Day %d. You arrive at %s." % [day, data.town_name(current_town)])


## Spend a day in town (lets prices recover; still costs food and wages).
func wait_day() -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	_advance_day()
	if game_over:
		changed.emit()
		return {"ok": false, "message": "The journey is over."}
	_record_prices(current_town)
	return _ok("Day %d. You wait in %s." % [day, data.town_name(current_town)])


func _advance_day() -> void:
	day += 1
	var rules: Dictionary = data.rules["caravan"]

	# Wages: guards that cannot be paid walk away.
	var wage := int(rules["guard_daily_wage"])
	var payable := caravan.guards if wage <= 0 else mini(caravan.guards, caravan.gold / wage)
	var deserters := caravan.guards - payable
	caravan.gold -= payable * wage
	if deserters > 0:
		caravan.guards -= deserters
		_log("Day %d: %d unpaid guard(s) left the caravan." % [day, deserters])

	# Food.
	var need := caravan.daily_rations()
	var rid: String = data.rations["id"]
	if caravan.cargo[rid] >= need:
		caravan.cargo[rid] -= need
		caravan.days_without_food = 0
		caravan.leader_health = mini(100, caravan.leader_health + int(rules["fed_health_regen_per_day"]))
	else:
		caravan.cargo[rid] = 0
		caravan.days_without_food += 1
		caravan.leader_health -= int(rules["starving_health_loss_per_day"])
		_log("Day %d: there is not enough food. The crew goes hungry." % day)
		if caravan.leader_health <= 0:
			caravan.leader_health = 0
			game_over = true
			_log("Day %d: you die of hunger on the road. The caravan is lost." % day)

	for m in markets.values():
		m.tick_day()


# --- Price notebook ----------------------------------------------------------

func _record_prices(town_id: String) -> void:
	var m: Market = markets[town_id]
	var prices := {}
	for gid in data.market_good_ids():
		prices[gid] = {"buy": m.buy_price(gid), "sell": m.sell_price(gid)}
	notebook[town_id] = {"day": day, "prices": prices}


# --- Helpers -----------------------------------------------------------------

func _ok(text: String) -> Dictionary:
	_log(text)
	changed.emit()
	return {"ok": true, "message": text}


func _fail(text: String, log_it: bool = true) -> Dictionary:
	if log_it:
		_log(text)
	return {"ok": false, "message": text}


func _log(text: String) -> void:
	log_lines.append(text)
	message_logged.emit(text)
