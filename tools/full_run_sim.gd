extends SceneTree
## Plays whole runs with every system on (trade, ambushes, events, survival)
## using simple automatic choices, to catch crashes and check survival odds.
##   godot --headless -s res://tools/full_run_sim.gd

const RUNS := 12
const DAYS := 150


func _init() -> void:
	var alive := 0
	for seed_value in RUNS:
		var s := GameState.new(GameData.load_default(), seed_value)
		var battles := 0
		var events := 0
		var guard := 0
		while s.day < DAYS and not s.game_over and guard < 2000:
			guard += 1
			if s.caravan.gold < 80 and s.caravan.rations() > 0:
				s.work_day()
				continue
			var dest := _trade(s)
			var r := s.travel(dest)
			if not r["ok"] and s.combat == null and s.pending_event.is_empty():
				s.work_day()
			while not s.game_over and (s.combat != null or not s.pending_event.is_empty()):
				if s.combat != null:
					battles += 1
					var n := 0
					while not s.combat.finished and n < 3000:
						if s.combat.needs_input():
							var u := s.combat.current_unit()
							if u.kind == "leader" and u.hp < u.max_hp * 0.3:
								s.combat.flee()
							else:
								s.combat.auto_player_turn()
						else:
							s.combat.run_ai_turn()
						n += 1
					r = s.finish_combat()
				else:
					events += 1
					var pick := 0
					for i in s.pending_event["choices"].size():
						if s.choice_block_reason(i) == "":
							pick = i
					r = s.resolve_event(pick)
		var verdict := "died" if s.game_over else "alive"
		if s.game_over:
			print("   last: ", s.log_lines.slice(-3))
		if not s.game_over:
			alive += 1
		print("seed %2d: %s on day %3d, gold %5d, guards %d, battles %2d, events %2d" % [seed_value, verdict, s.day, s.caravan.gold, s.caravan.guards, battles, events])
	print("%d / %d runs alive after %d days" % [alive, RUNS, DAYS])
	quit()


## Sell everything, keep 2 guards and supplies for a week, then buy the good
## with the best margin at a neighbouring town. Returns the destination.
func _trade(s: GameState) -> String:
	for gid in s.data.market_good_ids():
		if not s.data.is_supply(gid) and s.caravan.cargo[gid] > 0:
			s.sell(gid, s.caravan.cargo[gid])
	for c in range(s.contracts.size() - 1, -1, -1):
		if s.can_deliver(s.contracts[c]):
			s.deliver_contract(c)
	while s.caravan.guards < 2 and s.caravan.gold > 300:
		if not s.hire_recruit(0)["ok"]:
			break
	if s.caravan.oxen < 2 and s.caravan.gold > 200:
		s.buy_ox()
	for m in range(s.caravan.members.size()):
		var mem: Dictionary = s.caravan.members[m]
		if int(mem.get("sick", 0)) > 0 or CombatScreenless.wounded(mem):
			s.treat(m)
	var need_food := s.caravan.daily_rations() * 7 - s.caravan.rations()
	if need_food > 0:
		s.buy("rations", mini(need_food, s.max_buyable("rations")))
	var need_water := s.caravan.daily_water("plain") * 7 - s.caravan.water()
	if need_water > 0:
		s.buy("water", mini(need_water, s.max_buyable("water")))
	if s.caravan.cargo["medicine"] < 2:
		s.buy("medicine", mini(2, s.max_buyable("medicine")))
	var reserve := 150
	var best := {"score": 0.0}
	var towns: Array = s.data.neighbours(s.current_town).keys()
	for n in towns:
		var days := s.travel_days(n)
		for gid in s.data.market_good_ids():
			if s.data.is_supply(gid):
				continue
			var q := 5
			while q <= mini(s.max_buyable(gid), 40):
				var cost := s.market().quote_buy(gid, q)
				if cost > s.caravan.gold - reserve:
					break
				var score := float(s.markets[n].quote_sell(gid, q) - cost) / days
				if score > best["score"]:
					best = {"score": score, "good": gid, "qty": q, "to": n}
				q += 5
	if best.has("good"):
		s.buy(best["good"], best["qty"])
		return best["to"]
	return towns[s.rng.randi_range(0, towns.size() - 1)]


class CombatScreenless:
	static func wounded(m: Dictionary) -> bool:
		for part in m["wounds"]:
			if m["wounds"][part] > 1:
				return true
		return false
