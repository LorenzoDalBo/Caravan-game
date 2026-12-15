extends SceneTree
## Auto-plays many ambushes to check combat balance.
##   godot --headless -s res://tools/combat_sim.gd
## The player side uses CombatState.auto_player_turn() (no skills), so real
## players should do better than these numbers.

const FIGHTS := 60


func _init() -> void:
	var data := GameData.load_default()
	print("guards  danger  win%  avg enemies  avg crew hp lost  avg guards lost")
	for guards in [0, 1, 2, 3]:
		for danger in [0.15, 0.35, 0.5]:
			var wins := 0
			var hp_lost := 0
			var dead := 0
			var enemy_total := 0
			for i in FIGHTS:
				var rng := RandomNumberGenerator.new()
				rng.seed = i * 977 + guards * 31
				var caravan := Caravan.new(data)
				caravan.cargo["medicine"] = 20
				caravan.gold = 300
				for g in guards:
					caravan.add_guard(["spear", "bow", "sword"][g % 3])
				var hp_before := 0
				for m in caravan.members:
					hp_before += m["hp"]
				var enemies := CombatState.roll_enemies(data, danger, rng)
				enemy_total += enemies.size()
				var c := CombatState.new(data, caravan, enemies, rng)
				var n := 0
				while not c.finished and n < 3000:
					if c.is_player_turn():
						c.auto_player_turn()
					else:
						c.run_enemy_turn()
					n += 1
				if c.victory:
					wins += 1
				var hp_after := 0
				for u in c.units:
					if u.team == "player":
						hp_after += u.hp
						if u.hp <= 0 and u.kind == "guard":
							dead += 1
				hp_lost += hp_before - hp_after
			print("%6d  %6.2f  %4d  %11.1f  %16.1f  %15.2f" % [guards, danger, 100 * wins / FIGHTS,
				float(enemy_total) / FIGHTS, float(hp_lost) / FIGHTS, float(dead) / FIGHTS])
	quit()
