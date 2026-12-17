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
		"test_combat_setup",
		"test_line_of_sight",
		"test_player_move_and_turn_order",
		"test_enemies_approach",
		"test_skills_cost_energy_and_cooldown",
		"test_impale_roots_target",
		"test_looter_steals_and_returns_loot",
		"test_battles_finish",
		"test_ambush_interrupts_and_resumes_travel",
		"test_no_trading_on_the_road",
		"test_hire_with_weapon",
		"test_oxen_on_the_field",
		"test_wolves_go_for_oxen",
		"test_lost_ox_reduces_capacity",
		"test_overloaded_wagon_cannot_leave",
		"test_wounds_change_stats",
		"test_medicine_treats_wounds",
		"test_ambush_uses_road_terrain",
		"test_all_ambush_types_finish",
		"test_leader_mode_controls_only_leader",
		"test_orders_cost_leader_turn",
		"test_leader_mode_battles_finish",
		"test_protect_order_stays_near_wagon",
		"test_glutton_eats_double",
		"test_hunger_lowers_morale_devout_floor",
		"test_low_morale_guards_desert",
		"test_recruits_and_hiring",
		"test_ale_lifts_morale_once_a_day",
		"test_coward_panics_when_hurt",
		"test_low_morale_ignores_orders",
		"test_shortest_days",
		"test_reputation_changes_prices",
		"test_haul_contract_round_trip",
		"test_supply_contract_needs_goods",
		"test_missed_deadline_costs_reputation",
		"test_trusted_contracts_need_reputation",
		"test_event_data_valid",
		"test_event_interrupts_and_resumes_travel",
		"test_every_event_choice_resolves",
		"test_water_used_on_the_road_only",
		"test_thirst_hurts_more_than_hunger",
		"test_disease_spreads_and_medicine_cures",
		"test_faction_reputation_spreads",
		"test_new_weapon_skills",
		"test_every_terrain_has_a_working_battle",
		"test_flee_saves_crew_loses_cargo",
		"test_no_oxen_hand_pull",
		"test_work_day_pays",
		"test_save_and_load_round_trip",
		"test_cannot_save_on_the_road",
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
	var s := GameState.new(GameData.load_default(), 1)
	s.ambushes_enabled = false
	s.events_enabled = false
	return s


# -----------------------------------------------------------------------------

func test_data_is_valid() -> void:
	var d := GameData.load_default()
	_check(d.validate().is_empty(), "validate() reports problems: %s" % [d.validate()])
	_check(d.goods.size() >= 8, "expected at least 8 trade goods, got %d" % d.goods.size())
	_check(d.towns.size() >= 5, "expected at least 5 towns, got %d" % d.towns.size())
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
	_check(s.caravan.guards == start["guard_weapons"].size(), "start guards")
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


# --- Combat ------------------------------------------------------------------

func _combat(enemies: Array, seed_value: int = 7) -> CombatState:
	var s := _new_state()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return CombatState.new(s.data, s.caravan, enemies, rng)


func _play_out(c: CombatState, max_actions: int = 2000) -> int:
	var n := 0
	while not c.finished and n < max_actions:
		if c.is_player_turn():
			c.auto_player_turn()
		else:
			c.run_enemy_turn()
		n += 1
	return n


func _place(c: CombatState, u, p: Vector2i) -> void:
	# Teleport for test setup; tile must be free.
	u.pos = p


func test_combat_setup() -> void:
	var c := _combat(["bandit", "bandit_archer", "cutpurse"])
	var players := c.units.filter(func(u): return u.team == "player")
	var enemies := c.units.filter(func(u): return u.team == "enemy")
	_check(players.size() == c.caravan.members.size(), "one unit per crew member")
	_check(enemies.size() == 3, "three enemies")
	var seen := {}
	for u in c.units:
		_check(c.in_bounds(u.pos) and not c.is_blocking(u.pos), "%s on a walkable tile" % u.name)
		_check(not seen.has(u.pos), "units do not share tiles")
		seen[u.pos] = true
	_check(c.order[0].initiative >= c.order[-1].initiative, "order sorted by initiative")


func test_line_of_sight() -> void:
	var c := _combat(["bandit"])
	# Row 3 has rocks at x=2,3 ("..##...")
	_check(not c.has_los(Vector2i(0, 3), Vector2i(5, 3)), "rocks block line of sight")
	_check(c.has_los(Vector2i(0, 2), Vector2i(5, 2)), "open ground does not")


