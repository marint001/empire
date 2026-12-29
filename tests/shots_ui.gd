## Takes pictures of the windows, with a ready-made situation behind them. Needs
## a screen (no --headless):
##   godot --path . --script res://tests/shots_ui.gd -- folder part
## The parts, which can run at the same time: "start" (the start screen), "play"
## (a war: the unit card, a stack), "sandbox" (all its pages), "theaters", and
## "desk" (the pages of the command bar), "windows" (economy, production, research, diplomacy, the menu). "late"
## measures the late game with 10,000 units, and "huge" (with --map=three behind it)
## 30,000 units, "attack" the stutter when a full attack is ordered: alone, and with --disable-vsync. "coarse" needs --map=coarse,
## and "earth" (the names of the countries and towns) --map=earth.
extends SceneTree
# (Naming classes such as UnitLayer here would load them before the autoloads.)

const SITUATIONS := {"play": "border_war", "sandbox": "modern_war", "theaters": "zones", "windows": "modern_war", "desk": "modern_war", "late": "late_game", "air": "air_war", "sea": "border_war", "huge": "huge_war", "attack": "late_game", "coarse": "border_war"}

var _main: Node
var _folder := ""


func _initialize() -> void:
	SaveGame.folder = "user://saves_test_shots"
	GameSettings.path = "user://settings_test_shots.cfg"
	var part := OS.get_cmdline_user_args()[1]
	Situations.wanted = SITUATIONS.get(part, "")
	if part == "earth":
		Starts.wanted = {"start": "1939", "country": "France"}
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(title: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join("ui_%s.png" % title))


