extends Control
## Main screen of the trade prototype. Builds its UI in code:
## a status bar, four tabs (Market, Map, Notebook, Caravan) and a log.

const COL_GOOD := Color(0.92, 0.88, 0.8)
const COL_DIM := Color(0.6, 0.56, 0.5)
const COL_CHEAP := Color(0.55, 0.8, 0.5)
const COL_DEAR := Color(0.9, 0.55, 0.4)

var _status: Label
var _tabs: TabContainer
var _market_grid: GridContainer
var _market_title: Label
var _map: MapView
var _travel_info: Label
var _travel_button: Button
var _notebook_grid: GridContainer
var _caravan_info: Label
var _crew_grid: GridContainer
var _hire_row: HBoxContainer
var _recruit_grid: GridContainer
var _ox_label: Label
var _buy_ox: Button
var _sell_ox: Button
var _cargo_grid: GridContainer
var _combat_screen: CombatScreen
var _contracts_box: VBoxContainer
var _event_layer: Control
var _event_box: VBoxContainer
var _log: RichTextLabel
var _game_over_panel: PanelContainer


func _ready() -> void:
	_build()
	Game.new_run_started.connect(_on_new_run)
	_on_new_run()


func _on_new_run() -> void:
	var s: GameState = Game.state
	s.changed.connect(_refresh)
	s.message_logged.connect(_on_message)
	_log.clear()
	for line in s.log_lines:
		_on_message(line)
	_map.selected_town = ""
	if _combat_screen != null:
		_combat_screen.queue_free()
		_combat_screen = null
	if _event_layer != null:
		_event_layer.hide()
	_refresh()


# --- Building the UI ---------------------------------------------------------

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.07, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 17)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	top.add_child(_status)
	for spec in [["Save", _on_save], ["Load", _on_load], ["New game", func(): Game.new_game()]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		top.add_child(b)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)
	_tabs.add_child(_build_market_tab())
	_tabs.add_child(_build_map_tab())
	_tabs.add_child(_build_notebook_tab())
	_tabs.add_child(_build_caravan_tab())
	_tabs.add_child(_build_contracts_tab())
	_tabs.tab_changed.connect(func(_i): _refresh())

	_log = RichTextLabel.new()
	_log.custom_minimum_size = Vector2(0, 80)
	_log.scroll_following = true
	_log.add_theme_color_override("default_color", COL_DIM)
	root.add_child(_log)

	_build_game_over()
	_build_event_panel()


func _build_market_tab() -> Control:
	var box := VBoxContainer.new()
	box.name = "Market"
	_market_title = Label.new()
	_market_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_market_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_market_grid = GridContainer.new()
	_market_grid.columns = 13
	_market_grid.add_theme_constant_override("h_separation", 10)
	_market_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_market_grid)
	var day_row := HBoxContainer.new()
	box.add_child(day_row)
	var wait := Button.new()
	wait.text = "Wait one day in town"
	wait.pressed.connect(func(): Game.state.wait_day())
	day_row.add_child(wait)
	var work := Button.new()
	work.text = "Work a day for coin (+%d gold)" % int(Game.data.rules["caravan"]["work_pay_per_day"])
	work.tooltip_text = "Odd jobs in town. Slow, but it keeps a broke caravan alive."
	work.pressed.connect(func(): Game.state.work_day())
	day_row.add_child(work)
	return box


func _build_map_tab() -> Control:
	var box := HBoxContainer.new()
	box.name = "Map"
	_map = MapView.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.town_selected.connect(func(_id): _refresh_travel())
	box.add_child(_map)
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(300, 0)
	box.add_child(side)
	_travel_info = Label.new()
	_travel_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_travel_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(_travel_info)
	_travel_button = Button.new()
	_travel_button.text = "Set out"
	_travel_button.pressed.connect(_on_travel_pressed)
	side.add_child(_travel_button)
	return box


func _build_notebook_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Price notebook"
	_notebook_grid = GridContainer.new()
	_notebook_grid.add_theme_constant_override("h_separation", 18)
	scroll.add_child(_notebook_grid)
	return scroll


