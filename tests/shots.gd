## Takes pictures of the map with all sorts of units on it, and measures real
## frames per second with many units. Needs a screen (no --headless):
##   godot --path . --disable-vsync --script res://tests/shots.gd -- folder part [units]
## The parts: "look" (every kind of unit), "front" (two armies, hex by hex),
## "town" (the capital, with its roads and buildings), "border",
## "speed" (the view stands still) and "play" (all units march). The first four
## can run at the same time; the others need the computer for themselves.
extends SceneTree
# (Naming classes such as UnitLayer here would load them before the autoloads.)

var _main: Node
var _folder := ""


func _initialize() -> void:
	SaveGame.folder = "user://saves_test_shots"
	GameSettings.path = "user://settings_test_shots.cfg"
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(title: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join(title + ".png"))


func _speed(what: String, zoom: float) -> void:
	_main.camera.set_zoom_level(zoom)
	var view := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await _frames(30)
	var t0 := Time.get_ticks_usec()
	var frames := 0
	var card := 0.0
	while Time.get_ticks_usec() - t0 < 2000000:
		await process_frame
		frames += 1
		card += RenderingServer.viewport_get_measured_render_time_gpu(view)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
	print("%s, zoom %.2f: %6.2f ms a frame, %.0f fps (graphics card %.2f ms)" % [what, zoom, ms, 1000.0 / ms, card / frames])


func _new(kind: String, side: int, at: Vector2) -> Unit:
	var u: Unit = _main.army.types.make(kind, side, "%s %d" % [kind.capitalize(), _main.army.units.size()], at)
	u.id = 100000 + _main.army.units.size()
	_main.army.units.append(u)
	return u


