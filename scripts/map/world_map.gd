## WorldMap: the continent's terrain data, and the code that generates it.
##
## The map is a grid of heights ("heightmap"), 1400 x 910 pixels covering
## 4000 x 2600 km (0.35 pixels per km). Height is a number around 0 to 1:
## below 0.3 is water, and higher numbers are plains, hills, mountains and peaks.
##
## Generating it means running the prototype's noise formulas on 1.27 million
## pixels, which is slow in GDScript (about 30 seconds on one CPU core). So:
## 1. The work is split by rows across all CPU cores with WorkerThreadPool.
## 2. The result is saved to disk (the "cache"). Later launches just load it.
##
## How to use it:
##     var world := WorldMap.new()
##     world.start()                  # begins loading or generating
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

## Change this number whenever the generator changes. Old cached maps with a
## different version are then ignored and the map is made fresh.
const GENERATOR_VERSION := 1
const CACHE_DIR := "user://map_cache"

## The kinds of terrain, from lowest to highest.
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
## Terrain pictures. "Bright" is normal; "medium" and "dark" are dimmed
## versions that the fog of war will use (step 3).
var image_bright: Image
var image_medium: Image
var image_dark: Image
## For every hex id: 1 if its centre is on land, 0 if water.
var hex_land := PackedByteArray()

## True once everything above is filled in.
var ready := false
## A short description of what is happening, for the loading screen.
var status_text := ""
## True if this map was loaded from the cache instead of generated.
var loaded_from_cache := false

# ---------------------------------------------------------------- generation state

enum _Stage { IDLE, HEIGHTS, COLOURS, DONE }
var _stage := _Stage.IDLE
var _task_id := -1
# Worker threads put each finished row here (one slot per row), so no two
# threads ever write to the same place.
var _rows: Array = []
var _rows_done := 0
var _rows_mutex := Mutex.new()
# The blobs with their rotation already turned into cos and sin, for speed.
var _blob_cache: Array = []
var _started_msec := 0


## Begin making the map: load it from the cache, or start generating it.
func start() -> void:
	_started_msec = Time.get_ticks_msec()
	if _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_prepare_blobs()
	_begin_stage(_Stage.HEIGHTS)


## Call once per frame. Returns true when the map is ready.
## The heavy work happens on other threads, so the game window stays responsive.
func update() -> bool:
	if ready:
		return true
	if _stage == _Stage.IDLE or _stage == _Stage.DONE:
		return ready
	var percent := 100 * _rows_done / IMAGE_HEIGHT
	status_text = ("Shaping the continent… %d%%" if _stage == _Stage.HEIGHTS
			else "Painting the terrain… %d%%") % percent
	if not WorkerThreadPool.is_group_task_completed(_task_id):
		return false
	# Every group task must be "waited for" once, even when it has finished,
	# so Godot can clean it up. It returns at once here.
	WorkerThreadPool.wait_for_group_task_completion(_task_id)
	if _stage == _Stage.HEIGHTS:
		heights = PackedFloat32Array()
		for row: PackedFloat32Array in _rows:
			heights.append_array(row)
		_begin_stage(_Stage.COLOURS)
		return false
	# Stage COLOURS finished: each row holds bright, medium and dark pixels.
	var bright := PackedByteArray()
	var medium := PackedByteArray()
	var dark := PackedByteArray()
	for row: Array in _rows:
		bright.append_array(row[0])
		medium.append_array(row[1])
		dark.append_array(row[2])
	_rows = []
	image_bright = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, bright)
	image_medium = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, medium)
	image_dark = Image.create_from_data(IMAGE_WIDTH, IMAGE_HEIGHT, false, Image.FORMAT_RGB8, dark)
	_save_cache()
	_finish()
	return true


## Generate the whole map without returning until it is done (used by tests).
func generate_now(use_cache := true) -> void:
	_started_msec = Time.get_ticks_msec()
	if use_cache and _load_cache():
		loaded_from_cache = true
		_finish()
		return
	_prepare_blobs()
	_begin_stage(_Stage.HEIGHTS)
	# update() moves on from the heights stage to the colours stage by itself;
	# keep checking every few milliseconds until both are finished.
	while not update():
		OS.delay_msec(5)


## How long the last start() took, in seconds.
func seconds_taken() -> float:
	return (Time.get_ticks_msec() - _started_msec) / 1000.0


func _begin_stage(stage: _Stage) -> void:
	_stage = stage
	_rows = []
	_rows.resize(IMAGE_HEIGHT)
	_rows_done = 0
	var work := _height_row if stage == _Stage.HEIGHTS else _colour_row
	# One task per row. Godot hands the rows out to all CPU cores.
	_task_id = WorkerThreadPool.add_group_task(work, IMAGE_HEIGHT, -1, false, "Map generation")


