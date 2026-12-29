## WorldMap: the continent's terrain data, and the code that builds it.
##
## The world wraps around east to west like a globe (see Globe). The land is
## the prototype's 4000 km wide map, with 560 km of ocean added on each side.
## The map is a grid of heights ("heightmap"), 1792 x 910 pixels covering
## 5120 x 2600 km (0.35 pixels per km). Height is a number around 0 to 1:
## below 0.3 is water, and higher numbers are plains, hills, mountains and peaks.
## TerrainShaper decides the heights and colours; RiverGenerator adds rivers.
##
## Building the map is slow in GDScript, so:
## 1. The pixel work is split by rows across all CPU cores with WorkerThreadPool.
## 2. The result is saved to disk (the "cache"). Later launches just load it.
##
## How to use it:
##     var world := WorldMap.new()
##     world.start()                  # begins loading or building
##     # then, once per frame:
##     if world.update(): ...         # returns true when the map is ready
class_name WorldMap
extends RefCounted

# ---------------------------------------------------------------- constants

## Map size in km, set by MapPlan. 1 map unit = 1 km everywhere in the game.
## (5120 km divides evenly into 10 km hexes, 20 km movement cells and pixels,
## so every grid joins up exactly where the world wraps around.)
static var WIDTH_KM := 5120.0
static var HEIGHT_KM := 2600.0
## The continent with its ocean is this wide. A map can have it several times
## around the world (see MapPlan).
const CONTINENT_KM := 5120.0
static var REPEAT := 1
## Ocean added west (and east) of the prototype's map. The prototype's x = 0
## is x = 560 here. The noise functions use the prototype's x, so the
## continent keeps its shape.
const WEST_OCEAN_KM := 560.0
const PROTOTYPE_WIDTH_KM := 4000.0
## Resolution of the heightmap and terrain pictures.
static var PIXELS_PER_KM := 0.35
static var IMAGE_WIDTH := 1792
static var IMAGE_HEIGHT := 910

## Heights below this are water.
const SEA_LEVEL := 0.3

## Change this number whenever the map code changes. Old cached maps with a
## different version are then ignored and the map is built fresh.
## (Editing data/mountain_ranges.json rebuilds the map by itself.)
const GENERATOR_VERSION := 11
## Where finished maps are saved. (test_map.gd uses its own folder, so it can
## rebuild the map while the game or other tests read the normal one.)
static var cache_dir := "user://map_cache"

## The kinds of terrain.
enum Terrain { DEEP_SEA, SHALLOW_SEA, BEACH, PLAINS, FOREST, HILLS, MOUNTAINS, PEAKS, DESERT, JUNGLE, TUNDRA, ICE }
const TERRAIN_NAMES := ["Deep sea", "Shallow sea", "Beach", "Plains", "Forest",
		"Hills", "Mountains", "High peaks", "Desert", "Jungle", "Tundra", "Ice"]

## Natural resources a hex can have, as bit flags (one hex can have several).
## Same bits as the prototype. Facilities need them: an oil well needs OIL,
## a lumber mill FOREST, a farm FARMLAND, and so on (step 6).
enum Deposit { OIL = 1, COAL = 2, ORE = 4, URANIUM = 8, RUBBER = 16, FOREST = 32, FARMLAND = 64 }
const DEPOSIT_NAMES := {Deposit.OIL: "Oil", Deposit.COAL: "Coal", Deposit.ORE: "Metal ore",
		Deposit.URANIUM: "Uranium", Deposit.RUBBER: "Rubber", Deposit.FOREST: "Timber",
		Deposit.FARMLAND: "Farmland"}

