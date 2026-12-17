extends SceneTree
## Opens the main scene, plays a few actions and saves screenshots.
## Needs a display (not --headless):
##   godot -s res://tools/screenshots.gd -- <output_dir>
## Untyped on purpose: with -s, autoload names are not known at compile time.

var _out := "user://screenshots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _find(node, script_suffix: String):
	for n in node.find_children("*", "", true, false):
		if n.get_script() != null and n.get_script().resource_path.ends_with(script_suffix):
			return n
	return null


func _run(main) -> void:
	var game = root.get_node("Game")
	await process_frame
	game.new_game()
	game.state.rng.seed = 11
	await _shot("1_market")
	game.state.buy("wool", 20)
	game.state.buy("rations", 10)
	game.state.hire_guard("bow")
	var tabs = main.find_children("*", "TabContainer", true, false)[0]
	tabs.current_tab = 3
	await _shot("2_caravan")
	tabs.current_tab = 1
	var map = _find(main, "map_view.gd")
	map.selected_town = "pinewatch"
	map.town_selected.emit("pinewatch")
	await _shot("3_map")
	# Force an ambush on the way.
	game.data.combat["rules"]["base_ambush_chance_per_day"] = 100.0
	main._on_travel_pressed()
	game.state.ambushes_enabled = false
	game.data.combat["rules"]["base_ambush_chance_per_day"] = 0.35
	var screen = _find(main, "combat_screen.gd")
	if screen == null:
		print("no ambush happened")
		quit(1)
		return
	var c = game.state.combat
	screen.set_process(false)
	await _shot("4_combat_start")
	# Let both sides close in for a while.
	for i in 14:
		if c.finished:
			break
		if c.is_player_turn():
			c.auto_player_turn()
		else:
			c.run_enemy_turn()
	while not c.finished and not c.is_player_turn():
		c.run_enemy_turn()
	if not c.finished:
		var skills = c.unit_skills(c.current_unit())
		for sid in skills:
			if not c.skill_is_instant(sid) and c.skill_block_reason(c.current_unit(), sid) == "":
				screen._select_skill(sid)
				break
	await _shot("5_combat_skill")
	var n := 0
	while not c.finished and n < 3000:
		if c.is_player_turn():
			c.auto_player_turn()
		else:
			c.run_enemy_turn()
		n += 1
	await _shot("6_combat_end")
	screen.battle_closed.emit()
	await _shot("7_after_battle")
	# A road event.
	game.state.events_enabled = true
	game.data.events["rules"]["chance_per_day"] = 100.0
	map.selected_town = "vell_crossing"
	main._on_travel_pressed()
	game.data.events["rules"]["chance_per_day"] = 0.15
	await _shot("8_event")
	main._on_event_choice(0)
	await _shot("9_event_result")
	var layer = main._event_layer
	layer.hide()
	tabs.current_tab = 4
	await _shot("10_contracts")
	quit()


func _shot(shot_name: String) -> void:
	for i in 3:
		await process_frame
	var img = root.get_texture().get_image()
	img.save_png(_out.path_join(shot_name + ".png"))
	print("saved ", shot_name)
