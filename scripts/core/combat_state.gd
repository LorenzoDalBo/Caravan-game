class_name CombatState
extends RefCounted
## A tactical battle on a square grid. Pure logic, no nodes.
##
## Turn structure: every living unit acts once per round, in initiative order.
## Each action (one step, an attack, a skill, waiting) ends that unit's turn,
## so the world only moves when someone acts.
##
## Two control modes, switchable at any time:
## - "commander": the player picks every crew member's action.
## - "leader": the player only controls the leader; guards follow their orders.
## The UI calls the player actions (step_toward, attack, use_skill, wait) while
## needs_input() is true, and run_ai_turn() while it is false.

signal logged(text: String)
signal changed

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
const NO_TILE := Vector2i(-1, -1)
const BLOCKING := ["#", "T", "W", "+"]   ## Terrain that stops movement and arrows.
const WOUND_PARTS := ["head", "torso", "arms", "legs"]
const ORDERS := {
	"attack": "Attack nearest",
	"follow": "Follow the leader",
	"protect": "Protect the cargo",
	"distance": "Keep distance",
	"retreat": "Retreat if wounded",
}


class Unit:
	extends RefCounted
	var id: int
	var team: String            ## "player", "enemy" or "neutral" (oxen)
	var name: String
	var kind: String            ## enemy type id, or "leader" / "guard"
	var weapon: String = ""     ## weapon id for crew, "" for enemies
	var pos: Vector2i
	var hp: int
	var max_hp: int
	var energy: int = 0
	var max_energy: int = 0
	var accuracy: float
	var dodge: float
	var armor: int
	var initiative: int
	var damage: Array = [1, 1]
	var attack_range: int = 1
	var ai: String = ""
	var color: Color = Color.WHITE
	var cooldowns: Dictionary = {}   ## skill id -> turns left
	var rooted: int = 0
	var guard_turns: int = 0
	var guard_defense: float = 0.0
	var member_index: int = -1       ## index in Caravan.members for crew
	var stolen: Dictionary = {}      ## good id (or "gold") -> amount, for looters
	var escaped: bool = false
	var wounds: Dictionary = {"head": 0, "torso": 0, "arms": 0, "legs": 0}
	var base_accuracy: float
	var base_dodge: float
	var base_max_energy: int = 0
	var flee_below: float = 0.0
	var order: String = "attack"
	var trait_id: String = "steady"
	var morale: int = 100
	var damage_bonus: int = 0
	var panicking: bool = false
	var sick: bool = false

	func alive() -> bool:
		return hp > 0 and not escaped

	func on_field() -> bool:
		return alive()


var data: GameData
var caravan: Caravan
var rng: RandomNumberGenerator
var width: int
var height: int
var tiles: Array[String] = []          ## rows of terrain characters
var units: Array[Unit] = []
var order: Array[Unit] = []
var turn_index: int = 0
var round_number: int = 1
var finished: bool = false
var victory: bool = false
var fled: bool = false
var log_lines: Array[String] = []
var gold_reward: int = 0
var oxen_lost: int = 0
var map_id: String
var control_mode: String = "commander"
var _rules: Dictionary
var _wound_rules: Dictionary
var _next_id: int = 1


func _init(p_data: GameData, p_caravan: Caravan, enemy_types: Array, p_rng: RandomNumberGenerator,
		p_map_id: String = "road", intro: String = "", flip: bool = false) -> void:
	data = p_data
	caravan = p_caravan
	rng = p_rng
	map_id = p_map_id
	_rules = data.combat["rules"]
	_wound_rules = data.combat["wounds"]
	var rows: Array = data.combat["maps"][map_id]
	height = rows.size()
	width = String(rows[0]).length()
	var player_spawns: Array[Vector2i] = []
	var enemy_spawns: Array[Vector2i] = []
	var ox_spawns: Array[Vector2i] = []
	for y in height:
		var row: String = rows[y]
		if flip:
			row = row.reverse()
		var clean := ""
		for x in width:
			var c := row[x]
			if c == "P":
				player_spawns.append(Vector2i(x, y))
				c = "."
			elif c == "E":
				enemy_spawns.append(Vector2i(x, y))
				c = "."
			elif c == "O":
				ox_spawns.append(Vector2i(x, y))
				c = "="
			clean += c
		tiles.append(clean)

	for i in caravan.members.size():
		if i >= player_spawns.size():
			break
		_add_crew_unit(i, player_spawns[i])
	for i in mini(caravan.oxen, ox_spawns.size()):
		_add_ox_unit(ox_spawns[i])

	_shuffle(enemy_spawns)
	for i in enemy_types.size():
		if i >= enemy_spawns.size():
			break
		_add_enemy_unit(enemy_types[i], enemy_spawns[i])

	_build_order()
	_log(intro if intro != "" else "Ambush! %d enemies close in on the caravan." % enemy_types.size())
	_start_turn()


