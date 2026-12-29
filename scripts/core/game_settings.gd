## GameSettings: what the player set in the menu under Settings. Kept in a
## small file of its own, so it counts for every game.
class_name GameSettings
extends RefCounted

## The choices for automatic saving, in minutes of play (0: never).
const AUTOSAVE_CHOICES := [0, 5, 10, 20]

## What counts more when the computer cannot keep up with 50x and more: how many
## milliseconds of each frame go to the simulation at most (see GameClock).
const BUDGET_CHOICES := {8: "a smooth picture", 14: "a bit of both", 24: "fast time"}

static var path := "user://settings.cfg"
static var fullscreen := false
static var autosave_minutes := 5
static var show_fps := true
static var frame_budget := 8


## Read the file and use what it says (called once when the game starts).
static func start() -> void:
	var file := ConfigFile.new()
	if file.load(path) == OK:
		fullscreen = bool(file.get_value("display", "fullscreen", false))
		var minutes: Variant = file.get_value("game", "autosave_minutes", 5)
		autosave_minutes = minutes if minutes in AUTOSAVE_CHOICES else 5
		show_fps = bool(file.get_value("display", "show_fps", true))
		var budget: Variant = file.get_value("game", "frame_budget", 8)
		frame_budget = budget if BUDGET_CHOICES.has(budget) else 8
		_map = String(file.get_value("game", "map", ""))
	if fullscreen:
		_set_window()


static var _map := ""


static func set_fullscreen(on: bool) -> void:
	fullscreen = on
	_set_window()
	_write()


static func set_autosave(minutes: int) -> void:
	autosave_minutes = minutes
	_write()


static func set_show_fps(on: bool) -> void:
	show_fps = on
	_write()


## The map (see MapPlan) that the start screen showed last. It is needed before
## start() is called.
static func last_map() -> String:
	var file := ConfigFile.new()
	return String(file.get_value("game", "map", "")) if file.load(path) == OK else ""


static func set_last_map(id: String) -> void:
	_map = id
	_write()


static func set_frame_budget(ms: int) -> void:
	frame_budget = ms
	_write()


## False when the game runs inside the Godot editor's own Game tab, which
## decides the size itself, or without a window (the tests).
static func can_go_fullscreen() -> bool:
	return DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor()


static func _set_window() -> void:
	if can_go_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
				else DisplayServer.WINDOW_MODE_WINDOWED)


static func _write() -> void:
	var file := ConfigFile.new()
	file.set_value("display", "fullscreen", fullscreen)
	file.set_value("display", "show_fps", show_fps)
	file.set_value("game", "autosave_minutes", autosave_minutes)
	file.set_value("game", "frame_budget", frame_budget)
	file.set_value("game", "map", _map)
	file.save(path)
