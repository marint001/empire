## TerrainShaper: decides what the land looks like.
##
## The coastline still comes from the browser prototype's formula, so the
## continent's shape and every country position stay the same. Inside the
## coastline the land is shaped by our own rules:
## - Lowlands: gentle, mostly plains.
## - Hill country: a few patches where a slow noise is high.
## - Mountain ranges: placed by hand in data/mountain_ranges.json, each a crest
##   line with mountains along it and foothills on either side.
## - Forests: large patches where a "moisture" noise is high.
##
## Every function here only reads data that is set up once in _init(), so
## worker threads can call them all at the same time safely.
class_name TerrainShaper
extends RefCounted

const RANGES_PATH := "res://data/mountain_ranges.json"

## Height thresholds. Ground units will use them for movement costs later
## (the prototype: hills slow units, mountains slow them a lot).
const SEA_LEVEL := 0.3
const SHALLOW_SEA := 0.285
const BEACH_TOP := 0.305
const HILLS_FROM := 0.5
const MOUNTAINS_FROM := 0.57
const PEAKS_FROM := 0.7
## Forest grows where the moisture noise is above this.
const FOREST_FROM := 0.57
## Foothills reach this many times the range's width from the crest.
const FOOTHILL_REACH := 2.2
## Past the prototype's west and east edges the ground sinks by this much
## over this distance (km), so the ocean there has no land in it.
const OCEAN_DROP := 0.17
const OCEAN_SLOPE_KM := 300.0


## One mountain range from the data file.
class MountainRange:
	var name: String
	var width: float
	var height: float
	var points: PackedVector2Array
	## How well known it is: 0 has its name on the map from furthest away.
	var rank := 0
	## Area the range can affect (with room for the crest's wiggle), to skip it quickly.
	var bounds: Rect2


var ranges: Array[MountainRange] = []
# The prototype's land blobs, with each rotation already turned into cos and sin:
# [x, y, radius x, radius y, cos, sin, largest radius].
var _blobs: Array = []
## Changes whenever the data file changes, so the map cache knows to rebuild.
var data_hash := 0


func _init() -> void:
	for b: Array in WorldMap.BLOBS:
		_blobs.append([float(b[0]), float(b[1]), float(b[2]), float(b[3]),
				cos(b[4]), sin(b[4]), maxf(b[2], b[3])])
	var text := FileAccess.get_file_as_string(RANGES_PATH)
	data_hash = text.hash()
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % RANGES_PATH)
		return
	for entry: Dictionary in data.ranges:
		var r := MountainRange.new()
		r.name = entry.get("name", "")
		r.width = entry.width
		r.height = entry.height
		for p: Array in entry.points:
			r.points.append(Vector2(p[0], p[1]))
		r.bounds = Rect2(r.points[0], Vector2.ZERO)
		for p in r.points:
			r.bounds = r.bounds.expand(p)
		r.bounds = r.bounds.grow(r.width * (FOOTHILL_REACH + 1.0))
		ranges.append(r)


# ---------------------------------------------------------------- height

## The height of a land point in km.
## coast:  the height from coast_height() (decides land or sea).
## inland: how far inland the point is, 0 at the coast to 1 about 30 km or more
##         from the sea (WorldMap works this out from a blurred land picture).
## Using "how far from the sea" for the coastal slope makes every coast rise
## the same gentle way, so neighbouring islands get matching heights.
func land_height(x: float, y: float, coast: float, inland: float) -> float:
	if coast < SEA_LEVEL:
		return coast  # water keeps the prototype's depths
	# Lowlands rise slowly from the beach over a broad coastal plain...
	var h := SEA_LEVEL + (_lowland(x, y) - SEA_LEVEL) * smoothstep(0.0, 1.0, inland)
	# ...while mountain ranges rise more steeply, close to the sea.
	var range_shore := smoothstep(0.0, 0.45, inland)
	for r in ranges:
		if r.bounds.has_point(Vector2(x, y)):
			h = maxf(h, SEA_LEVEL + (_range_height(r, x, y) - SEA_LEVEL) * range_shore)
	return h


## Where the coastline is and how deep the sea is, anywhere in the world.
## On the prototype's own map (4000 km wide) this is its formula, unchanged.
## Past its west and east edges the land carries on a little and then sinks
## into the ocean, and in mid-ocean the two ends of the world are blended
## together, so there is no visible join where the map wraps around.
func coast_height(x: float, y: float) -> float:
	var px := x - WorldMap.WEST_OCEAN_KM  # the prototype's x
	if px >= 0.0 and px <= WorldMap.PROTOTYPE_WIDTH_KM:
		return prototype_height(px, y)
	# The same place seen from the east coast (east) and the west coast (west).
	var east := px if px > 0.0 else px + WorldMap.CONTINENT_KM
	var west := east - WorldMap.CONTINENT_KM
	var middle := (WorldMap.PROTOTYPE_WIDTH_KM + WorldMap.CONTINENT_KM) / 2.0
	var h := 0.0
	var w := smoothstep(middle - 150.0, middle + 150.0, east)
	if w < 1.0:
		h += (1.0 - w) * (prototype_height(east, y) - _ocean_drop(east, y, east - WorldMap.PROTOTYPE_WIDTH_KM))
	if w > 0.0:
		h += w * (prototype_height(west, y) - _ocean_drop(west, y, -west))
	return h


