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
var rng := RandomNumberGenerator.new()
var ambushes_enabled: bool = true
## Trip in progress: {"from", "to", "days_left"}; empty when in a town.
var journey: Dictionary = {}
## Battle in progress, or null.
var combat: CombatState = null
## Control mode the next battle starts in ("commander" or "leader").
var control_mode: String = "commander"
## Guards for hire: town id -> {"day": int, "list": [guard records with "cost"]}.
var recruits: Dictionary = {}
var last_ale_day: int = -1
var reputation: Dictionary = {}       ## town id -> int
var _demand_sales: Dictionary = {}    ## town id -> units of wanted goods sold (toward reputation)
var contract_offers: Dictionary = {}  ## town id -> {"day": int, "list": [contract]}
var contracts: Array = []             ## accepted contracts
var _next_contract_id: int = 1
## Road event waiting for the player's choice, or empty.
var pending_event: Dictionary = {}
var events_enabled: bool = true


func _init(p_data: GameData, seed_value: int = -1) -> void:
	data = p_data
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	var start: Dictionary = data.rules["start"]
	current_town = start["town"]
	caravan = Caravan.new(data)
	caravan.gold = int(start["gold"])
	for w in start.get("guard_weapons", []):
		caravan.add_guard(w, "steady")
	caravan.oxen = int(start.get("oxen", 2))
	caravan.cargo[data.rations["id"]] = int(start["rations"])
	if not data.water.is_empty():
		caravan.cargo[data.water["id"]] = int(start.get("water", 0))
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
	if not journey.is_empty():
		return _fail("There is no market on the road.")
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
	if not journey.is_empty():
		return _fail("There is no market on the road.")
	if qty <= 0:
		return _fail("Nothing to sell.")
	if qty > caravan.cargo.get(gid, 0):
		return _fail("You only carry %d %s." % [caravan.cargo.get(gid, 0), data.good_name(gid)])
	var m := market()
	var revenue := m.quote_sell(gid, qty)
	caravan.gold += revenue
	caravan.cargo[gid] -= qty
	m.apply_sell(gid, qty)
	if gid in data.towns_by_id[current_town].get("consumes", []):
		var per := int(data.rules["reputation"]["sell_in_demand_units_per_point"])
		var before: int = _demand_sales.get(current_town, 0) / per
		_demand_sales[current_town] = _demand_sales.get(current_town, 0) + qty
		var gained: int = _demand_sales[current_town] / per - before
		if gained > 0:
			change_reputation(current_town, gained)
	_record_prices(current_town)
	return _ok("Sold %d %s for %d gold." % [qty, data.good_name(gid), revenue])


# --- Crew --------------------------------------------------------------------

func hire_guard(weapon: String = "sword") -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	var rules: Dictionary = data.rules["caravan"]
	if not journey.is_empty():
		return _fail("There is no one to hire on the road.")
	if caravan.guards >= int(rules["max_guards"]):
		return _fail("The wagon cannot carry more guards.")
	var cost := int(rules["guard_hire_cost"])
	if caravan.gold < cost:
		return _fail("Hiring a guard costs %d gold." % cost)
	if not data.combat["weapons"].has(weapon):
		return _fail("Unknown weapon.")
	caravan.gold -= cost
	var g := caravan.add_guard(weapon, roll_trait())
	return _ok("%s joins as a %s guard for %d gold." % [g["name"], data.combat["weapons"][weapon]["name"].to_lower(), cost])


func roll_trait() -> String:
	var weights := {}
	for tid in data.combat["traits"]:
		weights[tid] = int(data.combat["traits"][tid]["weight"])
	return CombatState._weighted_pick(weights, rng)


## The guards looking for work in the current town (refreshed every few days).
func town_recruits() -> Array:
	var r: Dictionary = data.rules["caravan"]
	var entry: Dictionary = recruits.get(current_town, {})
	if entry.is_empty() or day - int(entry["day"]) >= int(r["recruit_refresh_days"]):
		var list := []
		var taken := []
		for town_id in recruits:
			for g in recruits[town_id]["list"]:
				taken.append(g["name"])
		var weapons: Array = data.combat["weapons"].keys()
		for i in int(r["recruits_per_town"]):
			var trait_id := roll_trait()
			var g := caravan.make_guard(weapons[rng.randi_range(0, weapons.size() - 1)], trait_id, "", taken)
			taken.append(g["name"])
			g["cost"] = roundi(int(r["guard_hire_cost"]) * float(data.combat["traits"][trait_id].get("hire_cost_mult", 1.0)))
			list.append(g)
		entry = {"day": day, "list": list}
		recruits[current_town] = entry
	return entry["list"]


