# Caravan Game

Original dark-fantasy game prototype: a trade caravan crossing a ruined continent,
with turn-based tactical combat planned for later phases.

**Phase 1 (this branch): trade prototype.** Five towns on a fixed map, eight goods,
supply-and-demand prices, one wagon, food and wages per day, guards, and a price notebook.
Free mode: no win condition. The run ends only if the leader starves.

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
- **Caravan**: hire or dismiss guards, see the cargo.

## Project layout

| Path | What it is |
| --- | --- |
| `data/goods.json` | Trade goods and rations: name, weight (kg), base price |
| `data/towns.json` | Towns (what they produce and consume, map position) and roads (days) |
| `data/rules.json` | Starting conditions, caravan costs and market tuning |
| `scripts/core/` | Game logic with no nodes (`GameData`, `Market`, `Caravan`, `GameState`) |
| `scripts/game.gd` | Autoload `Game`: owns the data and the current run |
| `scripts/ui/` | Main screen and map drawing |
| `tests/run_tests.gd` | Headless tests for the logic |
| `tools/balance_sim.gd` | Greedy-trader simulation to check the economy |
| `tools/screenshots.gd` | Renders screenshots of each tab |

All balance numbers live in `data/*.json`; change them and restart, no code changes needed.

### Market model (`data/rules.json` > `market`)

Each good in each town has an equilibrium price (`base_price` x produced / consumed / neutral modifier)
and a target stock. Price = equilibrium x (target / stock) ^ `price_elasticity`, clamped between
`min_price_factor` and `max_price_factor`. Buy and sell prices sit `buy_sell_spread` apart.
Each day stock moves `daily_restock_rate` of the way back to the target.

## Commands

```sh
# Tests (exit code 0 = all pass)
godot --headless --import            # first time only, builds the class cache
godot --headless -s res://tests/run_tests.gd

# Economy check: greedy trader over 100 days
godot --headless -s res://tools/balance_sim.gd

# Screenshots (needs a display)
godot -s res://tools/screenshots.gd -- /path/to/output
```