func test_player_move_and_turn_order() -> void:
	var c := _combat(["bandit"])
	while not c.is_player_turn():
		c.run_enemy_turn()
	var u := c.current_unit()
	var from: Vector2i = u.pos
	var target: Vector2i = c.move_targets(u)[0]
	_check(c.step_toward(target), "move succeeds")
	_check(u.pos == target and CombatState.dist(from, u.pos) == 1, "moved exactly one tile")
	_check(c.current_unit() != u, "turn passed to the next unit")


func test_enemies_approach() -> void:
	var c := _combat(["bandit"])
	var bandit = c.units.filter(func(u): return u.team == "enemy")[0]
	var leader = c.units[0]
	var before := CombatState.dist(bandit.pos, leader.pos)
	for i in 12:
		if c.is_player_turn():
			c.wait()
		else:
			c.run_enemy_turn()
	_check(CombatState.dist(bandit.pos, leader.pos) < before or c.finished, "bandit moves closer")


func test_skills_cost_energy_and_cooldown() -> void:
	var c := _combat(["bandit"])
	while c.current_unit().kind != "leader":
		if c.is_player_turn():
			c.wait()
		else:
			c.run_enemy_turn()
	var u := c.current_unit()
	u.hp = 50
	var energy := u.energy
	_check(c.use_skill("second_wind"), "second wind usable")
	_check(u.hp > 50, "second wind heals")
	_check(u.energy < energy, "energy spent")
	_check(u.cooldowns["second_wind"] > 0, "cooldown set")
	while c.current_unit() != u:
		if c.is_player_turn():
			c.wait()
		else:
			c.run_enemy_turn()
	_check(c.skill_block_reason(u, "second_wind") != "", "skill blocked while recharging")
	_check(not c.use_skill("second_wind"), "cannot use while recharging")


func test_impale_roots_target() -> void:
	var s := _new_state()
	s.caravan.members[1]["weapon"] = "spear"
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var c := CombatState.new(s.data, s.caravan, ["bandit"], rng)
	while not (c.is_player_turn() and c.current_unit().weapon == "spear"):
		if c.is_player_turn():
			c.wait()
		else:
			c.run_enemy_turn()
	var u := c.current_unit()
	var bandit = c.units.filter(func(x): return x.team == "enemy")[0]
	bandit.pos = u.pos + Vector2i(2, 0) if c.is_free(u.pos + Vector2i(2, 0)) else u.pos + Vector2i(-2, 0)
	u.accuracy = 5.0  # guarantee the hit
	bandit.hp = 999
	_check(c.use_skill("impale", bandit.pos), "impale reaches 2 tiles")
	_check(bandit.rooted > 0, "target rooted")
	_check(c.move_targets(bandit).is_empty(), "rooted unit cannot move")


func test_looter_steals_and_returns_loot() -> void:
	var s := _new_state()
	s.caravan.cargo["medicine"] = 10
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var c := CombatState.new(s.data, s.caravan, ["cutpurse"], rng)
	var thief = c.units.filter(func(x): return x.team == "enemy")[0]
	var spot := Vector2i(-1, -1)
	for y in c.height:
		for x in c.width:
			var p := Vector2i(x, y)
			if spot == Vector2i(-1, -1) and c.is_free(p) and c._next_to_wagon(p):
				spot = p
	thief.pos = spot
	while c.current_unit() != thief:
		c.wait()
	c.run_enemy_turn()
	_check(not thief.stolen.is_empty(), "cutpurse stole something")
	_check(s.caravan.cargo["medicine"] < 10, "medicine taken (most valuable first)")
	thief.hp = 1
	thief.dodge = -5.0
	while not c.is_player_turn():
		c.run_enemy_turn()
	var u := c.current_unit()
	u.accuracy = 5.0
	u.pos = thief.pos + Vector2i(0, 1) if c.is_free(thief.pos + Vector2i(0, 1)) else u.pos
	thief.pos = u.pos + Vector2i(1, 0) if c.is_free(u.pos + Vector2i(1, 0)) else thief.pos
	if CombatState.dist(u.pos, thief.pos) <= u.attack_range:
		c.attack(thief.pos)
		_check(s.caravan.cargo["medicine"] == 10, "loot returned when the thief dies")
		_check(c.finished and c.victory, "victory when no enemies remain")
	else:
		_check(false, "test setup could not place units")