func hire_recruit(index: int) -> Dictionary:
	if game_over or not journey.is_empty():
		return _fail("You can only hire in town.")
	var list := town_recruits()
	if index < 0 or index >= list.size():
		return _fail("No such recruit.")
	if caravan.guards >= int(data.rules["caravan"]["max_guards"]):
		return _fail("The wagon cannot carry more guards.")
	var g: Dictionary = list[index]
	if caravan.gold < int(g["cost"]):
		return _fail("%s asks %d gold to join." % [g["name"], g["cost"]])
	caravan.gold -= int(g["cost"])
	list.remove_at(index)
	var member := g.duplicate(true)
	member.erase("cost")
	caravan.members.append(member)
	return _ok("%s (%s) joins the caravan for %d gold." % [member["name"], data.combat["traits"][member["trait"]]["name"].to_lower(), g["cost"]])


## Open a cask of ale for the crew: one ale, once a day, lifts every guard's morale.
func share_ale() -> Dictionary:
	if game_over or combat != null:
		return _fail("Not now.")
	if caravan.cargo.get("ale", 0) <= 0:
		return _fail("You have no ale.")
	if last_ale_day == day:
		return _fail("The crew already drank today.")
	if caravan.guards == 0:
		return _fail("There is no one to drink with.")
	caravan.cargo["ale"] -= 1
	last_ale_day = day
	for m in caravan.members:
		caravan.change_morale(m, int(data.combat["morale"]["ale_boost"]))
	return _ok("You open a cask of ale. Spirits rise.")


## Dismiss the guard at [param index] in caravan.members (default: the last one).
func dismiss_guard(index: int = -1) -> Dictionary:
	if caravan.guards <= 0:
		return _fail("You have no guards.")
	if index < 0:
		index = caravan.members.size() - 1
	if index == 0 or index >= caravan.members.size():
		return _fail("No such guard.")
	var guard_name: String = caravan.members[index]["name"]
	caravan.remove_guard(index)
	return _ok("%s collects their things and leaves." % guard_name)


## Standing order for a guard in Leader mode (free outside battle).
func set_order(index: int, order_id: String) -> Dictionary:
	if index <= 0 or index >= caravan.members.size() or not CombatState.ORDERS.has(order_id):
		return _fail("Cannot give that order.")
	caravan.members[index]["order"] = order_id
	return _ok("%s will %s." % [caravan.members[index]["name"], CombatState.ORDERS[order_id].to_lower()])


## Give a crew member another weapon (free while in town).
func set_weapon(index: int, weapon: String) -> Dictionary:
	if index < 0 or index >= caravan.members.size() or not data.combat["weapons"].has(weapon):
		return _fail("Cannot change that weapon.")
	if not journey.is_empty():
		return _fail("You can only rearm in town.")
	caravan.members[index]["weapon"] = weapon
	return _ok("%s now fights with a %s." % [caravan.members[index]["name"], data.combat["weapons"][weapon]["name"].to_lower()])


# --- Time and travel ---------------------------------------------------------

func travel_days(to_town: String) -> int:
	return int(data.neighbours(current_town).get(to_town, -1))


func can_travel(to_town: String) -> Dictionary:
	if game_over:
		return _fail("The journey is over.", false)
	if not journey.is_empty():
		return _fail("You are already on the road.", false)
	if to_town == current_town:
		return _fail("You are already here.", false)
	if travel_days(to_town) < 0:
		return _fail("No road leads there from here.", false)
	if caravan.load_weight() > caravan.capacity() + 0.001:
		return _fail("The wagon is too heavy for your oxen (%d / %d kg). Sell goods or buy an ox." % [roundi(caravan.load_weight()), roundi(caravan.capacity())], false)
	return {"ok": true, "message": ""}


## Start a journey. Returns {"ok", "message", "ambush"}; when "ambush" is true
## a battle is waiting in [member combat] and the trip resumes with
## [method finish_combat].
func travel(to_town: String) -> Dictionary:
	var check := can_travel(to_town)
	if not check["ok"]:
		_log(check["message"])
		return check
	var days := travel_days(to_town)
	journey = {"from": current_town, "to": to_town, "days_left": days}
	_log("You set out for %s (%d days)." % [data.town_name(to_town), days])
	return _continue_journey()


func _continue_journey() -> Dictionary:
	var to_town: String = journey["to"]
	while journey["days_left"] > 0:
		_advance_day()
		journey["days_left"] -= 1
		if game_over:
			journey = {}
			changed.emit()
			return {"ok": false, "ambush": false, "message": "The caravan never reached %s." % data.town_name(to_town)}
		if _roll_ambush():
			var terrain := data.route_terrain(journey["from"], to_town)
			combat = CombatState.create_ambush(data, caravan, terrain, data.route_danger(journey["from"], to_town), rng)
			combat.control_mode = control_mode
			_log("Day %d: ambushed on the road to %s!" % [day, data.town_name(to_town)])
			changed.emit()
			return {"ok": true, "ambush": true, "message": "Ambush!"}
		if journey["days_left"] > 0 and _roll_event():
			changed.emit()
			return {"ok": true, "ambush": false, "event": true, "message": pending_event["title"]}
	journey = {}
	current_town = to_town
	_record_prices(current_town)
	var r := _ok("Day %d. You arrive at %s." % [day, data.town_name(current_town)])
	r["ambush"] = false
	return r


