extends SceneTree
## Plays a greedy trader for N days and prints the result, to check the economy.
##   godot --headless -s res://tools/balance_sim.gd
## Strategy: in each town, sell everything, keep enough rations for the next
## leg, then fill the wagon with the good that has the best known margin at
## a neighbouring town, and travel there.

const DAYS := 100


func _init() -> void:
	var s := GameState.new(GameData.load_default())
	s.ambushes_enabled = false   # trade only; see combat_sim.gd for battles
	s.events_enabled = false
	var trips := 0
	while s.day < DAYS and not s.game_over:
		var rid: String = s.data.rations["id"]
		for gid in s.data.market_good_ids():
			if not s.data.is_supply(gid) and s.caravan.cargo[gid] > 0:
				s.sell(gid, s.caravan.cargo[gid])
		# Pick best (good, neighbour) by profit per day for a full wagon.
		var best := {"score": 0.0}
		for n in s.data.neighbours(s.current_town):
			var days := s.travel_days(n)
			var need := days * s.caravan.daily_rations() + 2
			var food := maxi(0, need - s.caravan.rations())
			if food > 0:
				s.buy(rid, mini(food, s.max_buyable(rid)))
			var drink := maxi(0, days * s.caravan.daily_water("plain") + 2 - s.caravan.water())
			if drink > 0:
				s.buy("water", mini(drink, s.max_buyable("water")))
			for gid in s.data.market_good_ids():
				if s.data.is_supply(gid):
					continue
				var max_q := s.max_buyable(gid)
				var q := 5
				while q <= max_q:
					var profit: float = s.markets[n].quote_sell(gid, q) - s.market().quote_buy(gid, q)
					var score := profit / days
					if score > best["score"]:
						best = {"score": score, "good": gid, "qty": q, "to": n}
					q += 5
		if best.has("good"):
			s.buy(best["good"], best["qty"])
			s.travel(best["to"])
		else:
			var n2: String = s.data.neighbours(s.current_town).keys().pick_random()
			s.travel(n2)
		trips += 1
		if OS.has_environment("SIM_TRACE"):
			print("day %d at %s gold %d best %s" % [s.day, s.current_town, s.caravan.gold, best])
	print("Day %d, trips %d, gold %d, guards %d, health %d, over=%s" % [s.day, trips, s.caravan.gold, s.caravan.guards, s.caravan.leader_health, s.game_over])
	quit()