func test_battles_finish() -> void:
	var wins := 0
	for seed_value in 20:
		var s := _new_state()
		s.caravan.guards = 3
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var c := CombatState.new(s.data, s.caravan, CombatState.roll_enemies(s.data, 0.4, rng), rng)
		var actions := _play_out(c)
		_check(c.finished, "battle %d finished (%d actions)" % [seed_value, actions])
		if c.victory:
			wins += 1
		elif OS.has_environment("TRACE_BATTLES"):
			var hp := []
			for u in c.units:
				hp.append("%s:%d" % [u.name, u.hp])
			print("  lost seed %d after %d actions: %s" % [seed_value, actions, hp])
	print("  auto-battles won: %d / 20" % wins)
	_check(wins >= 10, "a full crew should win most average fights")


func test_ambush_interrupts_and_resumes_travel() -> void:
	var s := _new_state()
	s.ambushes_enabled = true
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	var r := s.travel("pinewatch")
	_check(r.get("ambush", false) and s.combat != null, "ambush starts a battle")
	_check(s.current_town == "ashford" and not s.journey.is_empty(), "still on the road")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.0
	# Win instantly: kill every enemy.
	for u in s.combat.units:
		if u.team == "enemy":
			u.hp = 0
	s.combat._check_end()
	var r2 := s.finish_combat()
	_check(r2["ok"] and s.current_town == "pinewatch", "journey resumes and arrives after victory")
	_check(s.day == 5, "the trip still took 4 days")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35


func test_no_trading_on_the_road() -> void:
	var s := _new_state()
	s.ambushes_enabled = true
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	s.travel("pinewatch")
	_check(not s.buy("grain", 1)["ok"], "no buying during an ambush")
	_check(not s.wait_day()["ok"], "no waiting during an ambush")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35


func test_hire_with_weapon() -> void:
	var s := _new_state()
	var n := s.caravan.guards
	_check(s.hire_guard("bow")["ok"], "hire an archer")
	_check(s.caravan.guards == n + 1 and s.caravan.members[-1]["weapon"] == "bow", "archer added")
	_check(s.dismiss_guard()["ok"] and s.caravan.guards == n, "dismiss last guard")


# --- Phase 3 -------------------------------------------------------------------

func test_oxen_on_the_field() -> void:
	var c := _combat(["bandit"])
	var oxen := c.units.filter(func(u): return u.kind == "ox")
	_check(oxen.size() == c.caravan.oxen, "one ox unit per ox in the caravan")
	_check(not c.order.any(func(u): return u.kind == "ox"), "oxen never take turns")
	var bandit = c.units.filter(func(u): return u.team == "enemy")[0]
	_check(not c.enemies_of(bandit).any(func(u): return u.kind == "ox"), "bandits ignore oxen")


func test_wolves_go_for_oxen() -> void:
	var c := _combat(["wolf"])
	var wolf = c.units.filter(func(u): return u.team == "enemy")[0]
	var ox = c.units.filter(func(u): return u.kind == "ox")[0]
	_check(c.enemies_of(wolf).has(ox), "wolves may attack oxen")
	var before := CombatState.dist(wolf.pos, ox.pos)
	for i in 8:
		if c.finished:
			break
		if c.is_player_turn():
			c.wait()
		else:
			c.run_enemy_turn()
	_check(CombatState.dist(wolf.pos, ox.pos) < before, "wolf heads for the oxen")


func test_lost_ox_reduces_capacity() -> void:
	var s := _new_state()
	var cap := s.caravan.capacity()
	s.ambushes_enabled = true
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	s.travel("pinewatch")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.0
	for u in s.combat.units:
		if u.kind == "ox":
			u.hp = 0
			s.combat._on_death(u)
			break
	for u in s.combat.units:
		if u.team == "enemy":
			u.hp = 0
	s.combat._check_end()
	s.finish_combat()
	_check(s.caravan.oxen == 1, "one ox lost")
	_check(s.caravan.capacity() < cap, "capacity drops with the ox")
	_check(s.buy_ox()["ok"] and s.caravan.capacity() == cap, "buying an ox restores capacity")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35


func test_overloaded_wagon_cannot_leave() -> void:
	var s := _new_state()
	s.caravan.cargo["iron"] = 40   # 200 kg
	s.caravan.oxen = 1           # 150 kg
	_check(not s.can_travel("pinewatch")["ok"], "too heavy to leave")
	s.caravan.oxen = 2
	_check(s.can_travel("pinewatch")["ok"], "fine with two oxen")


