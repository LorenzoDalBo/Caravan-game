extends Node
## Autoload "Game": owns the static data and the current run.

signal new_run_started

var data: GameData
var state: GameState


func _ready() -> void:
	data = GameData.load_default()
	new_game()


func new_game() -> void:
	state = GameState.new(data)
	new_run_started.emit()