## How much the sea floor sinks `out` km past the prototype's edge. A noise
## makes it sink sooner in some places than others, so the edge of the deep
## ocean winds about instead of running straight north to south.
func _ocean_drop(x: float, y: float, out: float) -> float:
	var uneven := 0.35 + 1.5 * MapNoise.fbm(x / 230.0 + 60.0, y / 230.0 + 20.0, 3)
	return OCEAN_DROP * smoothstep(0.0, OCEAN_SLOPE_KM, out * uneven)


## The browser prototype's height formula (x is the prototype's own x).
func prototype_height(x: float, y: float) -> float:
	var wx := x + (MapNoise.fbm(x / 520.0, y / 520.0, 3) - 0.5) * 560.0
	var wy := y + (MapNoise.fbm(x / 520.0 + 40.0, y / 520.0 + 70.0, 3) - 0.5) * 560.0
	var m := minf(1.0, _land_mask(wx, wy) * 2.2)
	var h := MapNoise.fbm(x / 380.0, y / 380.0, 4) * 0.45 + m * 0.175 \
			+ (MapNoise.fbm(x / 900.0 + 7.0, y / 900.0, 2) - 0.5) * 0.08 * m \
			+ (MapNoise.fbm(x / 80.0, y / 80.0, 3) - 0.5) * 0.09
	if m > 0.0:
		h += pow(1.0 - absf(2.0 * MapNoise.fbm(x / 300.0 + 90.0, y / 300.0, 3) - 1.0), 5) * 0.24 * m
	return h


func _land_mask(x: float, y: float) -> float:
	var best := 0.0
	for b: Array in _blobs:
		var dx: float = x - b[0]
		var dy: float = y - b[1]
		if absf(dx) > b[6] or absf(dy) > b[6]:
			continue
		var u: float = (dx * b[4] + dy * b[5]) / b[2]
		var v: float = (-dx * b[5] + dy * b[4]) / b[3]
		var d := u * u + v * v
		if d < 1.0 and 1.0 - d > best:
			best = 1.0 - d
	return best


## Gentle lowlands, with a few patches of hill country.
## Lowland hills stop just below mountain height: mountains only come from ranges.
func _lowland(x: float, y: float) -> float:
	x -= WorldMap.WEST_OCEAN_KM  # noises use the prototype's x
	var h := 0.335 + 0.11 * MapNoise.fbm(x / 520.0 + 3.0, y / 520.0 - 8.0, 3) \
			+ 0.025 * (MapNoise.fbm(x / 70.0, y / 70.0, 2) - 0.5)
	var hilly := MapNoise.fbm(x / 240.0 + 300.0, y / 240.0 + 120.0, 4)
	if hilly > 0.56:
		h = minf(h + (hilly - 0.56) * 1.3, MOUNTAINS_FROM - 0.005)
	return h


## Height from one mountain range: high along the crest, falling to foothills.
func _range_height(r: MountainRange, x: float, y: float) -> float:
	var bend := r.width * 0.9      # how far the crest line bends
	var ragged := r.width * 0.7    # how ragged the edges are
	var reach := r.width * FOOTHILL_REACH
	# Quick skip: too far away even after the most bending and roughening.
	if distance_to_crest(r, Vector2(x, y)) > reach + bend * 0.75 + ragged * 0.5:
		return 0.0
	# Bend the crest gently over long distances (noises use the prototype's x)...
	var world_x := x
	x -= WorldMap.WEST_OCEAN_KM
	var wx := world_x + (MapNoise.fbm(x / 260.0 + 500.0, y / 260.0, 2) - 0.5) * bend
	var wy := y + (MapNoise.fbm(x / 260.0, y / 260.0 + 500.0, 2) - 0.5) * bend
	var d := distance_to_crest(r, Vector2(wx, wy))
	# ...and make the edges ragged, with spurs and bays.
	d = maxf(0.0, d + (MapNoise.fbm(x / 35.0 + 40.0, y / 35.0, 3) - 0.5) * ragged)
	if d > reach:
		return 0.0
	# "Ridge noise": sharp crests with valleys between them.
	var ridge := 1.0 - absf(2.0 * MapNoise.fbm(x / 70.0 + 700.0, y / 70.0, 3) - 1.0)
	# Massifs: high blocks along the range, with lower passes between them.
	var peak := r.height * (0.6 + 0.7 * MapNoise.fbm(x / 140.0 + 900.0, y / 140.0, 2))
	var core := smoothstep(0.0, 1.0, 1.0 - d / r.width)
	# Cubing the ridge value keeps only the sharpest crests high enough for snow.
	# Both parts start from sea level at their outer edge, so the range blends
	# smoothly into the lowlands around it (no step where the range ends).
	var mountain := SEA_LEVEL + (peak - SEA_LEVEL) * core * (0.5 + 0.5 * ridge * ridge * ridge)
	var foot := 1.0 - d / reach
	var foothill := SEA_LEVEL + 0.25 * pow(foot, 1.5) * (0.6 + 0.4 * ridge)
	return maxf(mountain, foothill)