## Sets up a random ambush for a road: picks the ambush type from the terrain,
## the enemies from the type and the road's danger, and maybe mirrors the map.
static func create_ambush(p_data: GameData, p_caravan: Caravan, terrain: String, danger: float,
		p_rng: RandomNumberGenerator) -> CombatState:
	var ambush_id: String = _weighted_pick(p_data.combat["terrain_ambushes"][terrain], p_rng)
	var enemies := roll_enemies(p_data, danger, p_rng, ambush_id)
	var intro: String = p_data.combat["ambushes"][ambush_id]["intro"]
	return CombatState.new(p_data, p_caravan, enemies, p_rng, terrain, intro, p_rng.randf() < 0.5)


## Picks enemy types for an ambush of the given type on a road with the given danger.
static func roll_enemies(p_data: GameData, danger: float, p_rng: RandomNumberGenerator, ambush_id: String = "bandits") -> Array:
	var a: Dictionary = p_data.combat["ambushes"][ambush_id]
	var lo := int(a["min"])
	var hi := int(a["max"])
	var count := clampi(lo + roundi(danger * (hi - lo)) + p_rng.randi_range(-1, 1), lo, hi)
	var result := []
	for i in count:
		result.append(_weighted_pick(a["weights"], p_rng))
	return result


static func _weighted_pick(weights: Dictionary, p_rng: RandomNumberGenerator) -> String:
	var total := 0
	for k in weights:
		total += int(weights[k])
	var roll := p_rng.randi_range(1, total)
	for k in weights:
		roll -= int(weights[k])
		if roll <= 0:
			return k
	return weights.keys()[0]


# --- Setup -------------------------------------------------------------------

func _add_crew_unit(member_index: int, pos: Vector2i) -> void:
	var m: Dictionary = caravan.members[member_index]
	var crew: Dictionary = data.combat["crew"]
	var stats: Dictionary = crew["leader"] if m["leader"] else crew["guard"]
	var weapon: Dictionary = data.combat["weapons"][m["weapon"]]
	var u := Unit.new()
	u.id = _next_id
	_next_id += 1
	u.team = "player"
	u.name = m["name"]
	u.kind = "leader" if m["leader"] else "guard"
	u.weapon = m["weapon"]
	u.pos = pos
	u.hp = m["hp"]
	u.max_hp = m["max_hp"]
	u.max_energy = int(_rules["max_energy"])
	u.energy = u.max_energy
	u.base_accuracy = float(stats["accuracy"]) + float(weapon["accuracy_bonus"])
	u.base_dodge = float(stats["dodge"])
	u.base_max_energy = u.max_energy
	u.armor = int(stats["armor"])
	u.initiative = int(stats["initiative"])
	u.damage = weapon["damage"]
	u.attack_range = int(weapon["range"])
	u.color = Color("#d9b44a") if m["leader"] else Color("#6f9fd0")
	u.member_index = member_index
	u.wounds = m.get("wounds", {"head": 0, "torso": 0, "arms": 0, "legs": 0}).duplicate()
	u.order = m.get("order", "attack")
	u.trait_id = m.get("trait", "steady")
	u.sick = int(m.get("sick", 0)) > 0
	u.morale = int(m.get("morale", 100))
	var t: Dictionary = data.combat["traits"].get(u.trait_id, {})
	u.base_accuracy += float(t.get("accuracy_bonus", 0.0))
	u.damage_bonus = int(t.get("damage_bonus", 0))
	_apply_wound_effects(u)
	u.energy = u.max_energy
	units.append(u)


func _add_ox_unit(pos: Vector2i) -> void:
	var o: Dictionary = data.combat["oxen"]
	var u := Unit.new()
	u.id = _next_id
	_next_id += 1
	u.team = "neutral"
	u.name = o["name"]
	u.kind = "ox"
	u.pos = pos
	u.hp = int(o["max_hp"])
	u.max_hp = u.hp
	u.base_accuracy = 0.0
	u.base_dodge = float(o["dodge"])
	u.armor = int(o["armor"])
	u.ai = "none"
	u.color = Color(o["color"])
	_apply_wound_effects(u)
	units.append(u)


