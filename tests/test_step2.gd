## Automated check for step 2: does the Godot map match the browser prototype?
##   Godot_console.exe --headless --path . --script res://tests/test_step2.gd
## The reference numbers in tests/data/map_reference.json were made from the
## prototype's own code by tests/tools/make_map_reference.js.
extends SceneTree

var _failures := 0


func _initialize() -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/map_reference.json"))

	# Hex grid size and lookups.
	_check(HexGrid.COLS == ref.hex_cols and HexGrid.ROWS == ref.hex_rows,
			"hex grid is %d x %d" % [HexGrid.COLS, HexGrid.ROWS])
	var hex_errors := 0
	for s: Dictionary in ref.hexes:
		if HexGrid.hex_at(s.x, s.y) != int(s.hex):
			hex_errors += 1
	_check(hex_errors == 0, "hex_at matches the prototype at %d points (%d wrong)" % [ref.hexes.size(), hex_errors])

	var round_trip_errors := 0
	var neighbour_errors := 0
	for id in range(0, HexGrid.COUNT, 97):
		var c := HexGrid.center(id)
		if HexGrid.hex_at(c.x, c.y) != id:
			round_trip_errors += 1
		for dir in 6:
			var n := HexGrid.neighbour(id, dir)
			# Each neighbour's centre is exactly one hex width away,
			# and the opposite direction leads back.
			if n >= 0 and (absf(HexGrid.center(n).distance_to(c) - HexGrid.WIDTH) > 0.001
					or HexGrid.neighbour(n, (dir + 3) % 6) != id):
				neighbour_errors += 1
	_check(round_trip_errors == 0, "the centre of each hex is inside that hex")
	_check(neighbour_errors == 0, "neighbours are 10 km apart and point back")

	# Generate the whole map with worker threads (ignoring any cache).
	var world := WorldMap.new()
	world.generate_now(false)
	print("      map generated in %.1f s" % world.seconds_taken())

	var height_errors := 0
	var colour_errors := 0
	for s: Dictionary in ref.samples:
		var i := int(s.py) * WorldMap.IMAGE_WIDTH + int(s.px)
		if absf(world.heights[i] - s.h) > 1e-5:
			height_errors += 1
		var got := world.image_bright.get_pixel(int(s.px), int(s.py))
		var want := Color8(int(s.rgb[0]), int(s.rgb[1]), int(s.rgb[2]))
		if absf(got.r - want.r) + absf(got.g - want.g) + absf(got.b - want.b) > 3.5 / 255.0:
			colour_errors += 1
	_check(height_errors == 0, "heights match the prototype at %d pixels (%d wrong)" % [ref.samples.size(), height_errors])
	_check(colour_errors == 0, "colours match the prototype at %d pixels (%d wrong)" % [ref.samples.size(), colour_errors])

	var land_pixels := 0
	for h in world.heights:
		if h >= WorldMap.SEA_LEVEL:
			land_pixels += 1
	_check(absi(land_pixels - int(ref.land_pixels)) < 1500,
			"land pixels: %d (prototype %d)" % [land_pixels, ref.land_pixels])
	var land_hexes := 0
	for v in world.hex_land:
		land_hexes += v
	_check(land_hexes == int(ref.land_hexes), "land hexes: %d (prototype %d)" % [land_hexes, ref.land_hexes])

	# A second WorldMap should now load the saved cache, quickly and identically.
	var cached := WorldMap.new()
	cached.generate_now(true)
	_check(cached.loaded_from_cache and cached.heights == world.heights,
			"cache loads the same map in %.2f s" % cached.seconds_taken())

	print("ALL PASSED" if _failures == 0 else "%d FAILED" % _failures)
	quit(1 if _failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failures += 1
