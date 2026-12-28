## How long does one frame take with many units of the player on the map? The
## clock stands still, so this is only the drawing and the windows (the work of
## the processor, not of the graphics card).
##   godot --headless --path . --script res://tests/bench_frame.gd -- [units]
extends SceneTree
# (Naming classes such as UnitLayer here would load them before the autoloads.)


func _initialize() -> void:
	SaveGame.folder = "user://saves_test_frame"
	GameSettings.path = "user://settings_test_frame.cfg"
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	_run.call_deferred(main)


func _run(main: Node) -> void:
	var args := OS.get_cmdline_user_args()
	var most := args[0].to_int() if args.size() > 0 else 4000
	while not main._map_shown:
		await process_frame
	main.start_screen.choose(1)
	await process_frame
	main.start_screen._begin.pressed.emit()
	var army: Army = main.army
	var politics: PoliticalMap = main.politics
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for f in 10:
		await process_frame
	main.camera.go_to(politics.countries[1].capital_position)
	for count: int in [army.of_side(1).size(), most / 4, most / 2, most]:
		while army.of_side(1).size() < count:
			for k in 50:
				army._add(rng, "infantry", 1, "Division", politics.countries[1].capital_position
						+ Vector2(rng.randf_range(-450, 450), rng.randf_range(-450, 450)))
		for zoom: float in [0.3, 1.0, 2.0]:
			main.camera.set_zoom_level(zoom)
			for f in 5:
				await process_frame
			var t0 := Time.get_ticks_usec()
			var frames := 0
			while frames < 60 and Time.get_ticks_usec() - t0 < 4000000:
				await process_frame
				frames += 1
			var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
			t0 = Time.get_ticks_usec()
			main.map_view.units._layout(0.016)
			print("%5d own units, zoom %.1f: %6.1f ms a frame (%.0f fps at most), of it stacking %.1f ms" % [
					army.of_side(1).size(), zoom, ms, 1000.0 / ms, (Time.get_ticks_usec() - t0) / 1000.0])
	quit()

