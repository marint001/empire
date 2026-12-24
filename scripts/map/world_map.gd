## WorldMap: the continent's terrain data, and the code that builds it.
##
## The map is a grid of heights ("heightmap"), 1400 x 910 pixels covering
## 4000 x 2600 km (0.35 pixels per km). Height is a number around 0 to 1:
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

## Map size in km. 1 map unit = 1 km everywhere in the game.
const WIDTH_KM := 4000.0
const HEIGHT_KM := 2600.0
## Resolution of the heightmap and terrain pictures.
const PIXELS_PER_KM := 0.35
const IMAGE_WIDTH := 1400
const IMAGE_HEIGHT := 910

## Heights below this are water.
const SEA_LEVEL := 0.3

## Change this number whenever the map code changes. Old cached maps with a
## different version are then ignored and the map is built fresh.
## (Editing data/mountain_ranges.json rebuilds the map by itself.)
const GENERATOR_VERSION := 5
const CACHE_DIR := "user://map_cache"

## The kinds of terrain.
enum Terrain { DEEP_SEA, SHALLOW_SEA, BEACH, PLAINS, FOREST, HILLS, MOUNTAINS, PEAKS }
const TERRAIN_NAMES := ["Deep sea", "Shallow sea", "Beach", "Plains", "Forest",
		"Hills", "Mountains", "High peaks"]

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
## Terrain pictures. "Bright" is normal; "medium" and "dark" are dimmed
## versions that the fog of war will use (step 3).
var image_bright: Image
var image_medium: Image
var image_dark: Image
## For every hex id: 1 if its centre is on land, 0 if water.
var hex_land := PackedByteArray()
## For every hex id: how much water flows through it. A river if it is at
## least RiverGenerator.RIVER_MIN_FLOW.
var hex_flow := PackedFloat32Array()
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

enum _Stage { IDLE, HEIGHTS, RIVERS, COLOURS, DONE }
var _stage := _Stage.IDLE
var _task_id := -1
# Worker threads put each finished row here (one slot per row), so no two
# threads ever write to the same place.
var _rows: Array = []
var _rows_done := 0
var _rows_mutex := Mutex.new()
var _river_generator: RiverGenerator
var _started_msec := 0


## Begin making the map: load it from the cache, or start building it.
func start() -> void:
	_started_msec = Time.get_ticks_msec()
	status_text = "Loading the map…"
	if _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_begin_rows_stage(_Stage.HEIGHTS)


## Call once per frame. Returns true when the map is ready.
## The heavy work happens on other threads, so the game window stays responsive.
func update() -> bool:
	if ready or _stage == _Stage.IDLE:
		return ready
	match _stage:
		_Stage.HEIGHTS:
			status_text = "Shaping the land… %d%%" % (100 * _rows_done / IMAGE_HEIGHT)
		_Stage.RIVERS:
			status_text = "Tracing the rivers…"
		_Stage.COLOURS:
			status_text = "Painting the terrain… %d%%" % (100 * _rows_done / IMAGE_HEIGHT)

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

	if _stage == _Stage.HEIGHTS:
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

	# Stage COLOURS finished: each row holds bright, medium and dark pixels, and terrain.
	var bright := PackedByteArray()
	var medium := PackedByteArray()
	var dark := PackedByteArray()
	terrain = PackedByteArray()
	for row: Array in _rows:
		bright.append_array(row[0])
		medium.append_array(row[1])
		dark.append_array(row[2])
		terrain.append_array(row[3])
	_rows = []
	image_bright = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, bright)
	image_medium = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, medium)
	image_dark = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, dark)
	_note_time()
	_save_cache()
	_finish()
	return true


## Build the whole map without returning until it is done (used by tests).
func generate_now(use_cache := true) -> void:
	_started_msec = Time.get_ticks_msec()
	if use_cache and _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_begin_rows_stage(_Stage.HEIGHTS)
	# update() moves through the stages by itself; keep checking until done.
	while not update():
		OS.delay_msec(5)


## How long the last start() took, in seconds.
func seconds_taken() -> float:
	return (Time.get_ticks_msec() - _started_msec) / 1000.0


func _begin_rows_stage(stage: _Stage) -> void:
	_note_time()
	_stage = stage
	_rows = []
	_rows.resize(IMAGE_HEIGHT)
	_rows_done = 0
	var work := _height_row if stage == _Stage.HEIGHTS else _colour_row
	# One task per row. Godot hands the rows out to all CPU cores.
	_task_id = WorkerThreadPool.add_group_task(work, IMAGE_HEIGHT, -1, false, "Map")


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

func _height_row(py: int) -> void:
	var row := PackedFloat32Array()
	row.resize(IMAGE_WIDTH)
	for px in IMAGE_WIDTH:
		row[px] = shaper.height_at(px / PIXELS_PER_KM, py / PIXELS_PER_KM)
	_rows[py] = row
	_count_row_done()