## Aircraft that hold, fight with guns, and fight with missiles: eight moments
## of each, side by side.
func _air(clock: Node) -> void:
	var army: Army = _main.army
	var politics: PoliticalMap = _main.politics
	var me := army.player
	var foe: int = 0
	for c in politics.country_list():
		if politics.at_war(me, c.id):
			foe = c.id
	army.units = army.units.filter(func(u: Unit) -> bool: return u.domain != "air")
	army.units_changed()
	var at: Vector2 = politics.capital_of(me).position + Vector2(-60, 40)
	for scene: Array in [["hold", "fighter_prop", 0.0, 2.2], ["guns", "fighter_prop", 60.0, 2.2], ["missiles", "fighter_wire", 78.0, 2.2]]:
		var made: Array[Unit] = []
		for side: int in ([me, foe] if scene[2] > 0.0 else [me]):
			for i in 2:
				var u := army.add_unit(scene[1], side, at + Vector2(scene[2], 0) * int(side == foe))
				u.base = army.air.airfields(side)[0]
				u.fuel_km = 1.0e6
				u.stance = Unit.Stance.DEFEND
				u.flying = true
				u.mission = "patrol"
				u.aim = u.position
				made.append(u)
		_main._select([made[0]] as Array[Unit])
		_main.camera.set_zoom_level(scene[3])
		_main.camera.go_to(at + Vector2(scene[2] / 2.0, 0))
		clock.set_speed(1)
		await create_timer(1.5).timeout
		var sheet := Image.create(1600, 900, false, Image.FORMAT_RGBA8)
		for i in 8:
			await create_timer(0.55).timeout
			await RenderingServer.frame_post_draw
			var all_of_it := root.get_texture().get_image()
			all_of_it.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(all_of_it, Rect2i(600, 225, 400, 450), Vector2i(i % 4 * 400, i / 4 * 450))
		sheet.save_png(_folder.path_join("ui_air_%s.png" % scene[0]))
		await _shot("air_%s_all" % scene[0])
		for u in made:
			u.alive = false
		army.units = army.units.filter(func(u: Unit) -> bool: return u not in made)
		army.units_changed()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_folder = args[0]
	var part := args[1]
	while not _main._map_shown:
		await process_frame
	await _frames(10)
	if part == "start":
		await _shot("start_new")
		_main.start_screen._new_page.visible = false
		_main.start_screen._test_page.visible = true
		await _shot("start_test")
		quit()
		return
	var clock: Node = root.get_node("GameClock")
	await _frames(20)
	match part:
		"play":
			clock.set_speed(5)
			await _frames(150)
			clock.set_paused(true)
			var army: Army = _main.army
			var mine := army.of_side(1).filter(func(u: Unit) -> bool: return u.line == "tank")
			_main._select([mine[0]] as Array[Unit])
			_main.camera.set_zoom_level(2.2)
			_main.camera.go_to(mine[0].position)
			await _shot("play_one")
			var at: Vector2 = _main.map_view.units.drawn_at(mine[0])
			var stack: Array[Unit] = _main.map_view.units.stack_near(at)
			_main._select(stack)
			await _shot("play_stack")
			_main.set_process(false)  # or the window next to the mouse closes again
			_main.unit_tip.show_units([mine[0]] as Array[Unit], Vector2(480, 300))
			await _shot("tip_one")
			var foe: Unit = null
			for u in army.units:
				if u.side == 2 and u.visible and u.mobile:
					foe = u
			_main.unit_tip.show_units(_main.map_view.units.stack_near(_main.map_view.units.drawn_at(foe)) if foe != null else mine.slice(0, 4), Vector2(480, 300))
			await _shot("tip_foe")
			_main.set_process(true)
			_main._select([] as Array[Unit])
			_main.set_map_mode(2)
			_main.camera.set_zoom_level(0.4)
			await _shot("play_far")
		"sandbox":
			_main.show_sandbox(true)
			var sheet := Image.create(1800, 1320, false, Image.FORMAT_RGBA8)  # its eight pages side by side
			_main._select(_main.army.of_side(1).slice(0, 3))
			for i in 8:
				_main.sandbox_panel._page_buttons[i].button_pressed = true
				_main.sandbox_panel.show_page(i)
				await _frames(6)
				await RenderingServer.frame_post_draw
				var all_of_it := root.get_texture().get_image()
				all_of_it.convert(Image.FORMAT_RGBA8)
				sheet.blit_rect(all_of_it, Rect2i(0, 44, 450, 660), Vector2i(i % 4 * 450, i / 4 * 660))
			sheet.save_png(_folder.path_join("ui_sandbox.png"))
			_main.sandbox_panel.show_page(0)
			_main.jump_ahead(3)
			await _shot("jump")
		"theaters":
			_main.show_zones(true)
			_main.theater_panel.pick(_main.camera.position)
			var at: Vector2 = _main.camera.position
			_main.tools.set_measuring(true)
			for step: Vector2 in [Vector2(-60, -40), Vector2(80, -90), Vector2(170, 20)]:
				_main.tools.click(at + step)
			await _shot("theaters_near")
			_main.tools.set_measuring(false)
			_main.theater_panel.theater = 1
			_main.theater_panel.whole = true
			_main.army_ai.alerts.theaters.set_envoys(1, 1, 2)
			_main.army_ai.alerts.theaters.set_theater(1, 1, 3)
			_main.army_ai.alerts.theaters.set_theater(1, 0, 0)
			_main.camera.set_zoom_level(0.45)
			await _shot("theaters_far")
		"earth":
			var home: Vector2 = _main.politics.countries[_main.player].capital_position
			clock.set_paused(true)
			for closer: float in [0.3, 0.55, 1.0, 2.6]:
				_main.camera.set_zoom_level(closer)
				_main.show_on_map(home)
				await _shot("earth_%d" % roundi(closer * 10.0))
			_main.set_map_mode(1)
			_main.camera.set_zoom_level(0.4)
			await _shot("earth_political")
		"desk":
			# Every page of the command bar.
			clock.set_speed(5)
			await _frames(150)
			clock.set_paused(true)
			for id: String in _main.command_bar.pages:
				_main.open_page(id)
				await _shot("desk_" + id)
			_main.open_page("land")
			for news: Array in [["18th Infantry Div destroyed.", "bad"], ["Kingsferry captured by Ostrevia.", "bad"], ["2nd Tank Brigade has no fuel left.", "bad"]]:
				_main._hear(news[0], news[1], "forces")
			_main.notices.show_list("forces")
			await _shot("desk_news")
			_main.notices.show_list("")
			var army: Army = _main.army
			_main._click(_main.politics.capital_of(army.player).position, false)
			await _shot("desk_city")
			_main._select(army.of_side(army.player).slice(0, 12))
			await _shot("desk_many")
			_main.command_bar.fold(true)
			await _shot("desk_hidden")
		"late", "huge":
			# (Speed and, at the highest, what counts more: see GameSettings.)
			for round: Array in [[0, 14], [1, 14], [10, 14], [100, 24], [100, 14], [100, 8]]:
				var speed: int = round[0]
				GameSettings.frame_budget = round[1]
				if speed == 0:
					clock.set_paused(true)
				else:
					clock.set_speed(speed)
				await _frames(30)
				var times := PackedFloat64Array()
				var began := Time.get_ticks_usec()
				var last := began
				var sim: float = clock.sim_time
				while last - began < 4000000:
					await process_frame
					var now := Time.get_ticks_usec()
					times.append((now - last) / 1000.0)
					last = now
				times.sort()
				print("%d units, %4dx (%d ms for the clock), really %.0fx: %4.0f fps, 1 frame in 100 over %.1f ms, slowest %.1f ms" % [
						_main.army.units.size(), speed, round[1], (clock.sim_time - sim) / ((last - began) / 1.0e6),
						times.size() / ((last - began) / 1.0e6), times[times.size() * 99 / 100], times[-1]])
			await _shot(part)
		"attack":
			# The stutter when the player orders a full attack.
			clock.set_speed(1)
			await _frames(30)
			var slow: Array[float] = []
			var at := Time.get_ticks_usec()  # the click counts too
			_main._set_alert("land", 3)
			for i in 300:
				await process_frame
				slow.append((Time.get_ticks_usec() - at) / 1000.0)
				at = Time.get_ticks_usec()
			slow.sort()
			print("full attack: the slowest frames took %.0f, %.0f and %.0f ms, half of them under %.1f" % [slow[-1], slow[-2], slow[-3], slow[150]])
		"coarse":
			clock.set_speed(5)
			await _frames(120)
			clock.set_paused(true)
			await _shot("coarse_near")
			_main.camera.set_zoom_level(0.3)
			_main.set_map_mode(1)
			await _shot("coarse_far")
		"air":
			await _air(clock)
		"sea":
			var politics: PoliticalMap = _main.politics
			var me: int = _main.player
			var port: Dictionary = _main.army.sea_lanes.ports.filter(func(p: Dictionary) -> bool: return SeaLanes.holder(p) == me)[0]
			_main._select([] as Array[Unit])
			_main.camera.set_zoom_level(0.3)
			_main.camera.go_to(port.at)
			await _shot("sea_far")
			_main.camera.set_zoom_level(1.6)
			politics.waters.claim(2, politics.waters.near(MovementGrid.centre(port.dock), 40.0))
			await _shot("sea_near")
			_main.camera.set_zoom_level(0.5)
			_main.set_map_mode(1)
			await _shot("sea_political")
		"windows":
			for which: String in ["economy", "production", "research", "diplomacy", "government"]:
				_main.toggle_window(which)
				await _shot(which)
				_main.toggle_window(which)
			_main.menu.open()
			await _shot("menu")
	quit()