func _build_caravan_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Caravan"
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	_caravan_info = Label.new()
	box.add_child(_caravan_info)
	var ox_row := HBoxContainer.new()
	box.add_child(ox_row)
	_ox_label = Label.new()
	ox_row.add_child(_ox_label)
	_buy_ox = Button.new()
	_buy_ox.pressed.connect(func(): Game.state.buy_ox())
	ox_row.add_child(_buy_ox)
	_sell_ox = Button.new()
	_sell_ox.pressed.connect(func(): Game.state.sell_ox())
	ox_row.add_child(_sell_ox)
	var crew_title := Label.new()
	crew_title.text = "\nCrew  (wounds heal slowly while fed and watered; medicine cures a fever or heals one wound level)"
	box.add_child(crew_title)
	_crew_grid = GridContainer.new()
	_crew_grid.columns = 9
	_crew_grid.add_theme_constant_override("h_separation", 24)
	box.add_child(_crew_grid)
	_hire_row = HBoxContainer.new()
	box.add_child(_hire_row)
	var ale := Button.new()
	ale.text = "Share a cask of ale (+morale)"
	ale.pressed.connect(func(): Game.state.share_ale())
	_hire_row.add_child(ale)
	var recruit_title := Label.new()
	recruit_title.text = "\nLooking for work in town"
	box.add_child(recruit_title)
	_recruit_grid = GridContainer.new()
	_recruit_grid.columns = 5
	_recruit_grid.add_theme_constant_override("h_separation", 24)
	box.add_child(_recruit_grid)
	var cargo_title := Label.new()
	cargo_title.text = "\nCargo"
	box.add_child(cargo_title)
	_cargo_grid = GridContainer.new()
	_cargo_grid.columns = 3
	_cargo_grid.add_theme_constant_override("h_separation", 24)
	box.add_child(_cargo_grid)
	return scroll


func _build_contracts_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Contracts"
	_contracts_box = VBoxContainer.new()
	_contracts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_contracts_box)
	return scroll


func _refresh_contracts() -> void:
	var s: GameState = Game.state
	_clear(_contracts_box)
	_add_label(_contracts_box, "Your contracts (%d / %d)" % [s.contracts.size(), int(s.data.rules["contracts"]["max_active"])], COL_GOOD)
	if s.contracts.is_empty():
		_add_label(_contracts_box, "None.", COL_DIM)
	for i in s.contracts.size():
		var c: Dictionary = s.contracts[i]
		var row := HBoxContainer.new()
		var left: int = int(c["deadline"]) - s.day
		var l := Label.new()
		l.text = "%s  (%d days left)" % [s.describe_contract(c), left]
		l.add_theme_color_override("font_color", COL_DEAR if left <= 2 else COL_GOOD)
		row.add_child(l)
		if s.can_deliver(c):
			var b := Button.new()
			b.text = "Deliver"
			b.pressed.connect(func(): Game.state.deliver_contract(i))
			row.add_child(b)
		_contracts_box.add_child(row)

	_add_label(_contracts_box, "", COL_DIM)
	if s.journey.is_empty() and not s.game_over:
		_add_label(_contracts_box, "Offered in %s  (your standing here: %s)" % [s.data.town_name(s.current_town), s.reputation_name(s.current_town)], COL_GOOD)
		var offers := s.town_contracts()
		if offers.is_empty():
			_add_label(_contracts_box, "Nothing on offer right now.", COL_DIM)
		for i in offers.size():
			var c: Dictionary = offers[i]
			var row := HBoxContainer.new()
			var l := Label.new()
			l.text = s.describe_contract(c) + ("  [needs reputation %d]" % c["min_rep"] if c["min_rep"] > 0 else "")
			row.add_child(l)
			var b := Button.new()
			b.text = "Accept"
			b.disabled = s.contracts.size() >= int(s.data.rules["contracts"]["max_active"]) or s.get_reputation(s.current_town) < int(c["min_rep"])
			b.pressed.connect(func(): Game.state.accept_contract(i))
			row.add_child(b)
			_contracts_box.add_child(row)

	_add_label(_contracts_box, "", COL_DIM)
	_add_label(_contracts_box, "Reputation (better prices and contracts; earned by contracts and by selling towns what they need)", COL_GOOD)
	for t in s.data.towns:
		var f := s.data.town_faction(t["id"])
		_add_label(_contracts_box, "%s (%s): %s" % [t["name"], s.data.faction_name(f), s.reputation_name(t["id"])], COL_DIM)
	_add_label(_contracts_box, "", COL_DIM)
	_add_label(_contracts_box, "Factions (towns of the same faction share half of any reputation change)", COL_GOOD)
	for fid in s.data.factions:
		_add_label(_contracts_box, "%s: %s" % [s.data.faction_name(fid), s.data.factions[fid]["description"]], COL_DIM)