func test_wounds_change_stats() -> void:
	var s := _new_state()
	s.caravan.members[0]["wounds"]["arms"] = 2
	s.caravan.members[0]["wounds"]["head"] = 1
	var rng := RandomNumberGenerator.new()
	var c := CombatState.new(s.data, s.caravan, ["bandit"], rng)
	var leader = c.units[0]
	_check(leader.accuracy < leader.base_accuracy, "arm wounds lower accuracy")
	_check(leader.max_energy < leader.base_max_energy, "head wounds lower energy")
	leader.wounds["torso"] = 2
	var hp: int = leader.hp
	c._start_turn_for_test(leader)
	_check(leader.hp == hp - 2, "torso wounds bleed each turn")


func test_medicine_treats_wounds() -> void:
	var s := _new_state()
	s.caravan.members[1]["wounds"]["legs"] = 2
	_check(not s.treat(1)["ok"], "no medicine, no treatment")
	s.caravan.cargo["medicine"] = 1
	_check(s.treat(1)["ok"], "treatment works")
	_check(s.caravan.members[1]["wounds"]["legs"] == 1 and s.caravan.cargo["medicine"] == 0, "one level healed, one medicine used")


func test_ambush_uses_road_terrain() -> void:
	var s := _new_state()
	var rng := RandomNumberGenerator.new()
	var c := CombatState.create_ambush(s.data, s.caravan, "forest", 0.5, rng)
	_check(c.map_id == "forest", "forest road gives a forest battle")


func test_all_ambush_types_finish() -> void:
	for ambush_id in GameData.load_default().combat["ambushes"]:
		for seed_value in 5:
			var s := _new_state()
			s.caravan.guards = 3
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			var c := CombatState.new(s.data, s.caravan, CombatState.roll_enemies(s.data, 0.5, rng, ambush_id), rng, "plain")
			_play_out(c)
			_check(c.finished, "%s battle %d finishes" % [ambush_id, seed_value])


# --- Phase 4: Leader mode -------------------------------------------------------

func test_leader_mode_controls_only_leader() -> void:
	var c := _combat(["bandit", "bandit"])
	c.set_control_mode("leader")
	var guard_turns := 0
	for i in 30:
		if c.finished:
			break
		var u := c.current_unit()
		if c.needs_input():
			_check(u.kind == "leader", "only the leader waits for input")
			c.wait()
		else:
			if u.team == "player":
				guard_turns += 1
			_check(c.run_ai_turn(), "AI plays non-leader turns")
	_check(guard_turns > 0, "guards acted on their own")
	c.set_control_mode("commander")
	while not c.finished and not c.is_player_turn():
		c.run_ai_turn()
	_check(c.finished or c.needs_input(), "commander mode gives control of every crew member")


func test_orders_cost_leader_turn() -> void:
	var c := _combat(["bandit"])
	c.set_control_mode("leader")
	while not c.needs_input():
		c.run_ai_turn()
	var guard = c.units.filter(func(u): return u.kind == "guard")[0]
	var leader := c.current_unit()
	_check(c.give_order(guard.id, "protect"), "order accepted")
	_check(guard.order == "protect" and c.caravan.members[guard.member_index]["order"] == "protect", "order stored on unit and crew")
	_check(c.current_unit() != leader, "giving an order used the turn")


func test_leader_mode_battles_finish() -> void:
	var wins := 0
	for seed_value in 15:
		var s := _new_state()
		s.caravan.guards = 3
		for i in range(1, 4):
			s.caravan.members[i]["order"] = ["attack", "follow", "distance"][i - 1]
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var c := CombatState.new(s.data, s.caravan, CombatState.roll_enemies(s.data, 0.4, rng), rng)
		c.control_mode = "leader"
		var n := 0
		while not c.finished and n < 3000:
			if c.needs_input():
				c.auto_player_turn()
			else:
				c.run_ai_turn()
			n += 1
		_check(c.finished, "leader-mode battle %d finishes" % seed_value)
		if c.victory:
			wins += 1
	print("  leader-mode auto-battles won: %d / 15" % wins)
	_check(wins >= 10, "allied AI wins most average fights")


