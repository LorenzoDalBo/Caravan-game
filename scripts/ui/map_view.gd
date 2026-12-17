class_name MapView
extends Control
## Draws the world map (towns and roads) and lets the player pick a town.

signal town_selected(town_id: String)

const TOWN_RADIUS := 14.0
const MAP_SIZE := Vector2(820, 600)   ## Size of the coordinate space used in towns.json.

var selected_town: String = ""
var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	custom_minimum_size = Vector2(500, 380)
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func _to_screen(p: Array) -> Vector2:
	var s: float = minf(size.x / MAP_SIZE.x, size.y / MAP_SIZE.y)
	var offset := (size - MAP_SIZE * s) / 2.0
	return offset + Vector2(p[0], p[1]) * s


func _draw() -> void:
	var state: GameState = Game.state
	var data := state.data
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.11, 0.10, 0.09))
	var neighbours := data.neighbours(state.current_town)

	for r in data.routes:
		var a := _to_screen(data.towns_by_id[r["from"]]["map_position"])
		var b := _to_screen(data.towns_by_id[r["to"]]["map_position"])
		var from_here: bool = r["from"] == state.current_town or r["to"] == state.current_town
		var col := Color(0.85, 0.7, 0.4) if from_here else Color(0.4, 0.36, 0.3)
		draw_line(a, b, col, 3.0 if from_here else 2.0)
		var mid := (a + b) / 2.0
		draw_string(_font, mid + Vector2(-24, -4), "%dd %s" % [int(r["days"]), r.get("terrain", "road")], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)

	for t in data.towns:
		var id: String = t["id"]
		var p := _to_screen(t["map_position"])
		var fill := Color(0.35, 0.32, 0.28)
		if id == state.current_town:
			fill = Color(0.85, 0.65, 0.2)
		elif neighbours.has(id):
			fill = Color(0.55, 0.5, 0.42)
		draw_circle(p, TOWN_RADIUS, fill)
		if id == selected_town:
			draw_arc(p, TOWN_RADIUS + 5, 0, TAU, 32, Color(0.95, 0.9, 0.8), 2.0)
		draw_string(_font, p + Vector2(-70, TOWN_RADIUS + 18), t["name"], HORIZONTAL_ALIGNMENT_CENTER, 140, 15, Color(0.92, 0.88, 0.8))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for t in Game.state.data.towns:
			if _to_screen(t["map_position"]).distance_to(event.position) <= TOWN_RADIUS + 6:
				selected_town = t["id"]
				town_selected.emit(selected_town)
				queue_redraw()
				return