func _roll_event() -> bool:
	if not events_enabled or data.events.is_empty():
		return false
	if rng.randf() >= float(data.events["rules"]["chance_per_day"]):
		return false
	var terrain := data.route_terrain(journey["from"], journey["to"])
	var weights := {}
	for e in data.events["events"]:
		if e.has("terrain") and not (terrain in e["terrain"]):
			continue
		weights[e["id"]] = int(e.get("weight", 1))
	if weights.is_empty():
		return false
	var id := CombatState._weighted_pick(weights, rng)
	for e in data.events["events"]:
		if e["id"] == id:
			pending_event = e
	_log("Day %d: %s." % [day, pending_event["title"]])
	return true


## Why the event choice can't be taken, or "" if it can.
func choice_block_reason(index: int) -> String:
	var choice: Dictionary = pending_event["choices"][index]
	var req: Dictionary = choice.get("requires", {})
	if caravan.gold < int(req.get("gold", 0)):
		return "Needs %d gold" % int(req["gold"])
	if caravan.rations() < int(req.get("rations", 0)):
		return "Needs %d rations" % int(req["rations"])
	for gid in req.get("good", {}):
		if caravan.cargo.get(gid, 0) < int(req["good"][gid]):
			return "Needs %d %s" % [int(req["good"][gid]), data.good_name(gid)]
	return ""


## Apply the player's choice for the pending event, then continue the trip.
## The result also carries "event_text" describing what happened.
func resolve_event(index: int) -> Dictionary:
	if pending_event.is_empty() or index < 0 or index >= pending_event["choices"].size():
		return _fail("No such choice.", false)
	if choice_block_reason(index) != "":
		return _fail(choice_block_reason(index), false)
	var choice: Dictionary = pending_event["choices"][index]
	pending_event = {}
	var effects: Dictionary = choice.get("effects", {})
	var text: String = choice.get("result", "")
	if choice.has("chance") and rng.randf() >= float(choice["chance"]):
		effects = choice.get("fail", {})
		text = choice.get("fail_text", text)
	_log(text)
	var start_ambush := _apply_effects(effects)
	var r: Dictionary
	if start_ambush != "":
		var terrain := data.route_terrain(journey["from"], journey["to"])
		var danger := data.route_danger(journey["from"], journey["to"])
		var enemies := CombatState.roll_enemies(data, danger, rng, start_ambush)
		combat = CombatState.new(data, caravan, enemies, rng, terrain, data.combat["ambushes"][start_ambush]["intro"], rng.randf() < 0.5)
		combat.control_mode = control_mode
		changed.emit()
		r = {"ok": true, "ambush": true, "message": "Ambush!"}
	elif game_over:
		r = {"ok": false, "ambush": false, "message": "The journey is over."}
	else:
		r = _continue_journey()
	r["event_text"] = text
	return r