func _build_game_over() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_game_over_panel = PanelContainer.new()
	_game_over_panel.custom_minimum_size = Vector2(420, 160)
	center.add_child(_game_over_panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_game_over_panel.add_child(box)
	var label := Label.new()
	label.text = "Your journey has ended."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	box.add_child(label)
	var again := Button.new()
	again.text = "Start a new journey"
	again.pressed.connect(func(): Game.new_game())
	box.add_child(again)
	_game_over_panel.hide()


# --- Refreshing --------------------------------------------------------------

func _refresh() -> void:
	var s: GameState = Game.state
	var c := s.caravan
	var food_days := c.rations() / maxi(1, c.daily_rations())
	var water_days := c.water() / maxi(1, c.daily_water())
	_status.text = "Day %d  |  %s  |  Gold %d  |  Load %d / %d kg  |  Food %d (%dd)  |  Water %d (%dd)  |  Oxen %d  |  Guards %d  |  Health %d" % [
		s.day, s.data.town_name(s.current_town), c.gold, roundi(c.load_weight()), roundi(c.capacity()),
		c.rations(), food_days, c.water(), water_days, c.oxen, c.guards, c.leader_health]
	_refresh_market()
	_refresh_travel()
	_map.queue_redraw()
	_refresh_notebook()
	_refresh_caravan()
	_refresh_contracts()
	_game_over_panel.visible = s.game_over


func _refresh_market() -> void:
	var s: GameState = Game.state
	var town: Dictionary = s.data.towns_by_id[s.current_town]
	_market_title.text = "%s market. %s\nYour standing: %s" % [town["name"], town["description"], s.reputation_name(s.current_town)]
	_clear(_market_grid)
	for h in ["Good", "", "kg", "Stock", "Buy", "Sell", "Carried", "", "", "", "", "", ""]:
		_add_label(_market_grid, h, COL_DIM)
	var m := s.market()
	for gid in s.data.market_good_ids():
		var tag := ""
		var tag_col := COL_DIM
		if gid in town.get("produces", []):
			tag = "local"
			tag_col = COL_CHEAP
		elif gid in town.get("consumes", []):
			tag = "in demand"
			tag_col = COL_DEAR
		_add_label(_market_grid, s.data.good_name(gid), COL_GOOD)
		_add_label(_market_grid, tag, tag_col)
		_add_label(_market_grid, str(s.data.good_weight(gid)), COL_DIM)
		_add_label(_market_grid, str(m.available(gid)), COL_DIM)
		_add_label(_market_grid, str(m.buy_price(gid)), COL_GOOD)
		_add_label(_market_grid, str(m.sell_price(gid)), COL_GOOD)
		var carried: int = s.caravan.cargo[gid]
		_add_label(_market_grid, str(carried), COL_GOOD)
		var max_buy := s.max_buyable(gid)
		_add_trade_button("Buy 1", gid, 1, true, max_buy >= 1)
		_add_trade_button("Buy 10", gid, 10, true, max_buy >= 10)
		_add_trade_button("Buy max", gid, max_buy, true, max_buy >= 1)
		_add_trade_button("Sell 1", gid, 1, false, carried >= 1)
		_add_trade_button("Sell 10", gid, 10, false, carried >= 10)
		_add_trade_button("Sell all", gid, carried, false, carried >= 1)


func _add_trade_button(text: String, gid: String, qty: int, buying: bool, enabled: bool) -> void:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled or Game.state.game_over
	if buying:
		b.tooltip_text = "Costs %d gold" % Game.state.market().quote_buy(gid, qty)
		b.pressed.connect(func(): Game.state.buy(gid, qty))
	else:
		b.tooltip_text = "Earns %d gold" % Game.state.market().quote_sell(gid, qty)
		b.pressed.connect(func(): Game.state.sell(gid, qty))
	_market_grid.add_child(b)


func _refresh_travel() -> void:
	var s: GameState = Game.state
	var target := _map.selected_town
	if target == "" or target == s.current_town:
		_travel_info.text = "You are in %s.\n\nClick a town connected by a highlighted road to plan a journey." % s.data.town_name(s.current_town)
		_travel_button.disabled = true
		return
	var town: Dictionary = s.data.towns_by_id[target]
	var check := s.can_travel(target)
	var text := "%s\n%s\n\n" % [town["name"], town["description"]]
	if not check["ok"]:
		text += check["message"]
	else:
		var days := s.travel_days(target)
		var danger := s.data.route_danger(s.current_town, target)
		var terrain := s.data.route_terrain(s.current_town, target)
		var food := days * s.caravan.daily_rations()
		var drink := days * s.caravan.daily_water(terrain)
		var wages := days * s.caravan.daily_wages()
		text += "Journey: %d days\nRoad: %s, danger %s\nRations needed: %d (you have %d)\nWater needed: %d (you have %d)\nWages: %d gold (you have %d)" % [
			days, terrain, _danger_word(danger), food, s.caravan.rations(), drink, s.caravan.water(), wages, s.caravan.gold]
		if drink > s.caravan.water():
			text += "\n\nWarning: not enough water. Thirst kills faster than hunger."
		if food > s.caravan.rations():
			text += "\n\nWarning: not enough food. The crew will starve on the road."
		if wages > s.caravan.gold:
			text += "\n\nWarning: you cannot pay every guard. Unpaid guards will leave."
	text += "\nYour standing there: %s" % s.reputation_name(target)
	for c in s.contracts:
		if c["dest"] == target:
			text += "\nContract due there by day %d." % c["deadline"]
	var seen: Dictionary = s.notebook.get(target, {})
	text += "\n\nPrices: " + ("last seen on day %d (see notebook)." % seen["day"] if not seen.is_empty() else "unknown.")
	_travel_info.text = text
	_travel_button.disabled = not check["ok"]


func _on_travel_pressed() -> void:
	var r := Game.state.travel(_map.selected_town)
	if r["ok"]:
		_handle_journey_result(r)
	else:
		_refresh()


func _refresh_notebook() -> void:
	var s: GameState = Game.state
	var ids := s.data.market_good_ids()
	_clear(_notebook_grid)
	_notebook_grid.columns = 2 + ids.size()
	_add_label(_notebook_grid, "Town", COL_DIM)
	_add_label(_notebook_grid, "Seen", COL_DIM)
	for gid in ids:
		_add_label(_notebook_grid, s.data.good_name(gid), COL_DIM)
	for t in s.data.towns:
		var id: String = t["id"]
		_add_label(_notebook_grid, t["name"], COL_GOOD)
		var entry: Dictionary = s.notebook.get(id, {})
		if entry.is_empty():
			_add_label(_notebook_grid, "never", COL_DIM)
			for gid in ids:
				_add_label(_notebook_grid, "?", COL_DIM)
			continue
		var age: int = s.day - int(entry["day"])
		_add_label(_notebook_grid, "today" if age == 0 else "%d d ago" % age, COL_DIM)
		for gid in ids:
			var p: Dictionary = entry["prices"][gid]
			_add_label(_notebook_grid, "%d / %d" % [p["buy"], p["sell"]], COL_GOOD)
	var note := Label.new()
	note.text = "Buy / sell"
	note.add_theme_color_override("font_color", COL_DIM)
	_notebook_grid.add_child(note)


func _refresh_caravan() -> void:
	var s: GameState = Game.state
	var c := s.caravan
	var rules: Dictionary = s.data.rules["caravan"]
	_caravan_info.text = "Guards: %d / %d  (wage %d gold per day each)\nCrew eats %d rations per day and drinks %d water per day on the road (more on plains, less in forests).\nDaily wages: %d gold.\nWagon: %d / %d kg" % [
		c.guards, int(rules["max_guards"]),
		int(rules["guard_daily_wage"]), c.daily_rations(), c.daily_water(), c.daily_wages(),
		roundi(c.load_weight()), roundi(c.capacity())]
	_clear(_crew_grid)
	var weapons: Dictionary = s.data.combat["weapons"]
	var weapon_ids: Array = weapons.keys()
	for i in c.members.size():
		var m: Dictionary = c.members[i]
		_add_label(_crew_grid, m["name"] + (" (leader)" if m["leader"] else ""), COL_GOOD)
		if m["leader"]:
			_add_label(_crew_grid, "", COL_DIM)
		else:
			var t: Dictionary = c.trait_of(m)
			var tl := Label.new()
			tl.text = t.get("name", "")
			tl.tooltip_text = t.get("description", "")
			tl.mouse_filter = Control.MOUSE_FILTER_STOP
			tl.add_theme_color_override("font_color", COL_DIM)
			_crew_grid.add_child(tl)
		var sick := int(m.get("sick", 0)) > 0
		_add_label(_crew_grid, "Health %d / %d%s" % [m["hp"], m["max_hp"], "  FEVER" if sick else ""], COL_GOOD if m["hp"] > m["max_hp"] / 2 and not sick else COL_DEAR)
		if m["leader"]:
			_add_label(_crew_grid, "", COL_DIM)
		else:
			var morale := int(m.get("morale", 0))
			_add_label(_crew_grid, "Morale %d" % morale, COL_DEAR if morale < int(s.data.combat["morale"]["low"]) else COL_GOOD)
		var wtext := CombatScreen._wound_text(m["wounds"])
		_add_label(_crew_grid, "Wounds: " + wtext if wtext != "" else "No wounds", COL_DEAR if wtext != "" else COL_DIM)
		var treat := Button.new()
		treat.text = "Treat (1 medicine)"
		treat.disabled = (wtext == "" and not sick) or c.cargo.get("medicine", 0) <= 0
		treat.pressed.connect(func(): Game.state.treat(i))
		_crew_grid.add_child(treat)
		var pick := OptionButton.new()
		for wid in weapon_ids:
			pick.add_item(weapons[wid]["name"])
		pick.selected = weapon_ids.find(m["weapon"])
		pick.item_selected.connect(func(idx): Game.state.set_weapon(i, weapon_ids[idx]))
		_crew_grid.add_child(pick)
		if m["leader"]:
			_add_label(_crew_grid, "", COL_DIM)
			_add_label(_crew_grid, "", COL_DIM)
		else:
			var order_pick := OptionButton.new()
			var order_ids: Array = CombatState.ORDERS.keys()
			for oid in order_ids:
				order_pick.add_item(CombatState.ORDERS[oid])
			order_pick.selected = order_ids.find(m.get("order", "attack"))
			order_pick.tooltip_text = "What this guard does in Leader mode"
			order_pick.item_selected.connect(func(idx): Game.state.set_order(i, order_ids[idx]))
			_crew_grid.add_child(order_pick)
			var dismiss := Button.new()
			dismiss.text = "Dismiss"
			dismiss.pressed.connect(func(): Game.state.dismiss_guard(i))
			_crew_grid.add_child(dismiss)
	var ox_price := int(rules["ox_price"])
	_ox_label.text = "Oxen: %d / %d (each pulls %d kg)   " % [c.oxen, int(rules["max_oxen"]), int(rules["capacity_per_ox"])]
	_buy_ox.text = "Buy ox (%d gold)" % ox_price
	_buy_ox.disabled = c.oxen >= int(rules["max_oxen"]) or c.gold < ox_price or s.game_over
	_sell_ox.text = "Sell ox (%d gold)" % (ox_price / 2)
	_sell_ox.disabled = c.oxen <= 0 or s.game_over
	_hire_row.get_child(0).disabled = c.cargo.get("ale", 0) <= 0 or s.last_ale_day == s.day or c.guards == 0 or s.game_over
	_clear(_recruit_grid)
	if s.journey.is_empty() and not s.game_over:
		var list := s.town_recruits()
		for idx in list.size():
			var g: Dictionary = list[idx]
			var t: Dictionary = s.data.combat["traits"][g["trait"]]
			_add_label(_recruit_grid, g["name"], COL_GOOD)
			var tl := Label.new()
			tl.text = "%s: %s" % [t["name"], t["description"]]
			tl.add_theme_color_override("font_color", COL_DIM)
			_recruit_grid.add_child(tl)
			_add_label(_recruit_grid, s.data.combat["weapons"][g["weapon"]]["name"], COL_GOOD)
			_add_label(_recruit_grid, "%d gold" % g["cost"], COL_GOOD)
			var hire := Button.new()
			hire.text = "Hire"
			hire.disabled = c.guards >= int(rules["max_guards"]) or c.gold < int(g["cost"])
			hire.pressed.connect(func(): Game.state.hire_recruit(idx))
			_recruit_grid.add_child(hire)
	_clear(_cargo_grid)
	for gid in s.data.market_good_ids():
		var n: int = c.cargo[gid]
		if n <= 0:
			continue
		_add_label(_cargo_grid, s.data.good_name(gid), COL_GOOD)
		_add_label(_cargo_grid, "x%d" % n, COL_GOOD)
		_add_label(_cargo_grid, "%d kg" % roundi(n * s.data.good_weight(gid)), COL_DIM)


# --- Battles -------------------------------------------------------------------

func _on_save() -> void:
	if Game.save_game():
		Game.state.message_logged.emit("Game saved.")
	else:
		Game.state.message_logged.emit("You can only save in town.")


func _on_load() -> void:
	if not Game.load_game():
		Game.state.message_logged.emit("There is no saved game.")


func _handle_journey_result(r: Dictionary) -> void:
	if r.get("event", false) and not Game.state.pending_event.is_empty():
		_show_event()
	elif r.get("ambush", false) and Game.state.combat != null:
		_open_combat()
	else:
		_map.selected_town = ""
		_tabs.current_tab = 0
		if Game.state.can_save() and not Game.state.game_over:
			Game.save_game()   # autosave on arrival
		_refresh()


# --- Road events -----------------------------------------------------------------

func _build_event_panel() -> void:
	_event_layer = ColorRect.new()
	_event_layer.color = Color(0, 0, 0, 0.6)
	_event_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_event_layer)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_event_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.11, 0.10)
	style.border_color = Color(0.55, 0.45, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)
	_event_box = VBoxContainer.new()
	_event_box.add_theme_constant_override("separation", 10)
	margin.add_child(_event_box)
	_event_layer.hide()