func _add_enemy_unit(type_id: String, pos: Vector2i) -> void:
	var e: Dictionary = data.combat["enemies"][type_id]
	var u := Unit.new()
	u.id = _next_id
	_next_id += 1
	u.team = "enemy"
	u.name = e["name"]
	u.kind = type_id
	u.pos = pos
	u.hp = int(e["max_hp"])
	u.max_hp = u.hp
	u.base_accuracy = float(e["accuracy"])
	u.base_dodge = float(e["dodge"])
	u.flee_below = float(e.get("flee_below", 0.0))
	_apply_wound_effects(u)
	u.armor = int(e["armor"])
	u.initiative = int(e["initiative"])
	u.damage = e["damage"]
	u.attack_range = int(e["range"])
	u.ai = e["ai"]
	u.color = Color(e.get("color", "#b05040"))
	units.append(u)


func _build_order() -> void:
	order = units.filter(func(x: Unit) -> bool: return x.team != "neutral")
	order.sort_custom(func(a: Unit, b: Unit) -> bool:
		if a.initiative != b.initiative:
			return a.initiative > b.initiative
		if a.team != b.team:
			return a.team == "player"
		return a.id < b.id)


# --- Queries -----------------------------------------------------------------

func current_unit() -> Unit:
	if order.is_empty():
		return null
	return order[turn_index]


func is_player_turn() -> bool:
	var u := current_unit()
	return not finished and u != null and u.team == "player"


## True when the game is waiting for the player to act.
func needs_input() -> bool:
	if not is_player_turn():
		return false
	if current_unit().panicking:
		return false
	return control_mode == "commander" or current_unit().kind == "leader"


## Leader's turn only: abandon the cargo and run. The battle ends; the crew
## gets away, the trade goods do not.
func flee() -> bool:
	if not is_player_turn() or current_unit().kind != "leader":
		return false
	finished = true
	victory = false
	fled = true
	_log("You cut the cargo loose and run for it.")
	changed.emit()
	return true


func set_control_mode(mode: String) -> void:
	if mode in ["commander", "leader"] and mode != control_mode:
		control_mode = mode
		_log("Control: %s mode." % ("Commander" if mode == "commander" else "Leader"))
		changed.emit()


## Give a guard a standing order. In battle this costs the leader's turn,
## so it is only allowed while the leader is acting.
func give_order(unit_id: int, order_id: String) -> bool:
	if not ORDERS.has(order_id) or not is_player_turn() or current_unit().kind != "leader":
		return false
	for u in units:
		if u.id == unit_id and u.team == "player" and u.kind == "guard" and u.alive():
			if u.morale < int(data.combat["morale"]["low"]):
				_log("%s ignores the order. Morale is too low." % u.name)
				_end_turn()
				return true
			u.order = order_id
			caravan.members[u.member_index]["order"] = order_id
			_log("%s orders %s: %s." % [current_unit().name, u.name, ORDERS[order_id].to_lower()])
			_end_turn()
			return true
	return false


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


func terrain(p: Vector2i) -> String:
	return tiles[p.y][p.x]


func is_blocking(p: Vector2i) -> bool:
	return terrain(p) in BLOCKING


func unit_at(p: Vector2i) -> Unit:
	for u in units:
		if u.on_field() and u.pos == p:
			return u
	return null


func is_free(p: Vector2i) -> bool:
	return in_bounds(p) and not is_blocking(p) and unit_at(p) == null