## The land "blobs" that shape the continent, from the prototype.
## Each is [centre x, centre y, radius x, radius y, rotation] in km and radians.
## Land is likely inside a blob; noise then roughens every coastline.
const BLOBS := [
	# The main continent: a big core and several lobes around it.
	[1700, 1150, 1100, 700, 0.0], [2500, 1000, 700, 560, 0.3], [1150, 1700, 620, 460, -0.2],
	[2350, 1700, 560, 420, 0.2], [900, 900, 460, 380, 0.0], [1900, 600, 520, 300, 0.1],
	# The Japan-like island arc in the northeast.
	[3330, 520, 290, 105, 0.9], [3520, 770, 230, 100, 1.15], [3660, 1020, 190, 90, 1.35],
	[3150, 330, 150, 70, 0.6],
	# The large archipelago in the southeast.
	[3120, 1950, 170, 90, 0.2], [3360, 2090, 150, 80, -0.3], [3560, 1900, 130, 70, 0.4],
	[3500, 2260, 160, 70, 0.1], [3220, 2300, 120, 60, -0.2], [3760, 2150, 110, 60, 0.5],
	[2960, 2150, 90, 50, 0.0],
	# Scattered islands.
	[480, 620, 150, 90, 0.4], [380, 1900, 140, 80, -0.3], [2050, 250, 150, 70, 0.0],
	[1750, 2380, 170, 80, 0.2], [2800, 2380, 120, 70, 0.0], [2900, 300, 100, 60, 0.3],
	[700, 2250, 110, 60, 0.0], [3800, 1500, 90, 50, 0.2], [250, 1250, 90, 60, 0.0],
]

# ---------------------------------------------------------------- the data

## Height of every heightmap pixel, row by row: index = py * IMAGE_WIDTH + px.
var heights := PackedFloat32Array()
## Terrain kind (a Terrain value) of every heightmap pixel, same order.
var terrain := PackedByteArray()
## The terrain picture. (The fog of war darkens it with a shader, on the
## graphics card, so no darker copies are needed.)
var image_bright: Image
## For every hex id: 1 if its centre is on land, 0 if water.
var hex_land := PackedByteArray()
## For every hex id: its kind of terrain (only on the Earth; see hex_kind()).
var hex_terrain := PackedByteArray()
## For every hex id: how much water flows through it. A river if it is at
## least RiverGenerator.RIVER_MIN_FLOW.
var hex_flow := PackedFloat32Array()
## For every hex id: its natural resources, as Deposit bit flags.
var hex_deposits := PackedByteArray()
## River lines: Dictionaries { points: PackedVector2Array, flows: PackedFloat32Array }.
var rivers: Array = []
## The shaper holds the mountain ranges (their names are shown on the map).
var shaper := TerrainShaper.new()

## True once everything above is filled in.
var ready := false
## A short description of what is happening, for the loading screen.
var status_text := ""
## True if this map was loaded from the cache instead of built.
var loaded_from_cache := false
## How long each stage of building took, for checking performance.
var timings := ""

# ---------------------------------------------------------------- building state

enum _Stage { IDLE, EARTH, COAST, HEIGHTS, RIVERS, COLOURS, DEPOSITS, DONE }
var _stage := _Stage.IDLE
var _task_id := -1
# Worker threads put each finished row here (one slot per row), so no two
# threads ever write to the same place.
var _rows: Array = []
var _rows_done := 0
var _rows_mutex := Mutex.new()
var _river_generator: RiverGenerator
# Stage COAST fills _coast (TerrainShaper.coast_height of every pixel); then
# _inland is worked out from it: 0 at the coast to 255 well inland.
var _coast := PackedFloat32Array()
var _inland := PackedByteArray()
var _started_msec := 0


## Only for MapPlan.
static func set_size(width_km: float, height_km: float, pixels_per_km: float, times: int) -> void:
	WIDTH_KM = width_km
	HEIGHT_KM = height_km
	PIXELS_PER_KM = pixels_per_km
	IMAGE_WIDTH = roundi(width_km * pixels_per_km)
	IMAGE_HEIGHT = roundi(height_km * pixels_per_km)
	REPEAT = times


## A place on the continent as the prototype knew it: its x = 0 is the west
## edge of its map, not of the ocean. All noises use this x.
static func prototype_x(x: float) -> float:
	return fposmod(x, CONTINENT_KM) - WEST_OCEAN_KM


## Begin making the map: load it from the cache, or start building it.
func start() -> void:
	_started_msec = Time.get_ticks_msec()
	status_text = "Loading the map…"
	if MapPlan.is_earth():
		_stage = _Stage.EARTH
		_stage_started_msec = _started_msec
		_task_id = WorkerThreadPool.add_task(Earth.fill.bind(self), true, "Earth")
		return
	if _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_begin_rows_stage(_Stage.COAST)


