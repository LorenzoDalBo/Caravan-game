extends SceneTree
## Opens the main scene, plays a few actions and saves screenshots of each tab.
## Needs a display (not --headless):
##   godot -s res://tools/screenshots.gd -- <output_dir>

var _out := "user://screenshots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _run(main: Control) -> void:
	var game: Node = root.get_node("Game")
	await _shot("1_market")
	game.state.buy("wool", 20)
	game.state.buy("grain", 15)
	game.state.buy("rations", 10)
	var tabs: TabContainer = main.find_children("*", "TabContainer", true, false)[0]
	tabs.current_tab = 1
	var map = main.find_children("*", "Control", true, false).filter(func(n): return n.get_script() != null and n.get_script().resource_path.ends_with("map_view.gd"))[0]
	map.selected_town = "pinewatch"
	map.town_selected.emit("pinewatch")
	await _shot("2_map")
	game.state.travel("pinewatch")
	tabs.current_tab = 0
	await _shot("3_arrived_market")
	game.state.sell("wool", 20)
	tabs.current_tab = 2
	await _shot("4_notebook")
	tabs.current_tab = 3
	await _shot("5_caravan")
	quit()


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png(_out.path_join(name + ".png"))
	print("saved ", name)
