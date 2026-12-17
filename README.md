# Caravan Game

Original dark-fantasy game prototype: a trade caravan crossing a ruined continent,
with turn-based tactical combat planned for later phases.

**Phase 1: trade prototype.** Five towns on a fixed map, eight goods,
supply-and-demand prices, one wagon, food and wages per day, guards, and a price notebook.

**Phase 2: tactical combat, already tied to travel.** Each day on the road may bring an
ambush (chance depends on the road's danger). The battle is played on a 16 x 12 grid
with the wagon and oxen on the road. Every unit acts once per round in initiative
order, and each action (one step, an attack, a skill, waiting) ends its turn.
The crew carries swords, spears or bows, each with four skills that cost energy
and recharge over turns. Bandits charge, archers shoot from range, cutpurses grab
goods from the wagon and run for the map edge. Kill them all to continue the trip.

**Phase 3: the MVP loop.** Each road has a terrain (road, forest, plain) with its own
battle map (randomly mirrored). Three kinds of ambush, weighted by terrain: bandits,
thieves (go for the cargo) and wolf packs (go for the oxen, flee when hurt). Two oxen
pull the wagon: each carries 150 kg, so a dead ox means selling cargo or buying a new
one before you can leave town. Hits can wound the head (less energy), torso (bleeding),
arms (less accuracy) or legs (less dodge, stumbling). Wounds heal slowly while the
crew eats, or one level at a time with a unit of medicine.

**Phase 4: depth.**
- *Leader mode*: control only the leader while guards follow standing orders (attack,
  follow, protect the cargo, keep distance, retreat if wounded). Switch modes any time
  with Tab; changing an order mid-battle uses the leader's turn.
- *Crew traits and morale*: steady, coward, glutton, veteran, devout or hothead. Morale
  rises in town and with ale, falls with hunger, battles and deaths; low morale means
  ignored orders, panic when hurt and desertion. Each town has recruits for hire.
- *Contracts and reputation*: haul sealed crates or supply wanted goods by a deadline.
  Reputation per town comes from contracts and from selling what a town needs, and gives
  better prices and access to trusted contracts.
- *Road events*: twelve written events with choices (tolls, storms, a sick traveller,
  a deserter, wolf tracks...). Some lead to battles.
- *Saving*: Save / Load buttons (in town only) and an autosave on every arrival.
- *Survival*: water barrels on the road (towns have wells; plains need 1.5x, forests 0.5x).
  Thirst hurts faster than hunger. Fevers come from dirty torso wounds, hunger, events and
  sick crewmates; they drain health and morale for a week unless cured with medicine.
- *Factions*: each town belongs to a faction (Merchant Guild, Highland Clans, Imperial
  Remnant, Order of the Well); towns of the same faction share half of any reputation change.

**Phase 5 (content, first pass).** Eight towns (new: Cinderfall on the ash plains,
Rookhaven in the north, Eastwatch in the deep woods), ten trade goods (new: furs and old
relics), a fourth battle terrain (ash, with dead trees), axe and crossbow with four skills
each (some ignore armour or force wounds), deserters and wild boars, and nineteen road events.

Free mode: no win condition. The run ends if the leader dies, in battle, of hunger or of thirst.

## Requirements

- [Godot 4.8](https://godotengine.org/download) (standard build, GDScript only, no .NET needed).

## Running

Open the folder in Godot (Import > select `project.godot`) and press F5.

## How to play

- **Market**: buy and sell. "local" goods are made in the town (cheap); "in demand" goods are scarce (dear).
  Each unit you buy raises the local price, each unit you sell lowers it; prices recover day by day.
- **Map**: click a town on a highlighted road to see the journey cost, then *Set out*.
  Every day the crew eats one ration each and every guard is paid. Unpaid guards leave;
  without food the leader loses health.
- **Price notebook**: last buy / sell prices you saw in each town, and how old they are.
- **Contracts**: offers in town, your active contracts (Deliver at the destination) and reputation.
- **Caravan**: oxen (buy and sell), crew trait, health, morale, wounds (treat with medicine),
  weapon and Leader-mode order; share ale; recruits for hire (change weapons freely in town), hire a sword,
  spear or bow guard, dismiss guards, see the cargo. Crew heal a little each day they eat.
- **Battle**: click a red-highlighted enemy to attack, any tile to step toward it.
  Keys 1 to 4 (or the buttons) pick a skill, then click a yellow tile to aim it;
  right click or Esc cancels; Space waits. Fallen guards are gone for good.
  On the leader's turn you can *abandon the cargo and flee*: everyone gets away, all trade
  goods and contract crates are lost, and the trip continues.
- **Broke?** Work a day in town for a few coins (Market tab). With no oxen the crew can
  still drag a light wagon (60 kg).

## Project layout

| Path | What it is |
| --- | --- |
| `data/goods.json` | Trade goods and rations: name, weight (kg), base price |
| `data/towns.json` | Towns (what they produce and consume, map position) and roads (days) |
| `data/rules.json` | Starting conditions, caravan costs and market tuning |
| `data/combat.json` | Crew, traits, morale, weapons, skills, enemies, oxen, wounds, ambush types and battle maps |
| `data/events.json` | Road events and their choices (effects are documented in the file) |
| `scripts/core/` | Game logic with no nodes (`GameData`, `Market`, `Caravan`, `GameState`, `CombatState`) |
| `scripts/game.gd` | Autoload `Game`: owns the data and the current run |
| `scripts/ui/` | Main screen, map drawing and battle screen |
| `tests/run_tests.gd` | Headless tests for the logic |
| `tools/balance_sim.gd` | Greedy-trader simulation to check the economy |
| `tools/combat_sim.gd` | Auto-played ambushes: win rate and losses by crew size and danger |
| `tools/full_run_sim.gd` | Whole runs with every system on, played by a simple bot (crash and survival check) |
| `tools/screenshots.gd` | Renders screenshots of each tab |

All balance numbers live in `data/*.json`; change them and restart, no code changes needed.

### Market model (`data/rules.json` > `market`)

Each good in each town has an equilibrium price (`base_price` x produced / consumed / neutral modifier)
and a target stock. Price = equilibrium x (target / stock) ^ `price_elasticity`, clamped between
`min_price_factor` and `max_price_factor`. Buy and sell prices sit `buy_sell_spread` apart.
Each day stock moves `daily_restock_rate` of the way back to the target.

### Combat model (`data/combat.json`)

- Hit chance = attacker accuracy (+ weapon and skill bonus) - target dodge, clamped to 5-95%.
- Damage = random roll in the weapon range x skill multiplier - target armor (at least 1).
- Bows, spears and all ranged skills need line of sight; rocks, trees, the wagon and oxen block it.
- Ambush chance per travel day = road `danger` x `base_ambush_chance_per_day`.
  Enemy count grows with danger; types are drawn by `enemy_weights`.
- The battle map is the text grid in `maps.road`: `.` grass, `=` road, `#` rock, `T` tree,
  `W` wagon, `O` ox, `P` crew start, `E` enemy start.

## Commands

```sh
# Tests (exit code 0 = all pass)
godot --headless --import            # first time only, builds the class cache
godot --headless -s res://tests/run_tests.gd

# Economy check: greedy trader over 100 days
godot --headless -s res://tools/balance_sim.gd

# Combat check: win rate by number of guards and road danger
godot --headless -s res://tools/combat_sim.gd

# Whole runs with everything on (trade, ambushes, events, survival)
godot --headless -s res://tools/full_run_sim.gd

# Screenshots (needs a display)
godot -s res://tools/screenshots.gd -- /path/to/output
```

## Windows build

Install the Godot 4.8 export templates, then run:

```
godot --headless --export-release "Windows Desktop" build/windows/CaravanGame.exe
```

The game data is packed inside the .exe, so it runs on its own. Saves go to `%APPDATA%\Godot\app_userdata\Caravan Game\`.