func test_protect_order_stays_near_wagon() -> void:
	var s := _new_state()
	s.caravan.members[1]["order"] = "protect"
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var c := CombatState.new(s.data, s.caravan, ["bandit_archer"], rng)
	c.control_mode = "leader"
	var guard = c.units.filter(func(u): return u.kind == "guard")[0]
	var wagon := c._wagon_center()
	for i in 20:
		if c.finished:
			break
		if c.needs_input():
			c.wait()
		else:
			c.run_ai_turn()
	_check(c.finished or CombatState.dist(guard.pos, wagon) <= 5, "protecting guard stays by the wagon")


# --- Phase 4: morale and traits ---------------------------------------------------

func test_glutton_eats_double() -> void:
	var s := _new_state()
	var base := s.caravan.daily_rations()
	s.caravan.add_guard("sword", "glutton")
	_check(s.caravan.daily_rations() == base + 2, "a glutton eats two rations")


func test_hunger_lowers_morale_devout_floor() -> void:
	var s := _new_state()
	s.caravan.cargo["rations"] = 0
	var plain := s.caravan.members[1]
	var devout := s.caravan.add_guard("sword", "devout")
	s.caravan.gold = 10000
	s.journey = {"from": "ashford", "to": "pinewatch", "days_left": 9}   # on the road: no town bonus
	for i in 3:
		s._advance_day()
	_check(plain["morale"] < 70, "hunger lowers morale")
	_check(devout["morale"] >= 40, "devout morale has a floor")


func test_low_morale_guards_desert() -> void:
	var s := _new_state()
	s.caravan.gold = 10000
	s.caravan.members[1]["morale"] = 0
	s.journey = {"from": "ashford", "to": "pinewatch", "days_left": 99}
	for i in 60:
		s._advance_day()
		if s.caravan.guards == 0:
			break
	_check(s.caravan.guards == 0, "a miserable guard eventually deserts")


func test_recruits_and_hiring() -> void:
	var s := _new_state()
	var list := s.town_recruits()
	_check(list.size() == int(s.data.rules["caravan"]["recruits_per_town"]), "recruits offered")
	_check(s.town_recruits() == list, "same recruits until refresh")
	var g: Dictionary = list[0]
	s.caravan.gold = 1000
	var n := s.caravan.guards
	_check(s.hire_recruit(0)["ok"], "hire a recruit")
	_check(s.caravan.guards == n + 1 and s.caravan.members[-1]["name"] == g["name"], "recruit joins")
	_check(not s.caravan.members[-1].has("cost"), "cost not kept on the member")
	_check(s.town_recruits().size() == list.size(), "hired recruit leaves the list")


func test_ale_lifts_morale_once_a_day() -> void:
	var s := _new_state()
	s.caravan.members[1]["morale"] = 30
	_check(not s.share_ale()["ok"], "no ale, no party")
	s.caravan.cargo["ale"] = 2
	_check(s.share_ale()["ok"] and s.caravan.members[1]["morale"] > 30, "ale lifts morale")
	_check(not s.share_ale()["ok"], "only once a day")


func test_coward_panics_when_hurt() -> void:
	var s := _new_state()
	s.caravan.members[1]["trait"] = "coward"
	s.caravan.members[1]["hp"] = 10
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var c := CombatState.new(s.data, s.caravan, ["bandit"], rng)
	var guard = c.units.filter(func(u): return u.kind == "guard")[0]
	var n := 0
	while not guard.panicking and not c.finished and n < 50:
		if c.needs_input():
			c.wait()
		else:
			c.run_ai_turn()
		n += 1
	_check(guard.panicking or c.finished, "hurt coward panics")
	if guard.panicking:
		_check(c.current_unit() != guard or not c.needs_input(), "panicking guard is not player-controlled")


func test_low_morale_ignores_orders() -> void:
	var s := _new_state()
	s.caravan.members[1]["morale"] = 5
	var c := _combat_from(s, ["bandit"])
	c.control_mode = "leader"
	while not c.needs_input():
		c.run_ai_turn()
	var guard = c.units.filter(func(u): return u.kind == "guard")[0]
	c.give_order(guard.id, "protect")
	_check(guard.order != "protect", "a demoralised guard refuses orders")


func _combat_from(s: GameState, enemies: Array) -> CombatState:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	return CombatState.new(s.data, s.caravan, enemies, rng)


# --- Phase 4: contracts and reputation ---------------------------------------------