## Applies event effects. Returns an ambush id to start, or "".
func _apply_effects(fx: Dictionary) -> String:
	if fx.has("gold"):
		caravan.gold = maxi(0, caravan.gold + int(fx["gold"]))
	if fx.has("water") and not data.water.is_empty():
		var wid: String = data.water["id"]
		caravan.cargo[wid] = maxi(0, caravan.cargo[wid] + int(fx["water"]))
	for i in int(fx.get("sicken", 0)):
		var healthy := caravan.members.filter(func(m): return int(m.get("sick", 0)) == 0)
		if not healthy.is_empty():
			make_sick(healthy[rng.randi_range(0, healthy.size() - 1)])
	if fx.has("rations"):
		var rid: String = data.rations["id"]
		caravan.cargo[rid] = maxi(0, caravan.cargo[rid] + int(fx["rations"]))
	for gid in fx.get("good", {}):
		caravan.cargo[gid] = maxi(0, caravan.cargo.get(gid, 0) + int(fx["good"][gid]))
	if fx.has("morale"):
		for m in caravan.members:
			caravan.change_morale(m, int(fx["morale"]))
	if fx.has("reputation_dest"):
		change_reputation(journey["to"], int(fx["reputation_dest"]))
	if fx.has("reputation_origin"):
		change_reputation(journey["from"], int(fx["reputation_origin"]))
	if fx.has("heal"):
		for m in caravan.members:
			m["hp"] = mini(m["max_hp"], m["hp"] + int(fx["heal"]))
	for i in int(fx.get("wound", 0)):
		var m: Dictionary = caravan.members[rng.randi_range(0, caravan.members.size() - 1)]
		var part: String = CombatState.WOUND_PARTS[rng.randi_range(0, 3)]
		m["wounds"][part] = mini(int(data.combat["wounds"]["max_level"]), m["wounds"][part] + 1)
		m["hp"] = maxi(1, m["hp"] - 10)
		_log("%s is hurt (%s)." % [m["name"], part])
	if fx.has("oxen"):
		caravan.oxen = clampi(caravan.oxen + int(fx["oxen"]), 0, int(data.rules["caravan"]["max_oxen"]))
	if fx.has("delay_days"):
		journey["days_left"] += int(fx["delay_days"])
	if fx.get("recruit", false) and caravan.guards < int(data.rules["caravan"]["max_guards"]):
		var g := caravan.add_guard("sword", "veteran")
		g["hp"] = g["max_hp"] / 2
		_log("%s joins the caravan." % g["name"])
	if fx.has("price_shock"):
		var ps: Dictionary = fx["price_shock"]
		var town: String = journey["to"] if ps.get("town", "dest") == "dest" else journey["from"]
		var m: Market = markets[town]
		m.stock[ps["good"]] = m.stock[ps["good"]] * float(ps["stock_mult"])
	if fx.has("good_random_loss"):
		var lost := []
		for g in data.goods:
			var n: int = floori(caravan.cargo[g["id"]] * float(fx["good_random_loss"]))
			if n > 0:
				caravan.cargo[g["id"]] -= n
				lost.append("%d %s" % [n, g["name"]])
		if not lost.is_empty():
			_log("Lost: " + ", ".join(lost) + ".")
	if fx.has("good_random_gain"):
		var g: Dictionary = data.goods[rng.randi_range(0, data.goods.size() - 1)]
		var n := mini(int(fx["good_random_gain"]), caravan.units_that_fit(g["id"]))
		if n > 0:
			caravan.cargo[g["id"]] += n
			_log("Found: %d %s." % [n, g["name"]])
	changed.emit()
	return fx.get("ambush", "")


func _roll_ambush() -> bool:
	if not ambushes_enabled:
		return false
	var danger := data.route_danger(journey["from"], journey["to"])
	var chance := danger * float(data.combat["rules"]["base_ambush_chance_per_day"])
	return rng.randf() < chance


## Apply a finished battle to the caravan and continue the journey.
func finish_combat() -> Dictionary:
	if combat == null or not combat.finished:
		return _fail("No finished battle.", false)
	var c := combat
	combat = null
	control_mode = c.control_mode
	# Write crew health back; remove fallen guards (highest index first).
	var fallen: Array[int] = []
	for u in c.units:
		if u.team != "player":
			continue
		caravan.members[u.member_index]["hp"] = u.hp
		caravan.members[u.member_index]["wounds"] = u.wounds.duplicate()
		if u.hp <= 0 and u.kind == "guard":
			fallen.append(u.member_index)
	fallen.sort()
	fallen.reverse()
	for i in fallen:
		_log("%s died defending the caravan." % caravan.members[i]["name"])
		caravan.remove_guard(i)
	var mo: Dictionary = data.combat["morale"]
	for u in c.units:
		if u.team == "player" and u.kind == "guard" and u.escaped:
			for m in caravan.members:
				if m["name"] == u.name:
					caravan.change_morale(m, int(mo["fled_battle"]))
					_log("%s slinks back after fleeing the fight." % u.name)
	for m in caravan.members:
		caravan.change_morale(m, int(mo["battle_fought"]) + fallen.size() * int(mo["ally_died"]))
		if c.victory:
			caravan.change_morale(m, int(mo["battle_won"]))
	if c.oxen_lost > 0:
		caravan.oxen = maxi(0, caravan.oxen - c.oxen_lost)
		_log("%d ox(en) died in the fight. The wagon can now carry %d kg." % [c.oxen_lost, roundi(caravan.capacity())])
	if c.fled:
		var lost := []
		for g in data.goods:
			if caravan.cargo[g["id"]] > 0:
				lost.append("%d %s" % [caravan.cargo[g["id"]], g["name"]])
				caravan.cargo[g["id"]] = 0
		for i in range(contracts.size() - 1, -1, -1):
			if contracts[i]["kind"] == "haul":
				_log("The sealed crates for %s are lost. The contract is void." % data.town_name(contracts[i]["dest"]))
				change_reputation(contracts[i]["origin"], int(data.rules["reputation"]["contract_failed"]))
				contracts.remove_at(i)
		caravan.sealed_cargo_kg = 0.0
		if not lost.is_empty():
			_log("You fled, leaving behind " + ", ".join(lost) + ".")
		return _continue_journey()
	if not c.victory:
		game_over = true
		journey = {}
		_log("Your journey ends on the road.")
		changed.emit()
		return {"ok": false, "ambush": false, "message": "The journey is over."}
	caravan.gold += c.gold_reward
	if c.gold_reward > 0:
		_log("The attackers are beaten. You find %d gold on them." % c.gold_reward)
	if caravan.oxen <= 0:
		_log("With no oxen left, you drag the wagon on by hand.")
	return _continue_journey()


