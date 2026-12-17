extends SceneTree
## Auto-plays many ambushes to check combat balance.
##   godot --headless -s res://tools/combat_sim.gd
## The player side uses CombatState.auto_player_turn() (no skills), so real
## players should do better than these numbers.

const FIGHTS := 40


func _init() -> void:
	var data := GameData.load_default()
	print("ambush    guards  danger  win%  enemies  crew hp lost  guards lost  oxen lost  wounds")
	for ambush_id in data.combat["ambushes"]:
		for guards in [0, 1, 3]:
			for danger in [0.15, 0.5]:
				var wins := 0
				var hp_lost := 0
				var dead := 0
				var oxen := 0
				var wounds := 0
				var enemy_total := 0
				for i in FIGHTS:
					var rng := RandomNumberGenerator.new()
					rng.seed = i * 977 + guards * 31
					var caravan := Caravan.new(data)
					caravan.oxen = 2
					caravan.cargo["medicine"] = 20
					caravan.gold = 300
					for g in guards:
						caravan.add_guard(["spear", "bow", "sword"][g % 3])
					var hp_before := 0
					for m in caravan.members:
						hp_before += m["hp"]
					var enemies := CombatState.roll_enemies(data, danger, rng, ambush_id)
					enemy_total += enemies.size()
					var c := CombatState.new(data, caravan, enemies, rng, "road")
					var n := 0
					while not c.finished and n < 3000:
						if c.is_player_turn():
							c.auto_player_turn()
						else:
							c.run_enemy_turn()
						n += 1
					if c.victory:
						wins += 1
					oxen += c.oxen_lost
					var hp_after := 0
					for u in c.units:
						if u.team == "player":
							hp_after += u.hp
							for part in u.wounds:
								wounds += u.wounds[part]
							if u.hp <= 0 and u.kind == "guard":
								dead += 1
					hp_lost += hp_before - hp_after
				print("%-8s  %6d  %6.2f  %4d  %7.1f  %12.1f  %11.2f  %9.2f  %6.2f" % [ambush_id, guards, danger,
					100 * wins / FIGHTS, float(enemy_total) / FIGHTS, float(hp_lost) / FIGHTS,
					float(dead) / FIGHTS, float(oxen) / FIGHTS, float(wounds) / FIGHTS])
	quit()