func _colour_row(py: int) -> void:
	var bright := PackedByteArray()
	var medium := PackedByteArray()
	var dark := PackedByteArray()
	var kinds := PackedByteArray()
	bright.resize(IMAGE_WIDTH * 3)
	medium.resize(IMAGE_WIDTH * 3)
	dark.resize(IMAGE_WIDTH * 3)
	kinds.resize(IMAGE_WIDTH)
	var n := heights.size()
	var y := py / PIXELS_PER_KM
	for px in IMAGE_WIDTH:
		var x := px / PIXELS_PER_KM
		var i := py * IMAGE_WIDTH + px
		var h := heights[i]
		var moisture := shaper.moisture_at(x, y, h) if h >= SEA_LEVEL else 0.0
		var kind := shaper.terrain_for(h, moisture)
		kinds[px] = kind
		var c := shaper.colour_for(kind, h, moisture, x, y)
		if h >= SEA_LEVEL:
			# Hill shading: slopes facing the top left are lit, the others shaded.
			var l := heights[i - 1] if i >= 1 else h
			var r := heights[i + 1] if i + 1 < n else h
			var u := heights[i - IMAGE_WIDTH] if i >= IMAGE_WIDTH else h
			var d := heights[i + IMAGE_WIDTH] if i + IMAGE_WIDTH < n else h
			c *= clampf(1.0 - ((r - l) + (d - u)) * 14.0, 0.6, 1.4)
		var grey := (c.x + c.y + c.z) / 3.0
		var g := Vector3(grey, grey, grey)
		var mid := c.lerp(g, 0.35) * Vector3(0.5, 0.5, 0.53)
		var low := c.lerp(g, 0.6) * Vector3(0.2, 0.2, 0.22) + Vector3(3, 6, 10)
		for k in 3:
			bright[px * 3 + k] = clampi(roundi(c[k]), 0, 255)
			medium[px * 3 + k] = clampi(roundi(mid[k]), 0, 255)
			dark[px * 3 + k] = clampi(roundi(low[k]), 0, 255)
	_rows[py] = [bright, medium, dark, kinds]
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
	if px < 0 or py < 0 or px >= IMAGE_WIDTH or py >= IMAGE_HEIGHT:
		return -1
	return py * IMAGE_WIDTH + px


## Height at a point in km (the nearest heightmap pixel). 0 off the map.
func height_at(x: float, y: float) -> float:
	var i := _pixel_index(x, y)
	return heights[i] if i >= 0 else 0.0


func is_land_at(x: float, y: float) -> bool:
	return height_at(x, y) >= SEA_LEVEL


## The kind of terrain at a point in km, matching what the picture shows.
func terrain_at(x: float, y: float) -> Terrain:
	var i := _pixel_index(x, y)
	return terrain[i] as Terrain if i >= 0 else Terrain.DEEP_SEA


## True if a river flows through the hex.
func hex_has_river(id: int) -> bool:
	return id >= 0 and hex_land[id] and hex_flow[id] >= RiverGenerator.RIVER_MIN_FLOW


## The name of the mountain range at a point, or "" if none.
func range_name_at(x: float, y: float) -> String:
	var h := height_at(x, y)
	if h < TerrainShaper.HILLS_FROM:
		return ""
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

const _CACHE_FILES := ["data.bin", "bright.png", "medium.png", "dark.png"]


func _cache_path(file: String) -> String:
	# The name includes the version, the seed and a fingerprint of the mountain
	# ranges file, so any change to them makes a new cache.
	return "%s/v%d_seed%d_%x_%s" % [CACHE_DIR, GENERATOR_VERSION, MapNoise.SEED,
			shaper.data_hash & 0xFFFFFFFF, file]


func _save_cache() -> void:
	# Remove caches of older versions so they do not pile up.
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	for old in DirAccess.get_files_at(CACHE_DIR):
		DirAccess.remove_absolute(CACHE_DIR + "/" + old)
	var f := FileAccess.open(_cache_path("data.bin"), FileAccess.WRITE)
	if f == null:
		push_warning("Could not save the map cache: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_var({"heights": heights, "terrain": terrain, "hex_flow": hex_flow, "rivers": rivers})
	f.close()
	image_bright.save_png(_cache_path("bright.png"))
	image_medium.save_png(_cache_path("medium.png"))
	image_dark.save_png(_cache_path("dark.png"))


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
	image_bright = Image.load_from_file(_cache_path("bright.png"))
	image_medium = Image.load_from_file(_cache_path("medium.png"))
	image_dark = Image.load_from_file(_cache_path("dark.png"))
	return image_bright != null and image_medium != null and image_dark != null