## Shortest distance from point p to the range's crest line, in km.
static func distance_to_crest(r: MountainRange, p: Vector2) -> float:
	var best := INF
	for i in r.points.size() - 1:
		var a := r.points[i]
		var ab := r.points[i + 1] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


# ---------------------------------------------------------------- terrain and colour

## How wet the land is (around 0 to 1). Forests grow where it is high.
func moisture_at(x: float, y: float, h: float) -> float:
	x -= WorldMap.WEST_OCEAN_KM
	return MapNoise.fbm(x / 320.0 + 11.0, y / 320.0 - 5.0, 4) \
			+ (MapNoise.fbm(x / 50.0 + 3.0, y / 50.0, 3) - 0.5) * 0.22 \
			+ (h - 0.4) * 0.3


## The kind of terrain for a height and a moisture value.
func terrain_for(h: float, moisture: float) -> WorldMap.Terrain:
	if h < SHALLOW_SEA:
		return WorldMap.Terrain.DEEP_SEA
	if h < SEA_LEVEL:
		return WorldMap.Terrain.SHALLOW_SEA
	if h < BEACH_TOP:
		return WorldMap.Terrain.BEACH
	if h >= PEAKS_FROM:
		return WorldMap.Terrain.PEAKS
	if h >= MOUNTAINS_FROM:
		return WorldMap.Terrain.MOUNTAINS
	if moisture > FOREST_FROM:
		return WorldMap.Terrain.FOREST
	if h >= HILLS_FROM:
		return WorldMap.Terrain.HILLS
	return WorldMap.Terrain.PLAINS


## Base colour (0-255 per channel) of a pixel, before hill shading.
## Each terrain has its own clearly different colour, so they are easy to tell apart.
## Forest edges are blended over a short distance, so they look soft, not blocky.
func colour_for(terrain: WorldMap.Terrain, h: float, moisture: float, x: float, y: float) -> Vector3:
	if terrain == WorldMap.Terrain.PLAINS or terrain == WorldMap.Terrain.HILLS \
			or terrain == WorldMap.Terrain.FOREST:
		var open_land := _base_colour(WorldMap.Terrain.HILLS if h >= HILLS_FROM else WorldMap.Terrain.PLAINS, h, x, y)
		var forest := _base_colour(WorldMap.Terrain.FOREST, h, x, y)
		return open_land.lerp(forest, smoothstep(FOREST_FROM - 0.02, FOREST_FROM + 0.015, moisture))
	return _base_colour(terrain, h, x, y)


func _base_colour(terrain: WorldMap.Terrain, h: float, x: float, y: float) -> Vector3:
	x -= WorldMap.WEST_OCEAN_KM
	match terrain:
		WorldMap.Terrain.DEEP_SEA, WorldMap.Terrain.SHALLOW_SEA:
			var c := Vector3(14, 34, 56).lerp(Vector3(40, 90, 122), clampf((h - 0.08) / 0.22, 0.0, 1.0))
			if h > SHALLOW_SEA:
				c = c.lerp(Vector3(96, 146, 154), (h - SHALLOW_SEA) / 0.015 * 0.5)
			return c
		WorldMap.Terrain.BEACH:
			return Vector3(214, 202, 150)
		WorldMap.Terrain.PLAINS:
			# Lush green in low land, drier yellow-green higher up, with slow
			# patches of variety. The change with height helps the eye see
			# valleys and uplands.
			var lush := Vector3(112, 160, 78).lerp(Vector3(132, 172, 86), MapNoise.fbm(x / 150.0, y / 150.0, 2))
			var dry := Vector3(176, 182, 108)
			return lush.lerp(dry, smoothstep(0.34, 0.52, h) * 0.75)
		WorldMap.Terrain.FOREST:
			# Dark green, a little speckled like tree tops; darker on hills.
			var canopy := 0.88 + 0.24 * MapNoise.fbm(x / 6.0, y / 6.0, 2)
			var c := Vector3(46, 88, 46) if h < HILLS_FROM else Vector3(52, 80, 44)
			return c * canopy
		WorldMap.Terrain.HILLS:
			return Vector3(170, 160, 110).lerp(Vector3(150, 140, 100), (h - HILLS_FROM) / 0.07)
		WorldMap.Terrain.MOUNTAINS:
			# Brown-grey rock, lighter higher up, turning to snow near the peaks.
			var rock := Vector3(122, 108, 96).lerp(Vector3(160, 154, 146), (h - MOUNTAINS_FROM) / (PEAKS_FROM - MOUNTAINS_FROM))
			return rock.lerp(Vector3(238, 240, 242), smoothstep(PEAKS_FROM - 0.015, PEAKS_FROM, h) * 0.6)
		_:
			return Vector3(238, 240, 242)  # snowy peaks
