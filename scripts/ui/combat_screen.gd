class_name CombatScreen
extends Control
## Battle screen: the grid on the left, the active unit and its skills on the
## right, the battle log below. Built in code; drives a CombatState.
##
## Controls: left click a highlighted enemy to attack, a free tile to step
## toward it; 1 to 4 pick a skill (then click a target); Space waits;
## right click or Esc cancels a skill.

signal battle_closed

const CELL := 40
const TERRAIN_COLORS := {
	".": Color(0.20, 0.24, 0.15),
	"=": Color(0.33, 0.28, 0.20),
	"#": Color(0.42, 0.42, 0.44),
	"T": Color(0.10, 0.22, 0.12),
	"W": Color(0.45, 0.30, 0.16),
	"+": Color(0.24, 0.22, 0.20),
	"O": Color(0.55, 0.45, 0.35),
}
const GROUND_BY_MAP := {
	"forest": Color(0.16, 0.22, 0.13),
	"plain": Color(0.30, 0.30, 0.17),
	"ash": Color(0.26, 0.25, 0.23),
}
const ENEMY_DELAY := 0.25

var combat: CombatState
var _grid: Control
var _unit_info: Label
var _hover_label: Label
var _skill_box: VBoxContainer
var _log: RichTextLabel
var _result_box: VBoxContainer
var _result_label: Label
var _pending_skill: String = ""
var _hover := CombatState.NO_TILE
var _enemy_timer := 0.0


func setup(p_combat: CombatState) -> void:
	combat = p_combat
	combat.logged.connect(_on_logged)
	combat.changed.connect(_refresh)
	for line in combat.log_lines:
		_on_logged(line)
	_refresh()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.05)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var root := VBoxContainer.new()
	margin.add_child(root)
	var top := HBoxContainer.new()
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.add_theme_constant_override("separation", 14)
	root.add_child(top)

	_grid = Control.new()
	_grid.custom_minimum_size = Vector2(16 * CELL, 12 * CELL)
	_grid.mouse_filter = Control.MOUSE_FILTER_STOP
	_grid.draw.connect(_draw_grid)
	_grid.gui_input.connect(_on_grid_input)
	_grid.mouse_exited.connect(func(): _hover = CombatState.NO_TILE; _grid.queue_redraw())
	top.add_child(_grid)

	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(side)
	_unit_info = Label.new()
	_unit_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_unit_info)
	_skill_box = VBoxContainer.new()
	side.add_child(_skill_box)
	_hover_label = Label.new()
	_hover_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_hover_label)

	_result_box = VBoxContainer.new()
	_result_label = Label.new()
	_result_label.add_theme_font_size_override("font_size", 20)
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_box.add_child(_result_label)
	var close := Button.new()
	close.text = "Continue"
	close.pressed.connect(func(): battle_closed.emit())
	_result_box.add_child(close)
	_result_box.hide()
	side.add_child(_result_box)

	_log = RichTextLabel.new()
	_log.custom_minimum_size = Vector2(0, 150)
	_log.scroll_following = true
	_log.add_theme_color_override("default_color", Color(0.7, 0.66, 0.6))
	root.add_child(_log)


func _process(delta: float) -> void:
	if combat == null or combat.finished or combat.needs_input():
		return
	_enemy_timer += delta
	if _enemy_timer >= ENEMY_DELAY:
		_enemy_timer = 0.0
		combat.run_ai_turn()


func _unhandled_input(event: InputEvent) -> void:
	if combat == null or combat.finished:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		_toggle_mode()
		accept_event()
		return
	if not combat.needs_input():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			_pending_skill = ""
			combat.wait()
			accept_event()
		elif event.keycode == KEY_ESCAPE:
			_pending_skill = ""
			_refresh()
			accept_event()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_4:
			var skills := combat.unit_skills(combat.current_unit())
			var i: int = event.keycode - KEY_1
			if i < skills.size():
				_select_skill(skills[i])
			accept_event()


func _toggle_mode() -> void:
	combat.set_control_mode("leader" if combat.control_mode == "commander" else "commander")
	_pending_skill = ""
	_refresh()


func _select_skill(skill_id: String) -> void:
	var u := combat.current_unit()
	if combat.skill_block_reason(u, skill_id) != "":
		return
	if combat.skill_is_instant(skill_id):
		_pending_skill = ""
		combat.use_skill(skill_id)
		return
	_pending_skill = "" if _pending_skill == skill_id else skill_id
	_refresh()


# --- Grid --------------------------------------------------------------------

func _tile_at(pos: Vector2) -> Vector2i:
	var p := Vector2i(floori(pos.x / CELL), floori(pos.y / CELL))
	return p if combat.in_bounds(p) else CombatState.NO_TILE


func _on_grid_input(event: InputEvent) -> void:
	if combat == null:
		return
	if event is InputEventMouseMotion:
		var t := _tile_at(event.position)
		if t != _hover:
			_hover = t
			_hover_label.text = _hover_text()
			_grid.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if not combat.needs_input():
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_pending_skill = ""
			_refresh()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		var t := _tile_at(event.position)
		if t == CombatState.NO_TILE:
			return
		var u := combat.current_unit()
		if _pending_skill != "":
			if t in combat.skill_targets(u, _pending_skill):
				var sid := _pending_skill
				_pending_skill = ""
				combat.use_skill(sid, t)
			return
		if t in combat.attack_targets(u):
			combat.attack(t)
		elif t != u.pos:
			combat.step_toward(t)