# --- Reputation ----------------------------------------------------------------

func get_reputation(town_id: String) -> int:
	return int(reputation.get(town_id, 0))


## Changes standing in a town; other towns of the same faction hear of it too.
func change_reputation(town_id: String, delta: int, spread: bool = true) -> void:
	var r: Dictionary = data.rules["reputation"]
	var value := clampi(get_reputation(town_id) + delta, int(r["min"]), int(r["max"]))
	reputation[town_id] = value
	markets[town_id].reputation_bonus = value * float(r["price_bonus_per_point"])
	if delta != 0:
		_log("Reputation in %s: %+d (now %s)." % [data.town_name(town_id), delta, reputation_name(town_id)])
	var faction := data.town_faction(town_id)
	if spread and delta != 0 and faction != "":
		var share := roundi(delta * float(r.get("faction_share", 0.0)))
		if share != 0:
			for t in data.towns:
				if t["id"] != town_id and t.get("faction", "") == faction:
					change_reputation(t["id"], share, false)


func reputation_name(town_id: String) -> String:
	var v := get_reputation(town_id)
	var name := ""
	for level in data.rules["reputation"]["levels"]:
		if v >= int(level[0]):
			name = level[1]
	return "%s (%+d)" % [name, v]


# --- Contracts -------------------------------------------------------------------

## Contracts on offer in the current town (refreshed every few days).
func town_contracts() -> Array:
	var cr: Dictionary = data.rules["contracts"]
	var entry: Dictionary = contract_offers.get(current_town, {})
	if entry.is_empty() or day - int(entry["day"]) >= int(cr["refresh_days"]):
		var list := []
		for i in int(cr["per_town"]):
			list.append(_make_contract(current_town))
		entry = {"day": day, "list": list}
		contract_offers[current_town] = entry
	return entry["list"]


func _make_contract(origin: String) -> Dictionary:
	var cr: Dictionary = data.rules["contracts"]
	var others: Array = data.towns.map(func(t): return t["id"]).filter(func(id): return id != origin)
	var dest: String = others[rng.randi_range(0, others.size() - 1)]
	var days := data.shortest_days(origin, dest)
	var trusted := rng.randf() < 0.35
	var c := {"id": _next_contract_id, "origin": origin, "dest": dest, "min_rep": 0}
	_next_contract_id += 1
	if rng.randf() < 0.5:
		var h: Dictionary = cr["haul"]
		var kg := rng.randi_range(int(h["weight"][0]), int(h["weight"][1]))
		c["kind"] = "haul"
		c["weight"] = kg
		c["deadline_days"] = days + int(h["slack_days"])
		c["reward"] = int(h["base_reward"]) + roundi(kg * float(h["reward_per_kg_per_day"]) * days)
	else:
		var sp: Dictionary = cr["supply"]
		var wanted: Array = data.towns_by_id[dest].get("consumes", [])
		var gid: String = wanted[rng.randi_range(0, wanted.size() - 1)]
		var qty := rng.randi_range(int(sp["quantity"][0]), int(sp["quantity"][1]))
		c["kind"] = "supply"
		c["good"] = gid
		c["qty"] = qty
		c["deadline_days"] = days + int(sp["slack_days"])
		c["reward"] = roundi(qty * float(data.goods_by_id[gid]["base_price"]) * float(sp["price_mult"]))
	if trusted:
		c["min_rep"] = int(cr["trusted_rep"])
		c["reward"] = roundi(c["reward"] * float(cr["trusted_reward_mult"]))
	return c


func describe_contract(c: Dictionary) -> String:
	var dest := data.town_name(c["dest"])
	var due := ("by day %d" % c["deadline"]) if c.has("deadline") else ("within %d days" % c["deadline_days"])
	if c["kind"] == "haul":
		return "Haul %d kg of sealed crates to %s %s. Pays %d gold." % [c["weight"], dest, due, c["reward"]]
	return "Bring %d %s to %s %s. Pays %d gold." % [c["qty"], data.good_name(c["good"]), dest, due, c["reward"]]


