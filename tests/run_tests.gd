extends SceneTree
## Headless test runner. Run from the project folder:
##   godot --headless -s res://tests/run_tests.gd
## Exits with code 0 when every test passes, 1 otherwise.

var _failures := 0
var _checks := 0
var _current := ""


func _init() -> void:
	var tests := [
		"test_data_is_valid",
		"test_new_game_matches_rules",
		"test_produced_goods_are_cheaper",
		"test_buying_raises_price_selling_lowers_it",
		"test_buy_and_sell_round_trip_loses_money",
		"test_buy_limits",
		"test_wagon_capacity",
		"test_travel_consumes_food_and_wages",
		"test_cannot_travel_without_road",
		"test_starvation_ends_run",
		"test_unpaid_guards_leave",
		"test_market_recovers_over_time",
		"test_notebook_records_visits",
		"test_profitable_route_exists",
	]
	for t in tests:
		_current = t
		call(t)
	print("\n%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL [%s] %s" % [_current, what])


func _new_state() -> GameState:
	return GameState.new(GameData.load_default())


# -----------------------------------------------------------------------------

func test_data_is_valid() -> void:
	var d := GameData.load_default()
	_check(d.validate().is_empty(), "validate() reports problems: %s" % [d.validate()])
	_check(d.goods.size() == 8, "expected 8 trade goods, got %d" % d.goods.size())
	_check(d.towns.size() == 5, "expected 5 towns, got %d" % d.towns.size())
	# Every town is reachable from the start.
	var seen := {d.rules["start"]["town"]: true}
	var frontier: Array = seen.keys()
	while not frontier.is_empty():
		var t: String = frontier.pop_back()
		for n in d.neighbours(t):
			if not seen.has(n):
				seen[n] = true
				frontier.append(n)
	_check(seen.size() == d.towns.size(), "not every town is connected")


func test_new_game_matches_rules() -> void:
	var s := _new_state()
	var start: Dictionary = s.data.rules["start"]
	_check(s.caravan.gold == int(start["gold"]), "start gold")
	_check(s.caravan.rations() == int(start["rations"]), "start rations")
	_check(s.caravan.guards == int(start["guards"]), "start guards")
	_check(s.current_town == start["town"], "start town")
	_check(s.day == 1, "start day")


func test_produced_goods_are_cheaper() -> void:
	var s := _new_state()
	for t in s.data.towns:
		var m: Market = s.markets[t["id"]]
		for p in t["produces"]:
			for c in t["consumes"]:
				var pp := m.mid_price(p) / float(s.data.goods_by_id[p]["base_price"])
				var cp := m.mid_price(c) / float(s.data.goods_by_id[c]["base_price"])
				_check(pp < cp, "%s: produced %s should be relatively cheaper than consumed %s" % [t["id"], p, c])


func test_buying_raises_price_selling_lowers_it() -> void:
	var s := _new_state()
	var m := s.market()
	var before := m.mid_price("grain")
	_check(s.buy("grain", 10)["ok"], "buy grain")
	_check(m.mid_price("grain") > before, "price should rise after buying")
	var sell_before := m.mid_price("grain")
	_check(s.sell("grain", 10)["ok"], "sell grain")
	_check(m.mid_price("grain") < sell_before, "price should fall after selling")


func test_buy_and_sell_round_trip_loses_money() -> void:
	var s := _new_state()
	var gold := s.caravan.gold
	s.buy("wool", 5)
	s.sell("wool", 5)
	_check(s.caravan.gold < gold, "buying and reselling in the same town must not be profitable")


func test_buy_limits() -> void:
	var s := _new_state()
	s.caravan.gold = 5
	_check(not s.buy("iron", 1)["ok"], "should not afford iron with 5 gold")
	_check(s.caravan.gold == 5, "failed buy must not change gold")
	_check(not s.sell("iron", 1)["ok"], "cannot sell what you don't carry")
	s.caravan.gold = 100000
	var avail := s.market().available("medicine")
	_check(not s.buy("medicine", avail + 1)["ok"], "cannot buy more than the market stock")
	var max_q := s.max_buyable("grain")
	_check(max_q > 0 and s.buy("grain", max_q)["ok"], "max_buyable quantity can be bought")


func test_wagon_capacity() -> void:
	var s := _new_state()
	s.caravan.gold = 100000
	var fit := s.caravan.units_that_fit("timber")
	_check(not s.buy("timber", fit + 1)["ok"], "cannot overload the wagon")
	s.buy("timber", mini(fit, s.market().available("timber")))
	_check(s.caravan.load_weight() <= s.caravan.capacity(), "load stays within capacity")


func test_travel_consumes_food_and_wages() -> void:
	var s := _new_state()
	var dest: String = s.data.neighbours(s.current_town).keys()[0]
	var days := s.travel_days(dest)
	var gold := s.caravan.gold
	var food := s.caravan.rations()
	var r := s.travel(dest)
	_check(r["ok"], "travel should succeed: %s" % r["message"])
	_check(s.current_town == dest, "arrived")
	_check(s.day == 1 + days, "days advanced")
	_check(s.caravan.rations() == food - days * s.caravan.crew_size(), "rations consumed")
	_check(s.caravan.gold == gold - days * s.caravan.daily_wages(), "wages paid")


func test_cannot_travel_without_road() -> void:
	var s := _new_state()
	for t in s.data.towns:
		var id: String = t["id"]
		if id != s.current_town and not s.data.neighbours(s.current_town).has(id):
			_check(not s.travel(id)["ok"], "travel without road should fail")
			_check(s.day == 1, "failed travel must not pass time")
			return


func test_starvation_ends_run() -> void:
	var s := _new_state()
	s.caravan.cargo["rations"] = 0
	var guard := 0
	while not s.game_over and guard < 100:
		s.wait_day()
		guard += 1
	_check(s.game_over, "starving leader eventually dies")
	_check(not s.buy("grain", 1)["ok"], "no trading after game over")


func test_unpaid_guards_leave() -> void:
	var s := _new_state()
	s.caravan.gold = 0
	s.caravan.guards = 2
	s.wait_day()
	_check(s.caravan.guards == 0, "unpaid guards should leave")


func test_market_recovers_over_time() -> void:
	var s := _new_state()
	s.caravan.gold = 100000
	var m := s.market()
	var base := m.buy_price("grain")
	s.buy("grain", 60)
	var high := m.buy_price("grain")
	for i in 30:
		m.tick_day()
	var later := m.buy_price("grain")
	_check(later < high and absi(later - base) <= 1, "price returns toward normal (base %d, high %d, later %d)" % [base, high, later])


func test_notebook_records_visits() -> void:
	var s := _new_state()
	_check(s.notebook.has(s.current_town), "start town is in the notebook")
	_check(s.notebook.size() == 1, "only the start town is known")
	var dest: String = s.data.neighbours(s.current_town).keys()[0]
	s.travel(dest)
	_check(s.notebook.has(dest) and s.notebook[dest]["day"] == s.day, "destination recorded on arrival")


## The economy only works if some trade between neighbours makes money.
func test_profitable_route_exists() -> void:
	var s := _new_state()
	var found := false
	for a in s.data.towns:
		for b in s.data.neighbours(a["id"]):
			for gid in s.data.market_good_ids():
				var buy: int = s.markets[a["id"]].quote_buy(gid, 10)
				var sell: int = s.markets[b].quote_sell(gid, 10)
				if sell > buy * 1.3:
					found = true
	_check(found, "at least one neighbour trade should earn 30%+")
