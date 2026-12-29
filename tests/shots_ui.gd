## Takes pictures of the windows, with a ready-made situation behind them. Needs
## a screen (no --headless):
##   godot --path . --script res://tests/shots_ui.gd -- folder part
## The parts, which can run at the same time: "start" (the start screen), "play"
## (a war: the unit card, a stack), "sandbox" (all its pages), "theaters", and
## "windows" (economy, production, research, diplomacy, the menu). "late"
## measures the late game with 10,000 units: alone, and with --disable-vsync.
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
	await _frames(6)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join("ui_%s.png" % title))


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
	_main.begin_situation({"play": "border_war", "sandbox": "modern_war", "theaters": "zones", "windows": "modern_war", "late": "late_game"}[part])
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
			_main.show_dock(_main.sandbox_panel)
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
			_main.show_dock(_main.theater_panel)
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
		"late":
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
			await _shot("late")
		"windows":
			for which: String in ["economy", "production", "research", "diplomacy"]:
				_main.toggle_window(which)
				await _shot(which)
				_main.toggle_window(which)
			_main.menu.open()
			await _shot("menu")
	quit()
