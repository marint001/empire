## Earth: loads the land of the real Earth into a WorldMap.
##
## The land comes ready-made from open data (heights: NOAA's ETOPO 2022; coasts,
## lakes, rivers and land cover: Natural Earth): tools/import_earth.py turns it
## into the files in data/earth. Resources are in data/earth/resources.json.
##
## The map is "flat": every degree is 111 km, east to west too, so the far north
## and south are drawn wider than they are.
class_name Earth

const FOLDER := "res://data/earth/"
## Latitude of the upper edge of the map.
const NORTH := 83.9
## How much water a river carries, by its rank in Natural Earth (0: the Amazon).
const FLOWS := [2200.0, 1600.0, 1100.0, 750.0, 480.0, 320.0, 210.0, 150.0]
## Heights of the names of mountain ranges matter only for hills and up.
const DEPOSITS := {"oil": WorldMap.Deposit.OIL, "coal": WorldMap.Deposit.COAL, "ore": WorldMap.Deposit.ORE,
		"uranium": WorldMap.Deposit.URANIUM, "rubber": WorldMap.Deposit.RUBBER}


## A place on the map, in km.
static func place(latitude: float, longitude: float) -> Vector2:
	var per_degree := WorldMap.WIDTH_KM / 360.0
	return Vector2(fposmod((longitude + 180.0) * per_degree, WorldMap.WIDTH_KM), (NORTH - latitude) * per_degree)


## Latitude and longitude of a place.
static func coordinates(at: Vector2) -> Vector2:
	var per_degree := WorldMap.WIDTH_KM / 360.0
	return Vector2(NORTH - at.y / per_degree, at.x / per_degree - 180.0)


## How much land a hex of each row really is, in millions of km²: the map draws
## every degree 111 km wide, but in the far north they are narrow.
static func row_areas() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for row in HexGrid.ROWS:
		var latitude := NORTH - row * HexGrid.ROW_SPACING / (WorldMap.WIDTH_KM / 360.0)
		out.append(HexGrid.WIDTH * HexGrid.ROW_SPACING * maxf(cos(deg_to_rad(latitude)), 0.0) / 1.0e6)
	return out


## Fill in the map. Runs on another thread; false if a file is missing.
static func fill(world: WorldMap) -> bool:
	var wide := WorldMap.IMAGE_WIDTH
	var high := WorldMap.IMAGE_HEIGHT
	world.image_bright = Image.new()
	if world.image_bright.load_webp_from_buffer(FileAccess.get_file_as_bytes(FOLDER + "picture.bin")) != OK \
			or world.image_bright.get_size() != Vector2i(wide, high):
		push_error("The picture of the Earth is missing or has another size than the map")
		return false
	world.image_bright.convert(Image.FORMAT_RGB8)
	world.heights = EarthLand.heights(_unpacked("heights.bin", wide * high * 2), wide, high)
	world.terrain = _unpacked("kinds.bin", wide * high)
	if world.heights.is_empty() or world.terrain.size() != wide * high:
		push_error("The land of the Earth is missing or has another size than the map")
		return false
	var hexes := {"width": HexGrid.WIDTH, "row": HexGrid.ROW_SPACING, "cols": HexGrid.COLS, "rows": HexGrid.ROWS}
	world.hex_terrain = EarthLand.at_hexes(world.terrain, wide, high, WorldMap.PIXELS_PER_KM, hexes)
	world.hex_land = EarthLand.translate(world.hex_terrain, _table(func(kind: int) -> int:
			return 0 if kind == WorldMap.Terrain.DEEP_SEA or kind == WorldMap.Terrain.SHALLOW_SEA else 1))
	world.hex_deposits = EarthLand.translate(world.hex_terrain, _table(func(kind: int) -> int:
			match kind:
				WorldMap.Terrain.FOREST, WorldMap.Terrain.JUNGLE:
					return WorldMap.Deposit.FOREST
				WorldMap.Terrain.PLAINS:
					return WorldMap.Deposit.FARMLAND
			return 0))
	_place_deposits(world)
	var lines: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "lines.json"))
	_place_rivers(world, lines.rivers)
	_name_ranges(world, lines.ranges)
	return true


static func _unpacked(file: String, size: int) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FOLDER + file).decompress(size, FileAccess.COMPRESSION_DEFLATE)


static func _table(what: Callable) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(256)
	for i in 256:
		out[i] = what.call(i)
	return out


static func _place_deposits(world: WorldMap) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "resources.json"))
	var rng := RandomNumberGenerator.new()
	for key: String in DEPOSITS:
		var number := 0
		for field: Array in data[key]:
			number += 1
			rng.seed = hash([key, field[0], number])
			var middle := place(field[1], field[2])
			for h in hexes_around(middle, field[3]):
				# Fewer towards the edge of the field.
				var out := Globe.distance(HexGrid.center(h), middle) / float(field[3])
				if world.hex_land[h] and rng.randf() < float(field[4]) * 1.5 * (1.0 - out * out):
					world.hex_deposits[h] |= DEPOSITS[key]


## The hexes whose middle lies within so many km.
static func hexes_around(middle: Vector2, km: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for row in range(maxi(0, floori((middle.y - km) / HexGrid.ROW_SPACING)), mini(HexGrid.ROWS - 1, ceili((middle.y + km) / HexGrid.ROW_SPACING)) + 1):
		for col in range(floori((middle.x - km) / HexGrid.WIDTH) - 1, ceili((middle.x + km) / HexGrid.WIDTH) + 1):
			var h := row * HexGrid.COLS + posmod(col, HexGrid.COLS)
			if Globe.distance(HexGrid.center(h), middle) <= km:
				out.append(h)
	return out


static func _place_rivers(world: WorldMap, list: Array) -> void:
	world.hex_flow.resize(HexGrid.COUNT)
	world.hex_flow.fill(0.0)
	world.rivers = []
	for river: Dictionary in list:
		var flow: float = FLOWS[mini(int(river.rank), FLOWS.size() - 1)]
		var points := PackedVector2Array()
		var flows := PackedFloat32Array()
		for p: Array in river.points:
			var at := Vector2(p[0], p[1])
			if not points.is_empty():
				# Every hex on the way.
				var way := at - points[-1]
				for i in ceili(way.length() / 6.0) + 1:
					var on := points[-1] + way * minf(1.0, i * 6.0 / maxf(way.length(), 0.1))
					var h := HexGrid.hex_at(on.x, on.y)
					if h >= 0:
						world.hex_flow[h] = maxf(world.hex_flow[h], flow)
			points.append(at)
			flows.append(flow)
		world.rivers.append({"points": points, "flows": flows})


static func _name_ranges(world: WorldMap, list: Array) -> void:
	world.shaper.ranges.clear()
	for each: Dictionary in list:
		var r := TerrainShaper.MountainRange.new()
		r.name = each.name
		r.width = each.width
		r.rank = int(each.rank)
		for p: Array in each.points:
			r.points.append(Vector2(p[0], p[1]))
		world.shaper.ranges.append(r)