func accept_contract(index: int) -> Dictionary:
	if game_over or not journey.is_empty():
		return _fail("Contracts are signed in town.")
	var list := town_contracts()
	if index < 0 or index >= list.size():
		return _fail("No such contract.")
	var c: Dictionary = list[index]
	if contracts.size() >= int(data.rules["contracts"]["max_active"]):
		return _fail("You already have as many contracts as you can handle.")
	if get_reputation(current_town) < int(c["min_rep"]):
		return _fail("%s only deals with merchants it trusts." % data.town_name(current_town))
	if c["kind"] == "haul" and caravan.free_weight() < c["weight"]:
		return _fail("Not enough room in the wagon for %d kg of crates." % c["weight"])
	list.remove_at(index)
	c["deadline"] = day + int(c["deadline_days"])
	if c["kind"] == "haul":
		caravan.sealed_cargo_kg += c["weight"]
	contracts.append(c)
	return _ok("Contract signed: " + describe_contract(c))


func can_deliver(c: Dictionary) -> bool:
	if current_town != c["dest"] or not journey.is_empty():
		return false
	return c["kind"] == "haul" or caravan.cargo.get(c["good"], 0) >= c["qty"]


func deliver_contract(index: int) -> Dictionary:
	if index < 0 or index >= contracts.size():
		return _fail("No such contract.")
	var c: Dictionary = contracts[index]
	if not can_deliver(c):
		return _fail("You cannot deliver that here yet.")
	if c["kind"] == "haul":
		caravan.sealed_cargo_kg = maxf(0.0, caravan.sealed_cargo_kg - c["weight"])
	else:
		caravan.cargo[c["good"]] -= c["qty"]
	contracts.remove_at(index)
	caravan.gold += c["reward"]
	var r: Dictionary = data.rules["reputation"]
	change_reputation(c["dest"], int(r["contract_done"]))
	if c["origin"] != c["dest"]:
		change_reputation(c["origin"], int(r["contract_done_origin"]))
	return _ok("Contract fulfilled in %s: %d gold." % [data.town_name(c["dest"]), c["reward"]])


func _check_contract_deadlines() -> void:
	for i in range(contracts.size() - 1, -1, -1):
		var c: Dictionary = contracts[i]
		if day > int(c["deadline"]):
			contracts.remove_at(i)
			if c["kind"] == "haul":
				caravan.sealed_cargo_kg = maxf(0.0, caravan.sealed_cargo_kg - c["weight"])
			_log("Day %d: you missed a deadline. The contract with %s is void." % [day, data.town_name(c["origin"])])
			change_reputation(c["origin"], int(data.rules["reputation"]["contract_failed"]))


# --- Oxen and wounds -----------------------------------------------------------

func buy_ox() -> Dictionary:
	var r: Dictionary = data.rules["caravan"]
	if game_over or not journey.is_empty():
		return _fail("You can only buy oxen in town.")
	if caravan.oxen >= int(r["max_oxen"]):
		return _fail("The wagon has no harness for more oxen.")
	if caravan.gold < int(r["ox_price"]):
		return _fail("An ox costs %d gold." % int(r["ox_price"]))
	caravan.gold -= int(r["ox_price"])
	caravan.oxen += 1
	return _ok("You buy an ox for %d gold." % int(r["ox_price"]))


func sell_ox() -> Dictionary:
	var r: Dictionary = data.rules["caravan"]
	if game_over or not journey.is_empty():
		return _fail("You can only sell oxen in town.")
	if caravan.oxen <= 0:
		return _fail("You have no oxen.")
	var price := int(r["ox_price"]) / 2
	caravan.gold += price
	caravan.oxen -= 1
	return _ok("You sell an ox for %d gold." % price)


## Use one unit of medicine on a crew member: heals their worst wound by one level.
func treat(member_index: int) -> Dictionary:
	if game_over or combat != null:
		return _fail("Not now.")
	if member_index < 0 or member_index >= caravan.members.size():
		return _fail("No such crew member.")
	var med: String = data.combat["wounds"]["medicine_good"]
	if caravan.cargo.get(med, 0) <= 0:
		return _fail("You have no %s." % data.good_name(med).to_lower())
	var m: Dictionary = caravan.members[member_index]
	if int(m.get("sick", 0)) > 0:
		caravan.cargo[med] -= 1
		m["sick"] = 0
		return _ok("You dose %s with medicine. The fever breaks." % m["name"])
	var worst := ""
	for part in m["wounds"]:
		if m["wounds"][part] > 0 and (worst == "" or m["wounds"][part] > m["wounds"][worst]):
			worst = part
	if worst == "":
		return _fail("%s has nothing to treat." % m["name"])
	caravan.cargo[med] -= 1
	m["wounds"][worst] -= 1
	return _ok("You treat %s's %s." % [m["name"], worst])


