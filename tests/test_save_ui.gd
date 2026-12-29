## Tests for the menu in the real scene: saving, loading, automatic saves, the
## start screen's Continue button and damaged files. Run with:
##   godot --headless --path . --script res://tests/test_save_ui.gd
extends SceneTree

const FOLDER := "user://saves_test_ui"

var _failed := 0
var _errors := ErrorCounter.new()


## Counts every error Godot reports (see test_ui.gd).
class ErrorCounter extends Logger:
	var count := 0
	var mutex := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, _code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		mutex.unlock()
		print("      ERROR seen: ", rationale)


func _initialize() -> void:
	OS.add_logger(_errors)
	SaveGame.folder = FOLDER
	GameSettings.path = "user://settings_test.cfg"
	_clean()
	Starts.wanted = {"country": "3"}
	_run.call_deferred()


# ---------------------------------------------------------------- the real scene

func _run() -> void:
	var clock := root.get_node("GameClock")
	var game: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	current_scene = game
	await _ready_to_play(game)
	_check(SaveGame.list().is_empty() and game.player == 3, "the game that was asked for begins at once")
	clock.set_speed(10)
	await _frames(40)
	var army: Army = game.army
	var u: Unit = army.units.filter(func(q: Unit) -> bool: return q.side == 3 and q.mobile)[0]
	game._select([u] as Array[Unit])
	_key(KEY_ESCAPE)
	await _frames(2)
	_check(game.selected.is_empty() and not game.menu.visible, "Esc clears the selection first")
	_key(KEY_ESCAPE)
	await _frames(2)
	_check(game.menu.visible and clock.paused, "Esc again opens the menu, and time stops")
	clock._unhandled_input(_action("toggle_pause"))
	_check(clock.paused, "Space does nothing behind the menu")
	for page: String in ["save", "load", "settings"]:
		game.menu.open(page)
		await _frames(2)
	GameSettings.set_frame_budget(24)
	GameSettings.frame_budget = 8
	GameSettings.start()
	_check(GameSettings.frame_budget == 24, "smooth picture or fast time: the choice is kept")
	GameSettings.set_frame_budget(8)
	_key(KEY_ESCAPE)
	_check(game.menu.visible and game.menu._title.text == "Menu", "Esc goes back a page")
	_key(KEY_ESCAPE)
	_check(not game.menu.visible and not clock.paused, "and back to the game, which runs on")

	# Save, change things, load.
	u.strength = 61.0
	game.economy.of(3).treasury = 1234.5
	game.camera.go_to(Vector2(1500, 900))
	var t: float = clock.sim_time
	game.menu.open("save")
	game.menu.save_requested.emit("My game")
	_check(FileAccess.file_exists(FOLDER + "/My game.save") and not game.menu.visible, "the menu saves the game")
	await _frames(20)
	u.strength = 10.0
	game.economy.of(3).treasury = 1.0
	game.menu.open("load")
	await _frames(2)
	game.load_game(SaveGame.list()[0])
	game = await _next_game(game)
	_check(game.player == 3 and not game.choosing and clock.paused, "loading brings back the country, paused")
	_check(is_equal_approx(clock.sim_time, t) and clock.speed == 10, "the date and speed are back")
	_check(game.army.unit_by_id(u.id).strength == 61.0 and game.economy.of(3).treasury == 1234.5, "so are the units and the money")
	_check(game.camera.position.distance_to(Vector2(1500, 900)) < 1.0, "and the view")
	clock.set_paused(false)
	await _frames(60)
	_check(clock.sim_time > t, "the loaded game runs")
	game.menu.open("menu")
	await _frames(2)

	# To the start screen, which saves by itself; then Continue.
	game.menu.leave_requested.emit()
	game = await _next_game(game)
	_check(game.choosing and clock.sim_time == 0.0, "Main menu leads to the start screen and a new game")
	_check(game.start_screen.newest.get("auto", false), "leaving saved the game")
	game.menu.open("load", true)
	await _frames(2)
	_key(KEY_ESCAPE)
	_check(not game.menu.visible and clock.paused and clock.locked, "Esc closes the list on the start screen")
	game.start_screen.continue_requested.emit(game.start_screen.newest)
	game = await _next_game(game)
	_check(game.player == 3 and clock.sim_time > t, "Continue goes on where it stopped")

	# A damaged file.
	var path := FOLDER + "/My game.save"
	var bytes := FileAccess.get_file_as_bytes(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes.slice(0, bytes.size() / 2))
	f.close()
	game.load_game(SaveGame.read_header(path))
	await _frames(3)
	_check(game.menu.visible and "damaged" in game.menu._note.text and is_instance_valid(game), "a damaged file is refused, the game stays")
	game.menu.close()

	# Automatic saves take turns.
	for i in 5:
		game._autosave()
		await _frames(2)
	_check(SaveGame.list().filter(func(h: Dictionary) -> bool: return h.auto).size() == SaveGame.AUTOSAVES,
			"only the last %d automatic saves are kept" % SaveGame.AUTOSAVES)
	var memory: Array[int] = []
	for i in 3:
		game.load_game(SaveGame.list()[0])
		game = await _next_game(game)
		memory.append(OS.get_static_memory_usage() / 1048576)
	_check(memory[2] - memory[0] < 40, "loading again and again does not fill the memory: %s MB" % [memory])
	_check(_errors.count == 0, "no errors while saving and loading")
	game.queue_free()
	await _frames(3)
	_clean()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


## Wait until the scene has been replaced by a new one.
func _next_game(old: Node) -> Node:
	var number := old.get_instance_id()
	while current_scene == null or current_scene.get_instance_id() == number:
		await process_frame
	await _ready_to_play(current_scene)
	return current_scene


func _ready_to_play(game: Node) -> void:
	while not game._map_shown:
		await process_frame
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	current_scene._unhandled_input(event)


func _action(action: String) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _clean() -> void:
	if DirAccess.dir_exists_absolute(FOLDER):
		for file in DirAccess.get_files_at(FOLDER):
			DirAccess.remove_absolute(FOLDER.path_join(file))


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