func _contract(s: GameState, kind: String) -> int:
	# Find (or force) an offer of the given kind in the current town.
	for attempt in 50:
		var list := s.town_contracts()
		for i in list.size():
			if list[i]["kind"] == kind and list[i]["min_rep"] == 0:
				return i
		s.contract_offers.clear()
	return -1


func test_shortest_days() -> void:
	var d := GameData.load_default()
	_check(d.shortest_days("ashford", "ashford") == 0, "same town")
	_check(d.shortest_days("saltmere", "pinewatch") == 7, "saltmere to pinewatch via ashford is 7 days")


func test_reputation_changes_prices() -> void:
	var s := _new_state()
	var m := s.market()
	var buy := m.buy_price("iron")
	var sell := m.sell_price("iron")
	s.change_reputation(s.current_town, 100)
	_check(m.buy_price("iron") < buy and m.sell_price("iron") > sell, "reputation gives better prices")
	_check(s.get_reputation(s.current_town) == 100, "capped at max")


func test_haul_contract_round_trip() -> void:
	var s := _new_state()
	var i := _contract(s, "haul")
	_check(i >= 0, "a haul contract is offered")
	var c: Dictionary = s.town_contracts()[i]
	var load := s.caravan.load_weight()
	_check(s.accept_contract(i)["ok"], "accept haul")
	_check(is_equal_approx(s.caravan.load_weight(), load + c["weight"]), "crates added to the load")
	var gold := s.caravan.gold
	s.current_town = c["dest"]   # teleport for the test
	_check(s.can_deliver(c), "deliverable at destination")
	_check(s.deliver_contract(0)["ok"], "deliver")
	_check(s.caravan.gold == gold + c["reward"], "paid")
	_check(is_equal_approx(s.caravan.load_weight(), load), "crates removed")
	_check(s.get_reputation(c["dest"]) > 0, "reputation gained")


func test_supply_contract_needs_goods() -> void:
	var s := _new_state()
	var i := _contract(s, "supply")
	var c: Dictionary = s.town_contracts()[i]
	s.accept_contract(i)
	s.current_town = c["dest"]
	_check(not s.can_deliver(c), "cannot deliver without the goods")
	s.caravan.cargo[c["good"]] = c["qty"]
	_check(s.deliver_contract(0)["ok"] and s.caravan.cargo[c["good"]] == 0, "goods handed over")


func test_missed_deadline_costs_reputation() -> void:
	var s := _new_state()
	var i := _contract(s, "haul")
	s.accept_contract(i)
	var origin: String = s.contracts[0]["origin"]
	s.caravan.gold = 100000
	s.caravan.cargo["rations"] = 1000
	for d in 40:
		s.wait_day()
	_check(s.contracts.is_empty(), "expired contract removed")
	_check(s.get_reputation(origin) < 0, "reputation lost with the issuer")
	_check(is_zero_approx(s.caravan.sealed_cargo_kg), "crates taken back")


func test_trusted_contracts_need_reputation() -> void:
	var s := _new_state()
	for attempt in 50:
		for i in s.town_contracts().size():
			var c: Dictionary = s.town_contracts()[i]
			if c["min_rep"] > 0:
				_check(not s.accept_contract(i)["ok"], "trusted contract refused to strangers")
				s.change_reputation(s.current_town, c["min_rep"])
				_check(s.accept_contract(i)["ok"], "accepted once trusted")
				return
		s.contract_offers.clear()
	_check(false, "no trusted contract was ever offered")


# --- Phase 4: road events ------------------------------------------------------------

func test_event_data_valid() -> void:
	var d := GameData.load_default()
	_check(d.events["events"].size() >= 10, "at least ten events")
	for e in d.events["events"]:
		_check(e.has("title") and e.has("text") and not e["choices"].is_empty(), "event %s is complete" % e["id"])


func _force_event(s: GameState, id: String) -> void:
	for e in s.data.events["events"]:
		if e["id"] == id:
			s.pending_event = e


func test_event_interrupts_and_resumes_travel() -> void:
	var s := _new_state()
	s.events_enabled = true
	s.data.events["rules"]["chance_per_day"] = 100.0
	var r := s.travel("pinewatch")
	_check(r.get("event", false) and not s.pending_event.is_empty(), "an event stops the trip")
	s.data.events["rules"]["chance_per_day"] = 0.0
	_force_event(s, "storm")
	var r2 := s.resolve_event(0)   # wait it out: 1 day delay
	_check(r2.has("event_text") and s.pending_event.is_empty(), "choice resolved with text")
	_check(s.current_town == "pinewatch" and s.day == 6, "trip resumed with a 1-day delay")