func _finish() -> void:
	_build_hex_land()
	_stage = _Stage.DONE
	ready = true
	status_text = "Map ready"


func _count_row_done() -> void:
	_rows_mutex.lock()
	_rows_done += 1
	_rows_mutex.unlock()


# ---------------------------------------------------------------- the prototype's formulas
# The next three functions run on worker threads. They only read constants and
# `heights`, and write only to their own row slot, so they never get in each
# other's way.

func _prepare_blobs() -> void:
	_blob_cache = []
	for b: Array in BLOBS:
		# [x, y, radius x, radius y, cos, sin, largest radius]
		_blob_cache.append([float(b[0]), float(b[1]), float(b[2]), float(b[3]),
				cos(b[4]), sin(b[4]), maxf(b[2], b[3])])


## How strongly the point (x, y) is "inside" a land blob: 0 outside, up to 1 at a centre.
func _land_mask(x: float, y: float) -> float:
	var best := 0.0
	for b: Array in _blob_cache:
		var dx: float = x - b[0]
		var dy: float = y - b[1]
		# Quick skip: far outside this blob's bounding box.
		if absf(dx) > b[6] or absf(dy) > b[6]:
			continue
		var u: float = (dx * b[4] + dy * b[5]) / b[2]
		var v: float = (-dx * b[5] + dy * b[4]) / b[3]
		var d := u * u + v * v
		if d < 1.0 and 1.0 - d > best:
			best = 1.0 - d
	return best


## The height of one heightmap pixel (the prototype's genMap formula).
func _height_at_pixel(px: int, py: int) -> float:
	var x := px / PIXELS_PER_KM
	var y := py / PIXELS_PER_KM
	# Warp the point with large, slow noise, so blob edges become ragged coastlines.
	var wx := x + (MapNoise.fbm(x / 520.0, y / 520.0, 3) - 0.5) * 560.0
	var wy := y + (MapNoise.fbm(x / 520.0 + 40.0, y / 520.0 + 70.0, 3) - 0.5) * 560.0
	var m := minf(1.0, _land_mask(wx, wy) * 2.2)
	# Base terrain, lifted where there is land, plus fine detail.
	var h := MapNoise.fbm(x / 380.0, y / 380.0, 4) * 0.45 + m * 0.175 \
			+ (MapNoise.fbm(x / 900.0 + 7.0, y / 900.0, 2) - 0.5) * 0.08 * m \
			+ (MapNoise.fbm(x / 80.0, y / 80.0, 3) - 0.5) * 0.09
	# "Ridge noise": sharp lines where the noise crosses 0.5 become mountain ranges.
	if m > 0.0:
		h += pow(1.0 - absf(2.0 * MapNoise.fbm(x / 300.0 + 90.0, y / 300.0, 3) - 1.0), 5) * 0.24 * m
	return h


func _height_row(py: int) -> void:
	var row := PackedFloat32Array()
	row.resize(IMAGE_WIDTH)
	for px in IMAGE_WIDTH:
		row[px] = _height_at_pixel(px, py)
	_rows[py] = row
	_count_row_done()


## Colours one row of the three terrain pictures (the prototype's colour rules).
func _colour_row(py: int) -> void:
	var bright := PackedByteArray()
	var medium := PackedByteArray()
	var dark := PackedByteArray()
	bright.resize(IMAGE_WIDTH * 3)
	medium.resize(IMAGE_WIDTH * 3)
	dark.resize(IMAGE_WIDTH * 3)
	var n := heights.size()
	for px in IMAGE_WIDTH:
		var i := py * IMAGE_WIDTH + px
		var h := heights[i]
		var c := _terrain_colour(h, px, py)
		if h >= SEA_LEVEL:
			# Hill shading: slopes facing the top left are lit, the others shaded.
			var l := heights[i - 1] if i >= 1 else h
			var r := heights[i + 1] if i + 1 < n else h
			var u := heights[i - IMAGE_WIDTH] if i >= IMAGE_WIDTH else h
			var d := heights[i + IMAGE_WIDTH] if i + IMAGE_WIDTH < n else h
			c *= clampf(1.0 - ((r - l) + (d - u)) * 16.0, 0.62, 1.35)
		var grey := (c.x + c.y + c.z) / 3.0
		var g := Vector3(grey, grey, grey)
		var mid := c.lerp(g, 0.35) * Vector3(0.5, 0.5, 0.53)
		var low := c.lerp(g, 0.6) * Vector3(0.2, 0.2, 0.22) + Vector3(3, 6, 10)
		for k in 3:
			bright[px * 3 + k] = clampi(roundi(c[k]), 0, 255)
			medium[px * 3 + k] = clampi(roundi(mid[k]), 0, 255)
			dark[px * 3 + k] = clampi(roundi(low[k]), 0, 255)
	_rows[py] = [bright, medium, dark]
	_count_row_done()