## Call once per frame. Returns true when the map is ready.
## The heavy work happens on other threads, so the game window stays responsive.
func update() -> bool:
	if ready or _stage == _Stage.IDLE:
		return ready
	match _stage:
		_Stage.COAST:
			status_text = "Drawing the coastline… %d%%" % (100 * _rows_done / IMAGE_HEIGHT)
		_Stage.HEIGHTS:
			status_text = "Shaping the land… %d%%" % (100 * _rows_done / IMAGE_HEIGHT)
		_Stage.RIVERS:
			status_text = "Tracing the rivers…"
		_Stage.COLOURS:
			status_text = "Painting the terrain… %d%%" % (100 * _rows_done / IMAGE_HEIGHT)
		_Stage.DEPOSITS:
			status_text = "Placing resources… %d%%" % (100 * _rows_done / HexGrid.ROWS)

	if _stage == _Stage.EARTH:
		if not WorkerThreadPool.is_task_completed(_task_id):
			return false
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_note_time()
		_finish()
		return true

	if _stage == _Stage.RIVERS:
		if not WorkerThreadPool.is_task_completed(_task_id):
			return false
		WorkerThreadPool.wait_for_task_completion(_task_id)
		hex_flow = _river_generator.hex_flow
		rivers = _river_generator.rivers
		_river_generator = null
		_begin_rows_stage(_Stage.COLOURS)
		return false

	if not WorkerThreadPool.is_group_task_completed(_task_id):
		return false
	# Every group task must be "waited for" once, even when it has finished,
	# so Godot can clean it up. It returns at once here.
	WorkerThreadPool.wait_for_group_task_completion(_task_id)

	if _stage == _Stage.COAST:
		_coast = PackedFloat32Array()
		for row: PackedFloat32Array in _rows:
			_coast.append_array(row)
		_inland = _distance_from_sea(_coast)
		_begin_rows_stage(_Stage.HEIGHTS)
		return false

	if _stage == _Stage.HEIGHTS:
		_coast = PackedFloat32Array()
		_inland = PackedByteArray()
		heights = PackedFloat32Array()
		for row: PackedFloat32Array in _rows:
			heights.append_array(row)
		_rows = []
		# Rivers need the land/sea of each hex, then run as one background task.
		_build_hex_land()
		_note_time()
		_stage = _Stage.RIVERS
		_river_generator = RiverGenerator.new()
		_task_id = WorkerThreadPool.add_task(_river_generator.generate.bind(self), false, "Rivers")
		return false

	if _stage == _Stage.COLOURS:
		# Each row holds its pixel colours and terrain kinds.
		var bright := PackedByteArray()
		terrain = PackedByteArray()
		for row: Array in _rows:
			bright.append_array(row[0])
			terrain.append_array(row[1])
		_rows = []
		image_bright = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, bright)
		_begin_rows_stage(_Stage.DEPOSITS)
		return false

	# Stage DEPOSITS finished: one row of hexes per slot.
	hex_deposits = PackedByteArray()
	for row: PackedByteArray in _rows:
		hex_deposits.append_array(row)
	_rows = []
	_note_time()
	_save_cache()
	_finish()
	return true


## Build the whole map without returning until it is done (used by tests).
func generate_now(use_cache := true) -> void:
	_started_msec = Time.get_ticks_msec()
	if MapPlan.is_earth():
		Earth.fill(self)
		_finish()
		return
	if use_cache and _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_begin_rows_stage(_Stage.COAST)
	# update() moves through the stages by itself; keep checking until done.
	while not update():
		OS.delay_msec(5)


## How long the last start() took, in seconds.
func seconds_taken() -> float:
	return (Time.get_ticks_msec() - _started_msec) / 1000.0


func _begin_rows_stage(stage: _Stage) -> void:
	_note_time()
	_stage = stage
	var rows := HexGrid.ROWS if stage == _Stage.DEPOSITS else IMAGE_HEIGHT
	_rows = []
	_rows.resize(rows)
	_rows_done = 0
	var work: Callable = {_Stage.COAST: _coast_row, _Stage.HEIGHTS: _height_row,
			_Stage.COLOURS: _colour_row, _Stage.DEPOSITS: _deposit_row}[stage]
	# One task per row. Godot hands the rows out to all CPU cores.
	_task_id = WorkerThreadPool.add_group_task(work, rows, -1, false, "Map")