## Two armies face each other, hex by hex, and in some places in the same hex.
func _front(middle: Vector2) -> void:
	var clock_time: float = _main.army.time
	for i in 12:
		for row in 4:
			var h := HexGrid.hex_at(middle.x - 60.0 + 10.0 * i + 5.0 * (row % 2), middle.y + HexGrid.ROW_SPACING * row)
			var at := HexGrid.center(h) + Vector2(1.5, -1.0)
			var side := 1 if row < 2 else 2
			for k in [1, 4, 2, 3, 9, 1][(i + row) % 6]:
				var u := _new(["infantry", "tank_main", "cavalry", "artillery", "infantry_apc"][(i * 2 + row) % 5], side, at)
				u.strength = 100.0 - (i * 17 + k * 31) % 90
				u.visible = true
				u.seen = true
				u.last_hit = clock_time if row in [1, 2] and i % 4 == 1 else -1.0e9
			if row == 1 and i % 3 == 0:
				var foe := _new("infantry", 2, at + Vector2(-3, 0))
				foe.visible = true
				foe.seen = true
				if i == 6:
					for wing in 3:
						_new("fighter_prop", 1, at)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_folder = args[0]
	var part := args[1] if args.size() > 1 else "look"
	var most := args[2].to_int() if args.size() > 2 else 4000
	while not _main._map_shown:
		await process_frame
	_main.start_screen.choose(1)
	await process_frame
	_main.start_screen._begin.pressed.emit()
	await _frames(5)
	# (Not through the tree: this script is compiled before the autoloads.)
	var clock: Node = root.get_node("GameClock")
	clock.set_paused(true)
	var army: Army = _main.army
	var politics: PoliticalMap = _main.politics
	var home: Vector2 = politics.countries[1].capital_position
	var fresh: int = army.units.size()
	if part == "speed":
		for zoom: float in [0.35, 1.0, 2.0]:
			await _speed("a new game", zoom)
	# Every kind of unit, of three countries, in rows south of the capital.
	var kinds: Array = army.types.kinds.keys()
	for side in [1, 2, 3]:
		for i in kinds.size():
			var at := home + Vector2(-330 + 40.0 * (i % 17), 60 + 40.0 * (i / 17) + 120.0 * (side - 1))
			var u := _new(kinds[i], side, at)
			u.visible = i % 7 != 3
			u.seen = true
			u.last_seen = at
			u.facing = 1 if i % 3 > 0 else -1
			u.strength = 100.0 - (i * 13) % 95
			u.ammo = 100.0 - (i * 29) % 100
			u.flying = u.domain == "air" and i % 2 == 0
			u.last_hit = army.time if i % 9 == 4 else -1.0e9
			for more in i % 4:
				var q := _new(kinds[i], side, at)
				q.visible = u.visible
				q.seen = true
				q.last_seen = at
				q.strength = 90.0 - 25.0 * more
				q.flying = u.flying
	_front(home + Vector2(-60, -90))
	army.units_changed()
	for u in army.units:
		u.previous_position = u.position
	var mine: Array[Unit] = []
	mine.assign(army.units.slice(fresh).filter(func(u: Unit) -> bool: return u.side == 1 and u.mobile and u.domain == "land"))
	army.order_group(mine.slice(3, 5), home + Vector2(150, -150))
	army.order_group(mine.slice(3, 5), home + Vector2(100, -250), true)
	await _frames(20)
	army.collect_routes()
	_main._select(mine.slice(3, 6))
	for zoom: float in {"look": [0.9, 1.6, 3.0, 6.0], "front": [0.35, 0.8, 1.3, 1.8, 2.5, 4.0, 6.0, 8.0, 12.0],
			"town": [0.9, 1.3, 2.0, 3.0, 5.0, 8.0, 12.0], "border": [0.35, 0.6, 1.0, 2.0, 4.0, 8.0]}.get(part, []):
		_main.camera.set_zoom_level(zoom)
		_main.camera.go_to(home + ({"look": Vector2(0, 200), "front": Vector2(-25, -80), "town": Vector2(20, -5), "border": Vector2(250, 60)}[part]))
		await _frames(60)
		await _shot("%s_%05.2f" % [part, zoom])
	_main._select([] as Array[Unit])
	if part in ["speed", "play"]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		while army.of_side(1).size() < most:
			for k in 50:
				army._add(rng, ["infantry", "cavalry", "artillery"][k % 3], 1, "Division", home
						+ Vector2(rng.randf_range(-450, 450), rng.randf_range(-450, 450)))
		_main.camera.set_zoom_level(1.0)
		_main.camera.go_to(home)
		for zoom: float in ([0.35, 1.0, 2.0] if part == "speed" else []):
			await _speed("%5d own units" % army.of_side(1).size(), zoom)
			await _shot("many_%.2f" % zoom)
		if part == "play":
			await _play(clock, home)
	quit()


## The game runs, all units march, and all are selected: the worst there is.
func _play(clock: Node, home: Vector2) -> void:
	var army: Army = _main.army
	var all: Array[Unit] = []
	all.assign(army.of_side(1).filter(func(u: Unit) -> bool: return u.mobile and u.domain == "land"))
	for u in all:
		army.order_move(u, home + (u.position - home) * 0.6)
	army.pathfinder.wait_all()
	army.collect_routes()
	_main.camera.set_zoom_level(1.0)
	clock.set_paused(false)
	for speed: int in [1, 10, 100]:
		for chosen: Array[Unit] in [[] as Array[Unit], all]:
			clock.set_speed(speed)
			_main._select(chosen)
			await _frames(20)
			var times := PackedFloat64Array()
			var t0 := Time.get_ticks_usec()
			var last := t0
			while last - t0 < 3000000:
				await process_frame
				var now := Time.get_ticks_usec()
				times.append((now - last) / 1000.0)
				last = now
			var ms := (last - t0) / 1000.0 / times.size()
			times.sort()
			print("%4dx, %4d selected, %4d marching: %6.2f ms a frame, %4.0f fps; 1 frame in 100 takes over %.1f ms, the slowest %.1f" % [
					speed, chosen.size(), all.filter(func(u: Unit) -> bool: return u.is_moving()).size(), ms, 1000.0 / ms,
					times[times.size() * 99 / 100], times[-1]])
			await _shot("play_%d_%d" % [speed, chosen.size()])