func _draw_grid() -> void:
	if combat == null:
		return
	var font := get_theme_default_font()
	for y in combat.height:
		for x in combat.width:
			var p := Vector2i(x, y)
			var r := Rect2(Vector2(x, y) * CELL, Vector2(CELL, CELL))
			var ground: Color = TERRAIN_COLORS.get(combat.terrain(p), Color.BLACK)
			if combat.terrain(p) == ".":
				ground = GROUND_BY_MAP.get(combat.map_id, ground)
			_grid.draw_rect(r, ground)
			_grid.draw_rect(r, Color(0, 0, 0, 0.25), false, 1.0)
			match combat.terrain(p):
				"T":
					_grid.draw_circle(r.get_center(), CELL * 0.35, Color(0.13, 0.32, 0.15))
				"#":
					_grid.draw_rect(r.grow(-6), Color(0.55, 0.55, 0.57))
				"+":
					_grid.draw_line(r.get_center() + Vector2(0, 14), r.get_center() - Vector2(0, 14), Color(0.12, 0.1, 0.09), 4)
					_grid.draw_line(r.get_center() - Vector2(0, 4), r.get_center() + Vector2(10, -12), Color(0.12, 0.1, 0.09), 3)

	# Highlights for the active player unit.
	if combat.needs_input():
		var u := combat.current_unit()
		if _pending_skill != "":
			for t in combat.skill_targets(u, _pending_skill):
				_grid.draw_rect(Rect2(Vector2(t) * CELL, Vector2(CELL, CELL)).grow(-2), Color(0.9, 0.7, 0.2, 0.35))
		else:
			for t in combat.move_targets(u):
				_grid.draw_rect(Rect2(Vector2(t) * CELL, Vector2(CELL, CELL)).grow(-2), Color(1, 1, 1, 0.10))
			for t in combat.attack_targets(u):
				_grid.draw_rect(Rect2(Vector2(t) * CELL, Vector2(CELL, CELL)).grow(-1), Color(0.9, 0.2, 0.15, 0.45))

	for u in combat.units:
		if not u.on_field():
			if u.hp <= 0:
				var dr := Rect2(Vector2(u.pos) * CELL, Vector2(CELL, CELL))
				_grid.draw_line(dr.position + Vector2(10, 10), dr.end - Vector2(10, 10), Color(0.4, 0.1, 0.1), 3)
				_grid.draw_line(dr.position + Vector2(CELL - 10, 10), dr.position + Vector2(10, CELL - 10), Color(0.4, 0.1, 0.1), 3)
			continue
		var c := (Vector2(u.pos) + Vector2(0.5, 0.5)) * CELL
		if u == combat.current_unit():
			_grid.draw_arc(c, CELL * 0.47, 0, TAU, 32, Color(1, 1, 1), 2.0)
		_grid.draw_circle(c, CELL * 0.36, u.color)
		_grid.draw_string(font, c + Vector2(-CELL * 0.4, 6), _unit_letter(u), HORIZONTAL_ALIGNMENT_CENTER, CELL * 0.8, 16, Color(0.05, 0.05, 0.05))
		var frac := float(u.hp) / u.max_hp
		var bar := Rect2(Vector2(u.pos) * CELL + Vector2(4, CELL - 6), Vector2(CELL - 8, 4))
		_grid.draw_rect(bar, Color(0.2, 0, 0))
		var bar_col := Color(0.9, 0.3, 0.2)
		if u.team == "player":
			bar_col = Color(0.3, 0.85, 0.3)
		elif u.team == "neutral":
			bar_col = Color(0.85, 0.75, 0.3)
		_grid.draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), bar_col)
		if u.rooted > 0:
			_grid.draw_rect(Rect2(Vector2(u.pos) * CELL, Vector2(CELL, CELL)).grow(-3), Color(0.6, 0.5, 0.9), false, 2.0)
		if not u.stolen.is_empty():
			_grid.draw_circle(c + Vector2(12, -12), 5, Color(1, 0.85, 0.2))

	if _hover != CombatState.NO_TILE:
		_grid.draw_rect(Rect2(Vector2(_hover) * CELL, Vector2(CELL, CELL)), Color(1, 1, 1, 0.5), false, 2.0)


func _unit_letter(u) -> String:
	if u.team == "player":
		return "L" if u.kind == "leader" else u.weapon.substr(0, 1).to_upper()
	if u.kind == "ox":
		return "ox"
	return {"bandit": "b", "bandit_archer": "a", "cutpurse": "c", "wolf": "w", "deserter": "d", "deserter_crossbow": "x", "boar": "B"}.get(u.kind, "?")


# --- Side panel --------------------------------------------------------------