var _stage_started_msec := 0


## Adds how long the stage that just ended took to `timings`.
func _note_time() -> void:
	var now := Time.get_ticks_msec()
	if _stage != _Stage.IDLE:
		timings += "%s %.1f s  " % [_Stage.keys()[_stage].to_lower(), (now - _stage_started_msec) / 1000.0]
	_stage_started_msec = now


func _finish() -> void:
	if hex_land.is_empty():
		_build_hex_land()
	_stage = _Stage.DONE
	ready = true
	status_text = "Map ready"


func _count_row_done() -> void:
	_rows_mutex.lock()
	_rows_done += 1
	_rows_mutex.unlock()


# ---------------------------------------------------------------- row work (on worker threads)
# These only read `shaper` and `heights`, and write only to their own row slot,
# so the threads never get in each other's way.

func _coast_row(py: int) -> void:
	var row := PackedFloat32Array()
	var once := IMAGE_WIDTH / REPEAT
	row.resize(once)
	for px in once:
		row[px] = shaper.coast_height(px / PIXELS_PER_KM, py / PIXELS_PER_KM)
	_rows[py] = _all_around(row)
	_count_row_done()


## The same row of the continent as often as the map has it.
func _all_around(row: PackedFloat32Array) -> PackedFloat32Array:
	var out := row.duplicate()
	for i in REPEAT - 1:
		out.append_array(row)
	return out


func _height_row(py: int) -> void:
	var row := PackedFloat32Array()
	var once := IMAGE_WIDTH / REPEAT
	row.resize(once)
	for px in once:
		var i := py * IMAGE_WIDTH + px
		row[px] = shaper.land_height(px / PIXELS_PER_KM, py / PIXELS_PER_KM,
				_coast[i], _inland[i] / 255.0)
	_rows[py] = _all_around(row)
	_count_row_done()


## For every pixel, roughly how far it is from the sea: 0 at the coast,
## 255 about 30 km or more inland. Done with a trick that is very fast:
## make a black and white land picture, shrink it 8 times (each small pixel
## becomes the average of the land around it) and stretch it back smoothly.
## The result is "how much of the area around here is land", which is about
## half at the coast and rises to all land further inland.
func _distance_from_sea(coast: PackedFloat32Array) -> PackedByteArray:
	var land := PackedByteArray()
	land.resize(coast.size())
	for i in coast.size():
		land[i] = 255 if coast[i] >= SEA_LEVEL else 0
	var img := Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_L8, land)
	# Halving three times with smoothing averages each 8 x 8 block (about 23 km).
	for k in 3:
		img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_BILINEAR)
	img.resize(IMAGE_WIDTH, IMAGE_HEIGHT, Image.INTERPOLATE_CUBIC)
	var blurred := img.get_data()
	# Turn "share of land around" into 0 (coast, about half land) .. 255 (inland).
	for i in blurred.size():
		blurred[i] = clampi(roundi((blurred[i] - 120) * 255.0 / (245 - 120)), 0, 255) if land[i] else 0
	return blurred


func _colour_row(py: int) -> void:
	var bright := PackedByteArray()
	var kinds := PackedByteArray()
	bright.resize(IMAGE_WIDTH * 3)
	kinds.resize(IMAGE_WIDTH)
	var n := heights.size()
	var y := py / PIXELS_PER_KM
	for px in IMAGE_WIDTH:
		var x := fposmod(px / PIXELS_PER_KM, CONTINENT_KM)
		var i := py * IMAGE_WIDTH + px
		var h := heights[i]
		var moisture := shaper.moisture_at(x, y, h) if h >= SEA_LEVEL else 0.0
		var kind := shaper.terrain_for(h, moisture)
		kinds[px] = kind
		var c := shaper.colour_for(kind, h, moisture, x, y)
		if h >= SEA_LEVEL:
			# Hill shading, with the light coming from the top left (north-west),
			# as on printed maps. Our eyes expect light from above: light from
			# the bottom right makes mountains look like valleys.
			# A slope that rises towards the bottom right faces the light: brighter.
			var l := heights[i - 1] if i >= 1 else h
			var r := heights[i + 1] if i + 1 < n else h
			var u := heights[i - IMAGE_WIDTH] if i >= IMAGE_WIDTH else h
			var d := heights[i + IMAGE_WIDTH] if i + IMAGE_WIDTH < n else h
			c *= clampf(1.0 + ((r - l) + (d - u)) * 12.0, 0.62, 1.35)
		for k in 3:
			bright[px * 3 + k] = clampi(roundi(c[k]), 0, 255)
	_rows[py] = [bright, kinds]
	_count_row_done()