func test_every_event_choice_resolves() -> void:
	var d := GameData.load_default()
	for e in d.events["events"]:
		for i in e["choices"].size():
			var s := _new_state()
			s.caravan.gold = 1000
			s.caravan.cargo["medicine"] = 5
			s.caravan.cargo["ale"] = 5
			s.caravan.cargo["rations"] = 50
			s.caravan.cargo["relics"] = 2
			s.journey = {"from": "ashford", "to": "pinewatch", "days_left": 2}
			_force_event(s, e["id"])
			_check(s.choice_block_reason(i) == "", "%s choice %d affordable" % [e["id"], i])
			var r := s.resolve_event(i)
			_check(r.has("event_text"), "%s choice %d resolves" % [e["id"], i])
			if r.get("ambush", false):
				_check(s.combat != null, "%s choice %d starts a battle" % [e["id"], i])


# --- Saving ------------------------------------------------------------------------------

func test_save_and_load_round_trip() -> void:
	var s := _new_state()
	s.caravan.gold = 5000
	s.buy("iron", 12)
	s.hire_guard("bow")
	s.caravan.members[1]["wounds"]["arms"] = 2
	s.caravan.members[1]["morale"] = 33
	s.change_reputation("ashford", 25)
	var i := _contract(s, "haul")
	s.accept_contract(i)
	s.travel("greyhold")
	s.wait_day()
	var text := s.to_json()
	var t := GameState.from_json(s.data, text)
	_check(t != null, "save parses")
	_check(t.day == s.day and t.current_town == s.current_town, "day and town")
	_check(t.caravan.gold == s.caravan.gold and t.caravan.cargo["iron"] == 12, "gold and cargo")
	_check(t.caravan.members.size() == s.caravan.members.size(), "crew")
	_check(t.caravan.members[1]["wounds"] == s.caravan.members[1]["wounds"] and t.caravan.members[1]["morale"] == s.caravan.members[1]["morale"], "wounds and morale")
	_check(typeof(t.caravan.members[1]["hp"]) == TYPE_INT, "numbers come back as ints")
	_check(t.get_reputation("ashford") == 25 and t.market().reputation_bonus == s.market().reputation_bonus, "reputation")
	_check(t.contracts.size() == 1 and is_equal_approx(t.caravan.sealed_cargo_kg, s.caravan.sealed_cargo_kg), "contracts")
	_check(t.market().buy_price("salt") == s.market().buy_price("salt"), "market prices")
	_check(t.rng.state == s.rng.state, "random state")
	_check(t.to_json() == text, "saving again gives the same file")


func test_cannot_save_on_the_road() -> void:
	var s := _new_state()
	s.ambushes_enabled = true
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	s.travel("pinewatch")
	_check(not s.can_save(), "no saving mid-battle")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35


# --- Survival and factions ------------------------------------------------------------------

func test_water_used_on_the_road_only() -> void:
	var s := _new_state()
	var w := s.caravan.water()
	s.wait_day()
	_check(s.caravan.water() == w, "towns have wells")
	s.caravan.cargo["water"] = 100
	s.travel("pinewatch")   # forest: half water
	var forest_use := 100 - s.caravan.water()
	s.caravan.cargo["water"] = 100
	s.travel("ashford")
	s.caravan.cargo["water"] = 100
	s.travel("saltmere")    # plain: 1.5x
	var plain_use := 100 - s.caravan.water()
	_check(forest_use > 0 and plain_use > 0, "water used on the road")
	_check(plain_use / 3.0 > forest_use / 4.0, "dry plains use more water per day than forests")


func test_thirst_hurts_more_than_hunger() -> void:
	var a := _new_state()
	a.caravan.cargo["water"] = 0
	a.caravan.cargo["rations"] = 100
	a.journey = {"from": "ashford", "to": "greyhold", "days_left": 5}
	a._advance_day()
	var b := _new_state()
	b.caravan.cargo["water"] = 100
	b.caravan.cargo["rations"] = 0
	b.journey = {"from": "ashford", "to": "greyhold", "days_left": 5}
	b._advance_day()
	_check(a.caravan.leader_health < b.caravan.leader_health, "thirst is worse than hunger")