## Spend a day hauling sacks at the docks or the market for a few coins.
func work_day() -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	if not journey.is_empty():
		return _fail("You are on the road.")
	var pay := int(data.rules["caravan"]["work_pay_per_day"])
	_advance_day()
	if game_over:
		changed.emit()
		return {"ok": false, "message": "The journey is over."}
	caravan.gold += pay
	_record_prices(current_town)
	return _ok("Day %d. You spend the day hauling sacks in %s and earn %d gold." % [day, data.town_name(current_town), pay])


## Spend a day in town (lets prices recover; still costs food and wages).
func wait_day() -> Dictionary:
	if game_over:
		return _fail("The journey is over.")
	if not journey.is_empty():
		return _fail("You are on the road.")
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

	_check_contract_deadlines()
	var mo: Dictionary = data.combat["morale"]
	if journey.is_empty():
		for m in caravan.members:
			caravan.change_morale(m, int(mo["daily_in_town"]))
	# Low morale: guards may slip away at night.
	for i in range(caravan.members.size() - 1, 0, -1):
		var m: Dictionary = caravan.members[i]
		if int(m.get("morale", 100)) < int(mo["low"]) and rng.randf() < float(mo["low_morale_desert_chance"]):
			_log("Day %d: %s has had enough and deserts in the night." % [day, m["name"]])
			caravan.remove_guard(i)

	# Food.
	var need := caravan.daily_rations()
	var rid: String = data.rations["id"]
	var fed: bool = caravan.cargo[rid] >= need
	if fed:
		caravan.cargo[rid] -= need
		caravan.days_without_food = 0
	else:
		caravan.cargo[rid] = 0
		caravan.days_without_food += 1
		_log("Day %d: there is not enough food. The crew goes hungry." % day)
		for m in caravan.members:
			caravan.change_morale(m, int(mo["hungry_per_day"]))
		_harm_crew(int(rules["starving_health_loss_per_day"]), "starves to death", "you die of hunger")
		if game_over:
			return

	# Water: towns have wells; on the road the crew drinks from the barrels.
	var watered := true
	if not journey.is_empty() and not data.water.is_empty():
		var wid: String = data.water["id"]
		var thirst := caravan.daily_water(data.route_terrain(journey["from"], journey["to"]))
		if caravan.cargo[wid] >= thirst:
			caravan.cargo[wid] -= thirst
		else:
			watered = false
			caravan.cargo[wid] = 0
			_log("Day %d: the water barrels are empty. The crew suffers from thirst." % day)
			for m in caravan.members:
				caravan.change_morale(m, int(mo["thirsty_per_day"]))
			_harm_crew(int(rules["thirst_health_loss_per_day"]), "dies of thirst", "you die of thirst")
			if game_over:
				return

	# Rest and healing when fed and watered.
	if fed and watered:
		var heal_chance := float(data.combat["wounds"]["daily_heal_chance"])
		for m in caravan.members:
			if int(m.get("sick", 0)) > 0:
				continue
			m["hp"] = mini(m["max_hp"], m["hp"] + int(rules["fed_health_regen_per_day"]))
			for part in m["wounds"]:
				if m["wounds"][part] > 0 and rng.randf() < heal_chance:
					m["wounds"][part] -= 1
					_log("Day %d: %s's %s wound is healing." % [day, m["name"], part])

	_disease_day(fed)
	if game_over:
		return

	for m in markets.values():
		m.tick_day()


# --- Saving --------------------------------------------------------------------

## Saving is only allowed in town, so no battle, event or trip is in progress.
func can_save() -> bool:
	return journey.is_empty() and combat == null and pending_event.is_empty()


func to_dict() -> Dictionary:
	var stocks := {}
	for t in markets:
		stocks[t] = markets[t].stock.duplicate()
	return {
		"version": 1,
		"day": day, "current_town": current_town, "game_over": game_over,
		"rng_seed": rng.seed, "rng_state": rng.state,
		"control_mode": control_mode, "last_ale_day": last_ale_day,
		"caravan": {
			"gold": caravan.gold, "oxen": caravan.oxen, "sealed_cargo_kg": caravan.sealed_cargo_kg,
			"cargo": caravan.cargo.duplicate(), "members": caravan.members.duplicate(true),
			"days_without_food": caravan.days_without_food,
		},
		"stocks": stocks, "notebook": notebook.duplicate(true),
		"reputation": reputation.duplicate(), "demand_sales": _demand_sales.duplicate(),
		"recruits": recruits.duplicate(true), "contract_offers": contract_offers.duplicate(true),
		"contracts": contracts.duplicate(true), "next_contract_id": _next_contract_id,
		"log": log_lines.slice(maxi(0, log_lines.size() - 50)),
	}


