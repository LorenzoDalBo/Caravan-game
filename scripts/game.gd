extends Node
## Autoload "Game": owns the static data and the current run, and saves it.

signal new_run_started

const SAVE_PATH := "user://savegame.json"

var data: GameData
var state: GameState


func _ready() -> void:
	data = GameData.load_default()
	if not load_game():
		new_game()


func new_game() -> void:
	state = GameState.new(data)
	new_run_started.emit()


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func save_game() -> bool:
	if state == null or not state.can_save():
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_error("Cannot write save file")
		return false
	f.store_string(state.to_json())
	return true


func load_game() -> bool:
	if not has_save():
		return false
	var loaded := GameState.from_json(data, FileAccess.get_file_as_string(SAVE_PATH))
	if loaded == null:
		push_warning("Ignoring unreadable save file")
		return false
	state = loaded
	state.message_logged.emit("Game loaded.")
	new_run_started.emit()
	return true
