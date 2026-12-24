## Automated checks for the map:
##   Godot_console.exe --headless --path . --script res://tests/test_map.gd
## - The hex grid and the coastline must match the browser prototype exactly.
##   (Reference numbers in tests/data/map_reference.json were made from the
##   prototype's own code by tests/tools/make_map_reference.js.)
## - The land inside is our own design, so it is checked for balance instead:
##   mostly plains, a modest share of mountains, plenty of forest, real rivers.
extends SceneTree

var _failures := 0


func _initialize() -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/map_reference.json"))

	# ---- hex grid
	# Our world is the prototype's map with 560 km of ocean added on each side,
	# so its column 0 is our column 56 and its pixel 0 our pixel 196.
	var extra_cols := int(WorldMap.WEST_OCEAN_KM / HexGrid.WIDTH)
	var extra_px := roundi(WorldMap.WEST_OCEAN_KM * WorldMap.PIXELS_PER_KM)
	var old_cols := int(ref.hex_cols)
	_check(HexGrid.COLS * HexGrid.WIDTH == WorldMap.WIDTH_KM and HexGrid.ROWS == ref.hex_rows,
			"hex grid is %d x %d and closes up around the world" % [HexGrid.COLS, HexGrid.ROWS])
	var hex_errors := 0
	for s: Dictionary in ref.hexes:
		var old := int(s.hex)
		if HexGrid.hex_at(s.x + WorldMap.WEST_OCEAN_KM, s.y) != old / old_cols * HexGrid.COLS + old % old_cols + extra_cols:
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
			if n >= 0 and (absf(Globe.distance(HexGrid.center(n), c) - HexGrid.WIDTH) > 0.001
					or HexGrid.neighbour(n, (dir + 3) % 6) != id):
				neighbour_errors += 1
	_check(round_trip_errors == 0, "the centre of each hex is inside that hex")
	_check(neighbour_errors == 0, "neighbours are 10 km apart and point back")
	var last := 100 * HexGrid.COLS + HexGrid.COLS - 1
	_check(HexGrid.neighbour(last, 0) == 100 * HexGrid.COLS, "the hex east of the last column is column 0")
	_check(HexGrid.hex_at(-3.0, 1000.0) == HexGrid.hex_at(WorldMap.WIDTH_KM - 3.0, 1000.0),
			"a point past the west edge is on the east side")
	_check(is_equal_approx(Globe.distance(Vector2(100, 500), Vector2(WorldMap.WIDTH_KM - 100, 500)), 200.0),
			"distances go the short way around the world")

	# ---- build the map (ignoring any cache, in a folder of its own)
	WorldMap.cache_dir = "user://map_cache_test"
	var world := WorldMap.new()
	world.generate_now(false)
	print("      map built in %.1f s: %s" % [world.seconds_taken(), world.timings])

	# ---- coastline: same as the prototype
	var sea_errors := 0
	var land_errors := 0
	for s: Dictionary in ref.samples:
		var i := int(s.py) * WorldMap.IMAGE_WIDTH + int(s.px) + extra_px
		var h := world.heights[i]
		if s.h < WorldMap.SEA_LEVEL and absf(h - s.h) > 1e-5:
			sea_errors += 1
		if (s.h >= WorldMap.SEA_LEVEL) != (h >= WorldMap.SEA_LEVEL):
			land_errors += 1
	_check(sea_errors == 0, "sea depths match the prototype (%d wrong)" % sea_errors)
	_check(land_errors == 0, "land and sea match the prototype at %d pixels (%d wrong)" % [ref.samples.size(), land_errors])
	var land_hexes := 0
	var new_land := 0
	var join_land := 0
	for id in HexGrid.COUNT:
		if not world.hex_land[id]:
			continue
		var col := HexGrid.col_of(id) - extra_cols
		if col >= 0 and col < old_cols:
			land_hexes += 1
		else:
			new_land += 1
		if HexGrid.center(id).x < 200.0 or HexGrid.center(id).x > WorldMap.WIDTH_KM - 200.0:
			join_land += 1
	# (A few coast hexes fall exactly between two pixels and may round the other way.)
	_check(absi(land_hexes - int(ref.land_hexes)) <= 10, "land hexes: %d (prototype %d), plus %d past its old edges" % [
			land_hexes, ref.land_hexes, new_land])
	_check(join_land == 0, "open ocean where the world joins up (%d land hexes)" % join_land)
	# No visible step in the sea floor where the last column meets the first.
	var worst_step := 0.0
	for py in WorldMap.IMAGE_HEIGHT:
		worst_step = maxf(worst_step, absf(world.heights[py * WorldMap.IMAGE_WIDTH]
				- world.heights[(py + 1) * WorldMap.IMAGE_WIDTH - 1]))
	_check(worst_step < 0.01, "the sea floor joins up smoothly (biggest step %.4f)" % worst_step)

	# ---- terrain balance
	var counts := PackedInt32Array()
	counts.resize(WorldMap.TERRAIN_NAMES.size())
	for t in world.terrain:
		counts[t] += 1
	var land := 0
	for t in range(WorldMap.Terrain.BEACH, WorldMap.TERRAIN_NAMES.size()):
		land += counts[t]
	var share := func(t: int) -> float: return 100.0 * counts[t] / land
	var line := "     "
	for t in range(WorldMap.Terrain.BEACH, WorldMap.TERRAIN_NAMES.size()):
		line += " %s %.1f%%" % [WorldMap.TERRAIN_NAMES[t], share.call(t)]
	print(line)
	_check(share.call(WorldMap.Terrain.PLAINS) >= 40.0, "plains are at least 40% of the land")
	var high: float = share.call(WorldMap.Terrain.MOUNTAINS) + share.call(WorldMap.Terrain.PEAKS)
	_check(high >= 3.0 and high <= 15.0, "mountains and peaks are 3-15%% of the land (%.1f%%)" % high)
	var forest: float = share.call(WorldMap.Terrain.FOREST)
	_check(forest >= 15.0 and forest <= 40.0, "forest is 15-40%% of the land (%.1f%%)" % forest)

	# No seams: a seam is a sudden step in height, much steeper than the slope
	# on either side of it, and shows as a hard line like a little cliff.
	# A few are expected on the sharpest mountain crests.
	var steps := 0
	var w := WorldMap.IMAGE_WIDTH
	for py in WorldMap.IMAGE_HEIGHT:
		for px in range(1, w - 2):
			var i := py * w + px
			var h0 := world.heights[i - 1]
			var h1 := world.heights[i]
			var h2 := world.heights[i + 1]
			var h3 := world.heights[i + 2]
			if minf(minf(h0, h1), minf(h2, h3)) < WorldMap.SEA_LEVEL:
				continue
			var step := absf(h2 - h1)
			if step > 0.02 and step > 3.0 * maxf(absf(h1 - h0), absf(h3 - h2)):
				steps += 1
	_check(steps < 100, "no seams in the land (%d sudden steps, all on sharp crests is fine)" % steps)

	# ---- rivers
	_check(world.rivers.size() >= 20, "%d rivers" % world.rivers.size())
	var bad_ends := 0
	var wet_points := 0
	var all_points := 0
	for r: Dictionary in world.rivers:
		var pts: PackedVector2Array = r.points
		var end := pts[pts.size() - 1]
		# A river must end in the sea or on another river.
		var ok := not world.is_land_at(end.x, end.y) or _near_another_river(world, r, end)
		if not world.is_land_at(end.x, end.y):
			ok = true
		else:
			var next_hex := HexGrid.hex_at(end.x, end.y)
			for dir in 6:
				var n := HexGrid.neighbour(next_hex, dir)
				if n >= 0 and not world.hex_land[n]:
					ok = true
		if not ok:
			bad_ends += 1
		all_points += pts.size()
		for i in range(0, pts.size() - 1):
			if not world.is_land_at(pts[i].x, pts[i].y):
				wet_points += 1
	_check(bad_ends == 0, "every river ends at the sea or joins another river (%d do not)" % bad_ends)
	# Smoothing can cut a corner of the coast near a river mouth, so allow a few.
	_check(wet_points < all_points * 2 / 100, "rivers run over land (%d of %d points in the sea)" % [wet_points, all_points])

	# ---- cache
	var cached := WorldMap.new()
	cached.generate_now(true)
	_check(cached.loaded_from_cache and cached.heights == world.heights
			and cached.terrain == world.terrain and cached.rivers.size() == world.rivers.size(),
			"cache loads the same map in %.2f s" % cached.seconds_taken())

	print("ALL PASSED" if _failures == 0 else "%d FAILED" % _failures)
	quit(1 if _failures else 0)


func _near_another_river(world: WorldMap, river: Dictionary, p: Vector2) -> bool:
	for other: Dictionary in world.rivers:
		if other == river:
			continue
		for q in other.points:
			if q.distance_to(p) < 0.01:
				return true
	return false


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failures += 1