static func dist(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## True when nothing blocks a straight line between the two tiles.
func has_los(a: Vector2i, b: Vector2i) -> bool:
	var x0 := a.x
	var y0 := a.y
	var dx := absi(b.x - a.x)
	var dy := -absi(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	while true:
		if Vector2i(x0, y0) == b:
			return true
		if Vector2i(x0, y0) != a and is_blocking(Vector2i(x0, y0)):
			return false
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return true


## Units that [param u] may attack. Players fight enemies; enemies fight the
## crew, and beasts also go for the oxen.
func enemies_of(u: Unit) -> Array[Unit]:
	var result: Array[Unit] = []
	for o in units:
		if not o.on_field() or o.team == u.team:
			continue
		if o.team == "neutral" and not (u.team == "enemy" and u.ai == "beast"):
			continue
		result.append(o)
	return result


func hit_chance(attacker: Unit, target: Unit, bonus: float = 0.0) -> float:
	var dodge := target.dodge + (target.guard_defense if target.guard_turns > 0 else 0.0)
	return clampf(attacker.accuracy + bonus - dodge, 0.05, 0.95)


## Tiles holding enemies the unit can hit with a plain attack.
func attack_targets(u: Unit) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for e in enemies_of(u):
		if dist(u.pos, e.pos) <= u.attack_range and has_los(u.pos, e.pos):
			result.append(e.pos)
	return result


## Free tiles the unit can step onto this turn.
func move_targets(u: Unit) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if u.rooted > 0:
		return result
	for d in DIRS:
		if is_free(u.pos + d):
			result.append(u.pos + d)
	return result


func skill(skill_id: String) -> Dictionary:
	return data.combat["skills"][skill_id]


func unit_skills(u: Unit) -> Array:
	if u.weapon == "":
		return []
	return data.combat["weapons"][u.weapon]["skills"]


## Why the skill can't be used now, or "" if it can.
func skill_block_reason(u: Unit, skill_id: String) -> String:
	var s := skill(skill_id)
	if u.cooldowns.get(skill_id, 0) > 0:
		return "Recharging (%d)" % u.cooldowns[skill_id]
	if u.energy < int(s["energy"]):
		return "Not enough energy"
	if s["kind"] in ["lunge", "dash"] and u.rooted > 0:
		return "Rooted"
	return ""


## True when the skill needs no target (it is used on the spot).
func skill_is_instant(skill_id: String) -> bool:
	return skill(skill_id)["kind"] in ["heal", "guard", "cleave"]


## Tiles the skill can be aimed at.
func skill_targets(u: Unit, skill_id: String) -> Array[Vector2i]:
	var s := skill(skill_id)
	var rng_max := int(s.get("range", 0))
	var result: Array[Vector2i] = []
	match s["kind"]:
		"attack", "push":
			for e in enemies_of(u):
				if dist(u.pos, e.pos) <= rng_max and has_los(u.pos, e.pos):
					result.append(e.pos)
		"lunge":
			for e in enemies_of(u):
				if dist(u.pos, e.pos) <= rng_max and _lunge_landing(u, e) != NO_TILE:
					result.append(e.pos)
		"area":
			for y in height:
				for x in width:
					var p := Vector2i(x, y)
					if dist(u.pos, p) <= rng_max and dist(u.pos, p) > 0 and not is_blocking(p) and has_los(u.pos, p):
						result.append(p)
		"dash":
			for y in range(u.pos.y - rng_max, u.pos.y + rng_max + 1):
				for x in range(u.pos.x - rng_max, u.pos.x + rng_max + 1):
					var p := Vector2i(x, y)
					if p != u.pos and is_free(p) and has_los(u.pos, p):
						result.append(p)
		_:
			result.append(u.pos)
	return result


# --- Player actions ------------------------------------------------------------

## Take one step toward [param target] (adjacent tile, or along a path).
func step_toward(target: Vector2i) -> bool:
	var u := current_unit()
	if not is_player_turn() or u.rooted > 0:
		return false
	var goals := {}
	if is_free(target):
		goals[target] = true
	else:
		# Occupied or blocked: head for any free tile next to it.
		for d in DIRS:
			if is_free(target + d):
				goals[target + d] = true
	var step := _path_step(u.pos, goals)
	if step == NO_TILE:
		return false
	_move_unit(u, step)
	_end_turn()
	return true


func attack(target_pos: Vector2i) -> bool:
	var u := current_unit()
	if not is_player_turn() or not (target_pos in attack_targets(u)):
		return false
	_strike(u, unit_at(target_pos), 1.0, 0.0)
	_end_turn()
	return true


func use_skill(skill_id: String, target_pos: Vector2i = NO_TILE) -> bool:
	var u := current_unit()
	if not is_player_turn() or not (skill_id in unit_skills(u)):
		return false
	if skill_block_reason(u, skill_id) != "":
		return false
	if target_pos == NO_TILE:
		target_pos = u.pos
	if not (target_pos in skill_targets(u, skill_id)):
		return false
	_apply_skill(u, skill_id, target_pos)
	_end_turn()
	return true


func wait() -> bool:
	if not is_player_turn():
		return false
	_end_turn()
	return true


## Plays the current player unit with a simple policy (attack the target in
## reach, else step toward the nearest enemy). Used by tests and simulations;
## a starting point for allied AI later.
func auto_player_turn() -> bool:
	if not is_player_turn():
		return false
	var u := current_unit()
	var targets := attack_targets(u)
	if not targets.is_empty():
		return attack(targets[0])
	var foes := enemies_of(u)
	if foes.is_empty():
		return wait()
	var best: Unit = foes[0]
	for f in foes:
		if dist(u.pos, f.pos) < dist(u.pos, best.pos):
			best = f
	if not step_toward(best.pos):
		return wait()
	return true


# --- Skills --------------------------------------------------------------------

func _apply_skill(u: Unit, skill_id: String, target_pos: Vector2i) -> void:
	var s := skill(skill_id)
	u.energy -= int(s["energy"])
	u.cooldowns[skill_id] = int(s["cooldown"])
	var mult := float(s.get("damage_mult", 1.0))
	var bonus := float(s.get("accuracy_bonus", 0.0))
	_log("%s uses %s." % [u.name, s["name"]])
	match s["kind"]:
		"attack":
			var t := unit_at(target_pos)
			if _strike(u, t, mult, bonus, s) and s.has("root_turns") and t.alive():
				t.rooted = maxi(t.rooted, int(s["root_turns"]))
				_log("%s is pinned in place." % t.name)
		"cleave":
			for e in enemies_of(u):
				if dist(u.pos, e.pos) == 1:
					_strike(u, e, mult, bonus)
		"lunge":
			var t := unit_at(target_pos)
			u.pos = _lunge_landing(u, t)
			_strike(u, t, mult, bonus)
		"heal":
			var amount := mini(int(s["heal"]), u.max_hp - u.hp)
			u.hp += amount
			_log("%s recovers %d health." % [u.name, amount])
		"push":
			var t := unit_at(target_pos)
			if _strike(u, t, mult, bonus) and t.alive():
				var dir := Vector2i(signi(t.pos.x - u.pos.x), signi(t.pos.y - u.pos.y))
				if is_free(t.pos + dir):
					t.pos += dir
					_log("%s is pushed back." % t.name)
		"guard":
			u.guard_turns = int(s["turns"])
			u.guard_defense = float(s["defense"])
		"area":
			for e in enemies_of(u):
				if dist(e.pos, target_pos) <= int(s["radius"]):
					_strike(u, e, mult, bonus)
		"dash":
			u.pos = target_pos


## Free tile next to the target that the unit can reach in a dash of 2.
func _lunge_landing(u: Unit, target: Unit) -> Vector2i:
	if u.rooted > 0:
		return NO_TILE
	if dist(u.pos, target.pos) == 1:
		return u.pos
	var best := NO_TILE
	for d in DIRS:
		var p := target.pos + d
		if is_free(p) and dist(u.pos, p) <= 2 and has_los(u.pos, p):
			if best == NO_TILE or dist(u.pos, p) < dist(u.pos, best):
				best = p
	return best


# --- Wounds --------------------------------------------------------------------

## Recomputes accuracy, dodge and max energy from base stats and wounds.
func _apply_wound_effects(u: Unit) -> void:
	var w := _wound_rules
	var dz: Dictionary = data.rules["disease"]
	u.accuracy = u.base_accuracy + u.wounds["arms"] * float(w["arms_accuracy"]) + (float(dz["combat_accuracy"]) if u.sick else 0.0)
	u.dodge = maxf(0.0, u.base_dodge + u.wounds["legs"] * float(w["legs_dodge"]))
	if u.base_max_energy > 0:
		u.max_energy = maxi(5, u.base_max_energy + u.wounds["head"] * int(w["head_max_energy"]) + (int(dz["combat_max_energy"]) if u.sick else 0))
		u.energy = mini(u.energy, u.max_energy)


func _maybe_wound(target: Unit, dmg: int) -> void:
	if target.kind == "ox" or not target.alive():
		return
	var heavy := dmg >= target.max_hp * float(_wound_rules["heavy_hit_fraction"])
	if not heavy and rng.randf() >= float(_wound_rules["chance_per_hit"]):
		return
	_wound(target, _weighted_pick(_wound_rules["parts"], rng))


func _wound(target: Unit, part: String) -> void:
	if target.kind == "ox" or target.wounds[part] >= int(_wound_rules["max_level"]):
		return
	target.wounds[part] += 1
	_apply_wound_effects(target)
	_log("%s is wounded in the %s." % [target.name, part])


## Moves a unit one tile; wounded legs may make it stumble and stay put.
func _move_unit(u: Unit, p: Vector2i) -> bool:
	if rng.randf() < u.wounds["legs"] * float(_wound_rules["legs_stumble_chance"]):
		_log("%s stumbles on a wounded leg." % u.name)
		return false
	u.pos = p
	return true


# --- Combat resolution ---------------------------------------------------------

## Rolls one attack. Returns true on a hit.
func _strike(attacker: Unit, target: Unit, mult: float, bonus: float, opts: Dictionary = {}) -> bool:
	if target == null or not target.alive():
		return false
	if rng.randf() > hit_chance(attacker, target, bonus):
		_log("%s misses %s." % [attacker.name, target.name])
		return false
	var armor := target.armor + (2 if target.guard_turns > 0 else 0)
	if opts.get("armor_pierce", false):
		armor = 0
	var roll := rng.randi_range(int(attacker.damage[0]), int(attacker.damage[1])) + attacker.damage_bonus
	var dmg := maxi(1, roundi(roll * mult) - armor)
	target.hp = maxi(0, target.hp - dmg)
	_log("%s hits %s for %d." % [attacker.name, target.name, dmg])
	if target.hp == 0:
		_on_death(target)
	elif opts.has("force_wound"):
		_wound(target, opts["force_wound"])
	else:
		_maybe_wound(target, dmg)
	return true


func _on_death(u: Unit) -> void:
	_log("%s falls." % u.name)
	if u.kind == "ox":
		oxen_lost += 1
	if not u.stolen.is_empty():
		for k in u.stolen:
			if k == "gold":
				caravan.gold += u.stolen[k]
			else:
				caravan.cargo[k] += u.stolen[k]
		_log("You take back what %s stole." % u.name)
		u.stolen.clear()


# --- Turn flow -----------------------------------------------------------------

func _start_turn() -> void:
	var u := current_unit()
	var bleed: int = u.wounds["torso"] * int(_wound_rules["torso_bleed_per_turn"])
	if bleed > 0 and u.alive():
		u.hp = maxi(0, u.hp - bleed)
		if u.hp == 0:
			_log("%s bleeds out." % u.name)
			_on_death(u)
	if u.team == "player" and u.kind == "guard" and not u.panicking:
		var mo: Dictionary = data.combat["morale"]
		var t: Dictionary = data.combat["traits"].get(u.trait_id, {})
		var hurt := u.hp < u.max_hp * float(mo["panic_hp_fraction"])
		if hurt and (t.get("flees_when_hurt", false) or u.morale < int(mo["low"])):
			u.panicking = true
			_log("%s loses their nerve!" % u.name)
	u.energy = mini(u.max_energy, u.energy + int(_rules["energy_regen_per_turn"]))
	for k in u.cooldowns.keys():
		u.cooldowns[k] = maxi(0, u.cooldowns[k] - 1)


## Test hook: run start-of-turn effects (bleeding, energy, cooldowns) on a unit.
func _start_turn_for_test(u: Unit) -> void:
	var saved := turn_index
	turn_index = order.find(u)
	_start_turn()
	turn_index = saved


func _end_turn() -> void:
	var u := current_unit()
	if u.rooted > 0:
		u.rooted -= 1
	if u.guard_turns > 0:
		u.guard_turns -= 1
	_check_end()
	if finished:
		changed.emit()
		return
	for i in order.size():
		turn_index += 1
		if turn_index >= order.size():
			turn_index = 0
			round_number += 1
		if order[turn_index].alive():
			_start_turn()
			if order[turn_index].alive():
				break
			_check_end()
			if finished:
				changed.emit()
				return
	changed.emit()


func _check_end() -> void:
	var leader_alive := false
	var enemies_left := false
	for u in units:
		if u.team == "player" and u.kind == "leader" and u.alive():
			leader_alive = true
		if u.team == "enemy" and u.on_field():
			enemies_left = true
	if not leader_alive:
		finished = true
		victory = false
		_log("You have fallen. The caravan is lost.")
	elif not enemies_left:
		finished = true
		victory = true
		for u in units:
			if u.team == "enemy" and not u.escaped:
				var g: Array = data.combat["enemies"][u.kind].get("gold", [0, 0])
				gold_reward += rng.randi_range(int(g[0]), int(g[1]))
		if gold_reward > 0:
			_log("The road is clear. You search the bodies and find %d gold." % gold_reward)
		else:
			_log("The road is clear.")


# --- Enemy AI ------------------------------------------------------------------

## Plays the current enemy's turn. Returns false if it is not an enemy's turn.
func run_enemy_turn() -> bool:
	return run_ai_turn()


## Plays the current unit if it is computer-controlled: any enemy, or a guard
## in Leader mode. Returns false when the player must act instead.
func run_ai_turn() -> bool:
	var u := current_unit()
	if finished or u == null or needs_input():
		return false
	if u.team == "player":
		if u.panicking:
			_flee(u, "%s panics and flees the battle!" % u.name)
		else:
			_ai_ally(u)
		_end_turn()
		return true
	match u.ai:
		"ranged":
			_ai_ranged(u)
		"looter":
			_ai_looter(u)
		"beast":
			_ai_beast(u)
		_:
			_ai_melee(u)
	_end_turn()
	return true


# --- Allied AI (Leader mode) ----------------------------------------------------

func _ai_ally(u: Unit) -> void:
	var foes := enemies_of(u)
	if foes.is_empty():
		return
	var order := u.order
	if u.trait_id == "hothead" and order in ["retreat", "distance"]:
		order = "attack"
	if u.morale < int(data.combat["morale"]["low"]):
		order = "attack"   # ignores orders
	var leader: Unit = null
	for o in units:
		if o.kind == "leader" and o.alive():
			leader = o
	var hurt := u.hp < u.max_hp * 0.4
	match order:
		"retreat":
			if hurt:
				if _ally_try_heal(u):
					return
				var away := _step_away(u, foes)
				if away != NO_TILE and u.rooted == 0:
					_move_unit(u, away)
					return
			_ally_fight(u, foes, 99)
		"follow":
			if _ally_attack_in_reach(u):
				return
			if leader != null and dist(u.pos, leader.pos) > 2:
				_ally_step_to(u, leader.pos)
				return
			_ally_fight(u, foes, 2)
		"protect":
			if _ally_attack_in_reach(u):
				return
			var wagon := _wagon_center()
			var threats := foes.filter(func(f: Unit) -> bool: return dist(f.pos, wagon) <= 4)
			if not threats.is_empty():
				_ally_fight(u, threats, 99)
			elif dist(u.pos, wagon) > 2:
				_ally_step_to(u, wagon)
		"distance":
			var adjacent := foes.filter(func(f: Unit) -> bool: return dist(f.pos, u.pos) == 1)
			if not adjacent.is_empty() and u.rooted == 0:
				var away := _step_away(u, foes)
				if away != NO_TILE:
					_move_unit(u, away)
					return
			_ally_fight(u, foes, 99)
		_:
			_ally_fight(u, foes, 99)


## Attack something in reach (maybe with a skill), else close in on the
## nearest foe within [param chase] tiles.
func _ally_fight(u: Unit, foes: Array[Unit], chase: int) -> void:
	if _ally_attack_in_reach(u):
		return
	var best: Unit = null
	for f in foes:
		if best == null or dist(u.pos, f.pos) < dist(u.pos, best.pos):
			best = f
	if best != null and dist(u.pos, best.pos) <= chase:
		_ally_step_to(u, best.pos)


func _ally_attack_in_reach(u: Unit) -> bool:
	# Prefer an attack skill when one is ready.
	for sid in unit_skills(u):
		var s := skill(sid)
		if s["kind"] != "attack" or skill_block_reason(u, sid) != "":
			continue
		var targets := skill_targets(u, sid)
		if not targets.is_empty():
			_apply_skill(u, sid, _weakest_at(targets))
			return true
	var basic := attack_targets(u)
	if basic.is_empty():
		return false
	_strike(u, unit_at(_weakest_at(basic)), 1.0, 0.0)
	return true


func _ally_try_heal(u: Unit) -> bool:
	for sid in unit_skills(u):
		var s := skill(sid)
		if s["kind"] in ["heal", "guard"] and skill_block_reason(u, sid) == "":
			_apply_skill(u, sid, u.pos)
			return true
	return false


func _ally_step_to(u: Unit, target: Vector2i) -> void:
	if u.rooted > 0:
		return
	var goals := {}
	if is_free(target):
		goals[target] = true
	for d in DIRS:
		if is_free(target + d):
			goals[target + d] = true
	var step := _path_step(u.pos, goals)
	if step != NO_TILE:
		_move_unit(u, step)


func _weakest_at(tiles_list: Array[Vector2i]) -> Vector2i:
	var best := tiles_list[0]
	for p in tiles_list:
		if unit_at(p).hp < unit_at(best).hp:
			best = p
	return best


func _wagon_center() -> Vector2i:
	var sum := Vector2i.ZERO
	var n := 0
	for y in height:
		for x in width:
			if tiles[y][x] == "W":
				sum += Vector2i(x, y)
				n += 1
	return sum / maxi(n, 1)


func _ai_melee(u: Unit) -> void:
	var targets := attack_targets(u)
	if not targets.is_empty():
		var best: Unit = null
		for p in targets:
			var t := unit_at(p)
			if best == null or t.hp < best.hp:
				best = t
		_strike(u, best, 1.0, 0.0)
		return
	_step_toward_team(u, "player")


func _ai_ranged(u: Unit) -> void:
	var foes := enemies_of(u)
	var adjacent := foes.filter(func(f: Unit) -> bool: return dist(f.pos, u.pos) == 1)
	# Backs off from melee half the time; otherwise stands and fights.
	if not adjacent.is_empty() and u.rooted == 0 and rng.randf() < float(_rules["archer_retreat_chance"]):
		var away := _step_away(u, foes)
		if away != NO_TILE:
			_move_unit(u, away)
			return
	var targets := attack_targets(u)
	if not targets.is_empty():
		var best: Unit = null
		for p in targets:
			var t := unit_at(p)
			if best == null or t.hp < best.hp:
				best = t
		_strike(u, best, 1.0, 0.0)
		return
	_step_toward_team(u, "player")


## Wolves: go for the oxen first, bite whatever is next to them, flee when hurt.
func _ai_beast(u: Unit) -> void:
	if u.hp < u.max_hp * u.flee_below:
		_flee(u, "%s limps off into the brush." % u.name)
		return
	var targets := attack_targets(u)
	if not targets.is_empty():
		var best: Unit = null
		for p in targets:
			var t := unit_at(p)
			if best == null or (t.kind == "ox" and best.kind != "ox") or (t.kind == best.kind and t.hp < best.hp):
				best = t
		_strike(u, best, 1.0, 0.0)
		return
	var has_ox := false
	for o in units:
		if o.kind == "ox" and o.on_field():
			has_ox = true
	_step_toward_team(u, "neutral" if has_ox else "player")


func _at_edge(p: Vector2i) -> bool:
	return p.x == 0 or p.y == 0 or p.x == width - 1 or p.y == height - 1


## Runs for the nearest map edge; leaves the battle once there.
func _flee(u: Unit, escape_text: String) -> void:
	if _at_edge(u.pos):
		u.escaped = true
		_log(escape_text)
		return
	if u.rooted > 0:
		return
	var edges := {}
	for x in width:
		edges[Vector2i(x, 0)] = true
		edges[Vector2i(x, height - 1)] = true
	for y in height:
		edges[Vector2i(0, y)] = true
		edges[Vector2i(width - 1, y)] = true
	var step := _path_step(u.pos, edges)
	if step != NO_TILE:
		_move_unit(u, step)


func _ai_looter(u: Unit) -> void:
	if not u.stolen.is_empty():
		_flee(u, "%s escapes into the wilds with your goods!" % u.name)
		return
	# Steal from the wagon if standing next to it and there is something to take.
	if _has_loot() and _next_to_wagon(u.pos):
		_steal(u)
		return
	if not _has_loot():
		_ai_melee(u)
		return
	if u.rooted > 0:
		return
	var goals := {}
	for y in height:
		for x in width:
			var p := Vector2i(x, y)
			if is_free(p) and _next_to_wagon(p):
				goals[p] = true
	var step := _path_step(u.pos, goals)
	if step != NO_TILE:
		_move_unit(u, step)
	else:
		_ai_melee(u)


func _next_to_wagon(p: Vector2i) -> bool:
	for d in DIRS:
		var q := p + d
		if in_bounds(q) and terrain(q) == "W":
			return true
	return false


func _has_loot() -> bool:
	if caravan.gold > 0:
		return true
	for g in data.goods:
		if caravan.cargo[g["id"]] > 0:
			return true
	return false


## Takes goods worth up to loot_steal_value (priciest per unit first), else gold.
func _steal(u: Unit) -> void:
	var budget := int(_rules["loot_steal_value"])
	var goods := data.goods.duplicate()
	goods.sort_custom(func(a, b): return a["base_price"] > b["base_price"])
	var parts: Array[String] = []
	for g in goods:
		var gid: String = g["id"]
		var price := int(g["base_price"])
		var n := mini(caravan.cargo[gid], budget / price)
		if n > 0:
			caravan.cargo[gid] -= n
			u.stolen[gid] = u.stolen.get(gid, 0) + n
			budget -= n * price
			parts.append("%d %s" % [n, g["name"]])
	if u.stolen.is_empty():
		var taken := mini(caravan.gold, budget)
		caravan.gold -= taken
		u.stolen["gold"] = taken
		parts.append("%d gold" % taken)
	_log("%s grabs %s from the wagon!" % [u.name, ", ".join(parts)])


func _step_toward_team(u: Unit, team: String) -> void:
	if u.rooted > 0:
		return
	var goals := {}
	for o in units:
		if o.on_field() and o.team == team:
			for d in DIRS:
				var p: Vector2i = o.pos + d
				if is_free(p) or p == u.pos:
					goals[p] = true
	var step := _path_step(u.pos, goals)
	if step != NO_TILE:
		_move_unit(u, step)


func _step_away(u: Unit, foes: Array[Unit]) -> Vector2i:
	var best := NO_TILE
	var best_d := 0
	for d in DIRS:
		var p := u.pos + d
		if not is_free(p):
			continue
		var nearest := 999
		for f in foes:
			nearest = mini(nearest, dist(f.pos, p))
		if nearest > best_d:
			best_d = nearest
			best = p
	return best if best_d > 1 else NO_TILE


## First step of a shortest path (8 directions) from [param start] to any goal tile.
func _path_step(start: Vector2i, goals: Dictionary) -> Vector2i:
	if goals.has(start):
		return NO_TILE
	var came_from := {start: start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		if goals.has(cur):
			var step := cur
			while came_from[step] != start:
				step = came_from[step]
			return step
		for d in DIRS:
			var nxt := cur + d
			if came_from.has(nxt) or not is_free(nxt):
				continue
			came_from[nxt] = cur
			queue.append(nxt)
	return NO_TILE


# --- Helpers -------------------------------------------------------------------

func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _log(text: String) -> void:
	log_lines.append(text)
	logged.emit(text)