## The natural resources of one row of hexes. The rules come from the
## prototype: each resource appears where its own slow noise is high, at
## suitable heights (oil in low land, uranium in high land, rubber only in
## the warm south). Forest and farmland follow the terrain.
func _deposit_row(row: int) -> void:
	var out := PackedByteArray()
	out.resize(HexGrid.COLS)
	for col in HexGrid.COLS:
		var c := HexGrid.center(row * HexGrid.COLS + col)
		var g := height_at(c.x, c.y)
		if g < SEA_LEVEL:
			continue
		var kind := terrain_at(c.x, c.y)
		var x := prototype_x(c.x)
		var y := c.y
		var bits := 0
		if kind == Terrain.FOREST:
			bits |= Deposit.FOREST
		elif kind == Terrain.PLAINS:
			bits |= Deposit.FARMLAND
		if g < 0.44 and MapNoise.fbm(x / 110.0 + 200.0, y / 110.0, 3) > 0.7:
			bits |= Deposit.OIL
		if g > 0.44 and g < 0.6 and MapNoise.fbm(x / 90.0 + 300.0, y / 90.0, 3) > 0.6:
			bits |= Deposit.COAL
		if g > 0.47 and MapNoise.fbm(x / 90.0 + 400.0, y / 90.0, 3) > 0.62:
			bits |= Deposit.ORE
		if g > 0.53 and MapNoise.fbm(x / 80.0 + 500.0, y / 80.0, 3) > 0.68:
			bits |= Deposit.URANIUM
		if y > 1500.0 and g < 0.46 and MapNoise.fbm(x / 100.0 + 600.0, y / 100.0, 3) > 0.62:
			bits |= Deposit.RUBBER
		out[col] = bits
	_rows[row] = out
	_count_row_done()


func _build_hex_land() -> void:
	hex_land = PackedByteArray()
	hex_land.resize(HexGrid.COUNT)
	for id in HexGrid.COUNT:
		var c := HexGrid.center(id)
		hex_land[id] = 1 if height_at(c.x, c.y) >= SEA_LEVEL else 0


# ---------------------------------------------------------------- questions about the map

func _pixel_index(x: float, y: float) -> int:
	var px := floori(x * PIXELS_PER_KM + 0.5)
	var py := floori(y * PIXELS_PER_KM + 0.5)
	if py < 0 or py >= IMAGE_HEIGHT:
		return -1
	return py * IMAGE_WIDTH + posmod(px, IMAGE_WIDTH)  # the world wraps around


## Height at a point in km (the nearest heightmap pixel). 0 north or south of the map.
func height_at(x: float, y: float) -> float:
	var i := _pixel_index(x, y)
	return heights[i] if i >= 0 else 0.0


func is_land_at(x: float, y: float) -> bool:
	return height_at(x, y) >= SEA_LEVEL


## The kind of terrain at a point in km, matching what the picture shows.
func terrain_at(x: float, y: float) -> Terrain:
	var i := _pixel_index(x, y)
	return terrain[i] as Terrain if i >= 0 else Terrain.DEEP_SEA


## The kind of terrain in the middle of a hex.
func hex_kind(id: int) -> Terrain:
	if not hex_terrain.is_empty():
		return hex_terrain[id] as Terrain
	var c := HexGrid.center(id)
	return terrain_at(c.x, c.y)


## True if a river flows through the hex.
func hex_has_river(id: int) -> bool:
	return id >= 0 and hex_land[id] and hex_flow[id] >= RiverGenerator.RIVER_MIN_FLOW