## Base colour (0-255 per channel) for a height, before hill shading.
func _terrain_colour(h: float, px: int, py: int) -> Vector3:
	if h < SEA_LEVEL:
		var c := Vector3(14, 34, 56).lerp(Vector3(40, 90, 122), clampf((h - 0.08) / 0.22, 0.0, 1.0))
		if h > 0.285:  # a pale band of shallow water along the coast
			c = c.lerp(Vector3(96, 146, 154), (h - 0.285) / 0.015 * 0.5)
		return c
	if h < 0.312:
		return Vector3(190, 178, 134)  # beach
	if h < 0.5:
		var c := Vector3(98, 134, 70).lerp(Vector3(132, 146, 90), (h - 0.312) / 0.188)
		var forest := MapNoise.fbm(px / 14.0 + 50.0, py / 14.0, 3)
		if forest > 0.55:
			c = c.lerp(Vector3(50, 86, 48), minf(1.0, (forest - 0.55) * 6.0))
		return c
	if h < 0.57:
		return Vector3(132, 126, 88).lerp(Vector3(118, 108, 84), (h - 0.5) / 0.07)  # hills
	if h < 0.67:
		return Vector3(112, 106, 100).lerp(Vector3(150, 146, 140), (h - 0.57) / 0.1)  # mountains
	return Vector3(226, 228, 224)  # snowy peaks


func _build_hex_land() -> void:
	hex_land = PackedByteArray()
	hex_land.resize(HexGrid.COUNT)
	for id in HexGrid.COUNT:
		var c := HexGrid.center(id)
		hex_land[id] = 1 if height_at(c.x, c.y) >= SEA_LEVEL else 0


# ---------------------------------------------------------------- questions about the map

## Height at a point in km (the nearest heightmap pixel). 0 off the map.
func height_at(x: float, y: float) -> float:
	var px := floori(x * PIXELS_PER_KM + 0.5)
	var py := floori(y * PIXELS_PER_KM + 0.5)
	if px < 0 or py < 0 or px >= IMAGE_WIDTH or py >= IMAGE_HEIGHT:
		return 0.0
	return heights[py * IMAGE_WIDTH + px]


func is_land_at(x: float, y: float) -> bool:
	return height_at(x, y) >= SEA_LEVEL


## The kind of terrain at a point in km, matching what the picture shows.
func terrain_at(x: float, y: float) -> Terrain:
	var h := height_at(x, y)
	if h < 0.285:
		return Terrain.DEEP_SEA
	if h < SEA_LEVEL:
		return Terrain.SHALLOW_SEA
	if h < 0.312:
		return Terrain.BEACH
	if h < 0.5:
		var px := floori(x * PIXELS_PER_KM + 0.5)
		var py := floori(y * PIXELS_PER_KM + 0.5)
		return Terrain.FOREST if MapNoise.fbm(px / 14.0 + 50.0, py / 14.0, 3) > 0.55 else Terrain.PLAINS
	if h < 0.57:
		return Terrain.HILLS
	if h < 0.67:
		return Terrain.MOUNTAINS
	return Terrain.PEAKS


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
# Delete that folder to force the map to be generated again.

func _cache_path(file: String) -> String:
	return "%s/v%d_seed%d_%s" % [CACHE_DIR, GENERATOR_VERSION, MapNoise.SEED, file]


func _save_cache() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var f := FileAccess.open(_cache_path("heights.bin"), FileAccess.WRITE)
	if f == null:
		push_warning("Could not save the map cache: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_buffer(heights.to_byte_array())
	f.close()
	image_bright.save_png(_cache_path("bright.png"))
	image_medium.save_png(_cache_path("medium.png"))
	image_dark.save_png(_cache_path("dark.png"))


func _load_cache() -> bool:
	status_text = "Loading the map…"
	for file in ["heights.bin", "bright.png", "medium.png", "dark.png"]:
		if not FileAccess.file_exists(_cache_path(file)):
			return false
	var loaded := FileAccess.get_file_as_bytes(_cache_path("heights.bin")).to_float32_array()
	if loaded.size() != IMAGE_WIDTH * IMAGE_HEIGHT:
		return false
	heights = loaded
	image_bright = Image.load_from_file(_cache_path("bright.png"))
	image_medium = Image.load_from_file(_cache_path("medium.png"))
	image_dark = Image.load_from_file(_cache_path("dark.png"))
	return image_bright != null and image_medium != null and image_dark != null