func _show_event() -> void:
	var s: GameState = Game.state
	var e: Dictionary = s.pending_event
	_clear(_event_box)
	var title := Label.new()
	title.text = e["title"]
	title.add_theme_font_size_override("font_size", 22)
	_event_box.add_child(title)
	var body := Label.new()
	body.text = e["text"]
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(580, 0)
	_event_box.add_child(body)
	for i in e["choices"].size():
		var b := Button.new()
		var block := s.choice_block_reason(i)
		b.text = e["choices"][i]["text"] + ("" if block == "" else "  (%s)" % block)
		b.disabled = block != ""
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_on_event_choice.bind(i))
		_event_box.add_child(b)
	_event_layer.show()


func _on_event_choice(index: int) -> void:
	var r := Game.state.resolve_event(index)
	_clear(_event_box)
	var body := Label.new()
	body.text = r.get("event_text", "")
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(580, 0)
	_event_box.add_child(body)
	var cont := Button.new()
	cont.text = "Continue"
	cont.pressed.connect(func():
		_event_layer.hide()
		_handle_journey_result(r))
	_event_box.add_child(cont)


func _open_combat() -> void:
	_combat_screen = CombatScreen.new()
	add_child(_combat_screen)
	_combat_screen.setup(Game.state.combat)
	_combat_screen.battle_closed.connect(_on_battle_closed)


func _on_battle_closed() -> void:
	_combat_screen.queue_free()
	_combat_screen = null
	_handle_journey_result(Game.state.finish_combat())


func _danger_word(d: float) -> String:
	if d < 0.2:
		return "low"
	if d < 0.35:
		return "moderate"
	if d < 0.45:
		return "high"
	return "deadly"


func _on_message(text: String) -> void:
	_log.append_text(text + "\n")


# --- Helpers -----------------------------------------------------------------

func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _add_label(parent: Node, text: String, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