## Height above sea level in metres (negative: depth below the sea).
## Our heights are numbers around 0 to 1; 0.3 is the coast, about 0.9 the
## highest peaks. The scale is curved, like real land: most of it is low
## (plains up to about 300 m, hills about 500-700 m) and only the mountains
## climb fast (from about 1,200 m to 5,000 m).
## Keep in step with metres() in shaders/map_base.gdshader.
static func metres(h: float) -> int:
	if h >= SEA_LEVEL:
		return roundi(5000.0 * pow((h - SEA_LEVEL) / 0.6, 1.8))
	return roundi((h - SEA_LEVEL) * 12000.0)


## The natural resources of a hex as names, for example ["Coal", "Timber"].
func deposit_names(id: int) -> PackedStringArray:
	var names := PackedStringArray()
	if id < 0:
		return names
	for bit: int in DEPOSIT_NAMES:
		if hex_deposits[id] & bit:
			names.append(DEPOSIT_NAMES[bit])
	return names


## The name of the mountain range at a point, or "" if none.
func range_name_at(x: float, y: float) -> String:
	var h := height_at(x, y)
	if h < TerrainShaper.HILLS_FROM:
		return ""
	x = fposmod(x, CONTINENT_KM)
	for r in shaper.ranges:
		if r.name != "" and TerrainShaper.distance_to_crest(r, Vector2(x, y)) < r.width * 1.6:
			return r.name
	return ""


## A small 1-pixel-per-hex picture: white where a hex is land. The map overlay
## shader uses it to draw hex outlines only on land.
func hex_land_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(HexGrid.COUNT)
	for id in HexGrid.COUNT:
		bytes[id] = 255 if hex_land[id] else 0
	return Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_L8, bytes)


# ---------------------------------------------------------------- cache on disk
# Saved in Godot's "user://" folder, which on Windows is
# %APPDATA%\Godot\app_userdata\Empire (working title)\map_cache
# Delete that folder to force the map to be built again.

const _CACHE_FILES := ["data.bin", "bright.png"]


## Where a cached file for this map lives. Other parts of the game can keep
## their own files about the map here too (PoliticalMap keeps the borders);
## they are all deleted when the map changes.
func cache_path(file: String) -> String:
	return _cache_path(file)


func _cache_path(file: String) -> String:
	return _cache_folder() + "/" + file_name(MapPlan.current, file)


## The name of a file about a map. SaveGame uses it to see whether the map of a
## saved game is still the same.
func file_name(plan: Dictionary, file: String) -> String:
	# The name includes the version, the seed and a fingerprint of the mountain
	# ranges file, so any change to them makes a new cache.
	var name := "v%d_seed%d_%x_%s" % [GENERATOR_VERSION, MapNoise.SEED, shaper.data_hash & 0xFFFFFFFF, file]
	# Other maps than the usual one have their own folder and their size in the name.
	if plan.id != MapPlan.USUAL:
		name = "%s_%x_%s" % [plan.id, str(plan).hash() & 0xFFFFFFFF, name]
	return name


func _cache_folder() -> String:
	return cache_dir if MapPlan.current.id == MapPlan.USUAL else cache_dir + "/" + String(MapPlan.current.id)


func _save_cache() -> void:
	# Remove caches of older versions so they do not pile up.
	var folder := _cache_folder()
	DirAccess.make_dir_recursive_absolute(folder)
	for old in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + "/" + old)
	var f := FileAccess.open(_cache_path("data.bin"), FileAccess.WRITE)
	if f == null:
		push_warning("Could not save the map cache: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_var({"heights": heights, "terrain": terrain, "hex_flow": hex_flow, "rivers": rivers,
			"hex_deposits": hex_deposits})
	f.close()
	image_bright.save_png(_cache_path("bright.png"))


func _load_cache() -> bool:
	for file: String in _CACHE_FILES:
		if not FileAccess.file_exists(_cache_path(file)):
			return false
	var f := FileAccess.open(_cache_path("data.bin"), FileAccess.READ)
	if f == null:
		return false
	var data: Variant = f.get_var()
	if typeof(data) != TYPE_DICTIONARY or data.heights.size() != IMAGE_WIDTH * IMAGE_HEIGHT:
		return false
	heights = data.heights
	terrain = data.terrain
	hex_flow = data.hex_flow
	rivers = data.rivers
	hex_deposits = data.hex_deposits
	image_bright = Image.load_from_file(_cache_path("bright.png"))
	return image_bright != null