func test_disease_spreads_and_medicine_cures() -> void:
	var s := _new_state()
	s.caravan.gold = 10000
	s.caravan.guards = 3
	s.data.rules["disease"]["contagion_per_sick_per_day"] = 1.0
	s.make_sick(s.caravan.members[1])
	var hp: int = s.caravan.members[1]["hp"]
	s.wait_day()
	_check(s.caravan.sick_count() > 1, "fever spreads")
	_check(s.caravan.members[1]["hp"] < hp, "the sick lose health")
	s.caravan.cargo["medicine"] = 1
	_check(s.treat(1)["ok"] and int(s.caravan.members[1]["sick"]) == 0, "medicine cures the fever")
	s.data.rules["disease"]["contagion_per_sick_per_day"] = 0.06


func test_faction_reputation_spreads() -> void:
	var s := _new_state()
	s.change_reputation("saltmere", 20)
	_check(s.get_reputation("vell_crossing") == 10, "guild towns share half the reputation")
	_check(s.get_reputation("ashford") == 0, "other factions do not care")


# --- Phase 5 content ------------------------------------------------------------------------

func test_new_weapon_skills() -> void:
	var s := _new_state()
	s.caravan.members[0]["weapon"] = "axe"
	var c := _combat_from(s, ["deserter"])
	while c.current_unit().kind != "leader":
		if c.needs_input():
			c.wait()
		else:
			c.run_ai_turn()
	var u := c.current_unit()
	var foe = c.units.filter(func(x): return x.team == "enemy")[0]
	for d in CombatState.DIRS:
		if c.is_free(u.pos + d):
			foe.pos = u.pos + d
			break
	u.accuracy = 5.0
	foe.hp = 999
	foe.max_hp = 999
	var before: int = foe.wounds["torso"]
	_check(c.use_skill("rend", foe.pos), "rend usable")
	_check(foe.wounds["torso"] == before + 1, "rend always wounds the torso")
	# Sunder ignores armour: compare against the minimum possible damage.
	while c.current_unit() != u:
		if c.needs_input():
			c.wait()
		else:
			c.run_ai_turn()
	foe.armor = 50
	var hp: int = foe.hp
	_check(c.use_skill("sunder", foe.pos), "sunder usable")
	_check(hp - foe.hp >= 10, "sunder ignores armour")


func test_every_terrain_has_a_working_battle() -> void:
	var d := GameData.load_default()
	for terrain in d.combat["terrain_ambushes"]:
		var s := _new_state()
		s.caravan.guards = 3
		var rng := RandomNumberGenerator.new()
		rng.seed = 21
		var c := CombatState.create_ambush(s.data, s.caravan, terrain, 0.4, rng)
		_check(c.map_id == terrain, "%s map used" % terrain)
		_play_out(c)
		_check(c.finished, "%s battle finishes" % terrain)


func test_flee_saves_crew_loses_cargo() -> void:
	var s := _new_state()
	s.caravan.cargo["iron"] = 10
	s.ambushes_enabled = true
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	s.travel("pinewatch")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.0
	while not s.combat.needs_input() or s.combat.current_unit().kind != "leader":
		if s.combat.needs_input():
			s.combat.wait()
		else:
			s.combat.run_ai_turn()
	_check(s.combat.flee(), "leader can flee")
	var r := s.finish_combat()
	_check(not s.game_over, "fleeing is not the end")
	_check(s.caravan.cargo["iron"] == 0, "trade goods are lost")
	_check(s.caravan.rations() > 0, "supplies are kept")
	_check(r["ok"] and s.current_town == "pinewatch", "the trip continues")
	s.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35


func test_no_oxen_hand_pull() -> void:
	var s := _new_state()
	s.caravan.oxen = 0
	_check(s.caravan.capacity() > 0, "the crew can drag a light wagon")
	s.caravan.cargo["iron"] = 0
	_check(s.can_travel("pinewatch")["ok"], "can leave with a light load and no oxen")
	s.caravan.cargo["iron"] = 30
	_check(not s.can_travel("pinewatch")["ok"], "but not with a heavy one")


func test_work_day_pays() -> void:
	var s := _new_state()
	s.caravan.gold = 0
	s.caravan.guards = 0
	_check(s.work_day()["ok"] and s.caravan.gold == int(s.data.rules["caravan"]["work_pay_per_day"]), "a day of work pays")