static func from_dict(p_data: GameData, d: Dictionary) -> GameState:
	d = _fix_numbers(d)
	var s := GameState.new(p_data, 0)
	s.log_lines.clear()
	s.day = d["day"]
	s.current_town = d["current_town"]
	s.game_over = d["game_over"]
	s.rng.seed = d["rng_seed"]
	s.rng.state = d["rng_state"]
	s.control_mode = d["control_mode"]
	s.last_ale_day = d["last_ale_day"]
	var c: Dictionary = d["caravan"]
	s.caravan.gold = c["gold"]
	s.caravan.oxen = c["oxen"]
	s.caravan.sealed_cargo_kg = float(c["sealed_cargo_kg"])
	for gid in c["cargo"]:
		s.caravan.cargo[gid] = c["cargo"][gid]
	s.caravan.members.clear()
	for m in c["members"]:
		s.caravan.members.append(m)
	s.caravan.days_without_food = c["days_without_food"]
	for t in d["stocks"]:
		for gid in d["stocks"][t]:
			s.markets[t].stock[gid] = float(d["stocks"][t][gid])
	s.notebook = d["notebook"]
	s.reputation = {}
	for t in d["reputation"]:
		s.reputation[t] = d["reputation"][t]
		s.markets[t].reputation_bonus = d["reputation"][t] * float(p_data.rules["reputation"]["price_bonus_per_point"])
	s._demand_sales = d["demand_sales"]
	s.recruits = d["recruits"]
	s.contract_offers = d["contract_offers"]
	s.contracts = d["contracts"]
	s._next_contract_id = d["next_contract_id"]
	for line in d["log"]:
		s.log_lines.append(line)
	return s


func to_json() -> String:
	var d := to_dict()
	# 64-bit RNG values do not survive JSON numbers; keep them as text.
	d["rng_state"] = str(d["rng_state"])
	d["rng_seed"] = str(d["rng_seed"])
	return JSON.stringify(d, "  ")


## Returns null when the text is not a readable save.
static func from_json(p_data: GameData, text: String) -> GameState:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("version", 0)) != 1:
		return null
	parsed["rng_state"] = String(parsed["rng_state"]).to_int()
	parsed["rng_seed"] = String(parsed["rng_seed"]).to_int()
	return from_dict(p_data, parsed)


## JSON turns every number into a float; turn whole numbers back into ints.
static func _fix_numbers(v):
	match typeof(v):
		TYPE_FLOAT:
			return int(v) if v == floorf(v) and absf(v) < 9.0e15 else v
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[k] = _fix_numbers(v[k])
			return out
		TYPE_ARRAY:
			var out := []
			for x in v:
				out.append(_fix_numbers(x))
			return out
	return v


# --- Survival helpers -----------------------------------------------------------

## Hurts every crew member; guards at 0 die, the leader at 0 ends the run.
func _harm_crew(amount: int, guard_death: String, leader_death: String, only: Array = []) -> void:
	for i in range(caravan.members.size() - 1, -1, -1):
		var m: Dictionary = caravan.members[i]
		if not only.is_empty() and not (m in only):
			continue
		m["hp"] = maxi(0, m["hp"] - amount)
		if m["hp"] == 0 and not m["leader"]:
			_log("Day %d: %s %s." % [day, m["name"], guard_death])
			caravan.remove_guard(i)
	if caravan.leader_health <= 0:
		caravan.leader_health = 0
		game_over = true
		_log("Day %d: %s. The caravan is lost." % [day, leader_death])


func _disease_day(fed: bool) -> void:
	var dz: Dictionary = data.rules["disease"]
	var sick_now := caravan.sick_count()
	# New infections: from sick crewmates, dirty wounds and hunger.
	for m in caravan.members:
		if int(m.get("sick", 0)) > 0:
			continue
		var chance := sick_now * float(dz["contagion_per_sick_per_day"])
		chance += m["wounds"]["torso"] * float(dz["infection_chance_per_torso_wound"])
		if not fed:
			chance += float(dz["hungry_infection_chance"])
		if rng.randf() < chance:
			make_sick(m)
	# The sick suffer, and slowly recover.
	var sufferers := []
	for m in caravan.members:
		if int(m.get("sick", 0)) > 0:
			sufferers.append(m)
			caravan.change_morale(m, int(dz["morale_per_day"]))
			m["sick"] -= 1
			if m["sick"] == 0:
				_log("Day %d: %s's fever breaks." % [day, m["name"]])
	if not sufferers.is_empty():
		_harm_crew(int(dz["daily_damage"]), "dies of fever", "the fever takes you", sufferers)


func make_sick(m: Dictionary) -> void:
	if int(m.get("sick", 0)) > 0:
		return
	m["sick"] = int(data.rules["disease"]["duration_days"])
	_log("Day %d: %s falls ill with a fever." % [day, m["name"]])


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