func _refresh() -> void:
	if combat == null:
		return
	_grid.queue_redraw()
	for child in _skill_box.get_children():
		_skill_box.remove_child(child)
		child.queue_free()

	var mode_name := "Commander (you control everyone)" if combat.control_mode == "commander" else "Leader (guards follow orders)"
	var lines: Array[String] = ["Round %d   |   Mode: %s   [Tab to switch]" % [combat.round_number, mode_name]]
	var u := combat.current_unit()
	if combat.finished:
		lines.append("")
	elif combat.needs_input():
		var weapon: Dictionary = combat.data.combat["weapons"][u.weapon]
		var trait_name: String = combat.data.combat["traits"].get(u.trait_id, {}).get("name", "")
		lines.append("Your turn: %s (%s%s)" % [u.name, weapon["name"], (", " + trait_name) if u.kind == "guard" else ""])
		lines.append("Health %d / %d   Energy %d / %d" % [u.hp, u.max_hp, u.energy, u.max_energy])
		if u.rooted > 0:
			lines.append("Pinned: cannot move (%d)" % u.rooted)
		if u.guard_turns > 0:
			lines.append("On guard (%d)" % u.guard_turns)
		var w := _wound_text(u.wounds)
		if w != "":
			lines.append("Wounds: " + w)
		if u.sick:
			lines.append("Feverish: less accurate, less energy")
		lines.append("")
		lines.append("Click a red enemy to attack, a tile to step. Space: wait.")
	else:
		lines.append("%s is acting..." % u.name)
	_hover_label.text = _hover_text()
	_unit_info.text = "\n".join(lines)

	if not combat.finished:
		var mode_button := Button.new()
		mode_button.text = "Switch to %s mode (Tab)" % ("Leader" if combat.control_mode == "commander" else "Commander")
		mode_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		mode_button.pressed.connect(_toggle_mode)
		_skill_box.add_child(mode_button)
	if combat.needs_input():
		var skills := combat.unit_skills(u)
		for i in skills.size():
			var sid: String = skills[i]
			var s := combat.skill(sid)
			var b := Button.new()
			var block := combat.skill_block_reason(u, sid)
			b.text = "%d. %s  (%d energy%s)" % [i + 1, s["name"], int(s["energy"]), "" if block == "" else ", " + block]
			b.tooltip_text = s["description"]
			b.disabled = block != ""
			b.toggle_mode = true
			b.button_pressed = _pending_skill == sid
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(_select_skill.bind(sid))
			_skill_box.add_child(b)
		var w := Button.new()
		w.text = "Wait (Space)"
		w.alignment = HORIZONTAL_ALIGNMENT_LEFT
		w.pressed.connect(func(): _pending_skill = ""; combat.wait())
		_skill_box.add_child(w)
		if u.kind == "leader":
			var flee := Button.new()
			flee.text = "Abandon the cargo and flee"
			flee.tooltip_text = "Ends the battle. Everyone gets away; all trade goods and contract crates are lost."
			flee.alignment = HORIZONTAL_ALIGNMENT_LEFT
			flee.pressed.connect(func(): combat.flee())
			_skill_box.add_child(flee)
			_add_order_rows()

	if combat.finished:
		if combat.victory:
			_result_label.text = "Victory! %d gold found." % combat.gold_reward
		elif combat.fled:
			_result_label.text = "You got away. The cargo did not."
		else:
			_result_label.text = "Defeat. Your leader has fallen."
		_result_box.show()


## Leader's turn: one dropdown per guard. Changing an order uses the leader's turn.
func _add_order_rows() -> void:
	var guards := combat.units.filter(func(x): return x.team == "player" and x.kind == "guard" and x.alive())
	if guards.is_empty():
		return
	var title := Label.new()
	title.text = "\nOrders (changing one uses your turn):"
	_skill_box.add_child(title)
	var ids: Array = CombatState.ORDERS.keys()
	for g in guards:
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = g.name
		name_label.custom_minimum_size = Vector2(90, 0)
		row.add_child(name_label)
		var pick := OptionButton.new()
		for oid in ids:
			pick.add_item(CombatState.ORDERS[oid])
		pick.selected = ids.find(g.order)
		var gid: int = g.id
		pick.item_selected.connect(func(idx): combat.give_order(gid, ids[idx]))
		row.add_child(pick)
		_skill_box.add_child(row)


func _hover_text() -> String:
	if _hover == CombatState.NO_TILE:
		return ""
	var o = combat.unit_at(_hover)
	if o == null:
		return ""
	var text := "\n%s: %d / %d health" % [o.name, o.hp, o.max_hp]
	if combat.is_player_turn() and o.team == "enemy":
		text += ", %d%% to hit" % roundi(100 * combat.hit_chance(combat.current_unit(), o))
	if not o.stolen.is_empty():
		text += " (carrying stolen goods)"
	var w := _wound_text(o.wounds)
	if w != "":
		text += "\nWounds: " + w
	return text


static func _wound_text(wounds: Dictionary) -> String:
	var parts: Array[String] = []
	for part in wounds:
		if wounds[part] > 0:
			parts.append("%s %d" % [part, wounds[part]])
	return ", ".join(parts)


func _on_logged(text: String) -> void:
	_log.append_text(text + "\n")
