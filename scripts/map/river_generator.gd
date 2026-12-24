## RiverGenerator: works out where rivers flow, using the hex grid.
##
## How it works:
## 1. "Priority flood". Start from every sea hex that touches land, and grow
##    inland, always taking the lowest hex reached so far next. Every land hex
##    remembers the neighbour it was reached from. That neighbour is
##    "downstream": following those links from any hex always leads to the sea.
##    Hollows in the land are filled in on the way, so water never gets stuck.
## 2. "Flow". Every hex gets some rain (more in hills and mountains). Going from
##    the highest hexes to the lowest, each hex passes all its water downstream.
## 3. Hexes that collect enough water are rivers. We trace them from their
##    sources down to the sea, or to where they join a bigger river, and smooth
##    the lines so they do not look like they follow a grid.
##
## The result:
##   hex_flow: for each hex, how much water passes through it (in "hexes of rain").
##   rivers: an Array of Dictionaries, each { points: PackedVector2Array (km),
##           flows: PackedFloat32Array (flow at each point) }.
class_name RiverGenerator
extends RefCounted

## A hex is part of a river when at least this much water flows through it.
## Raise it for fewer, bigger rivers; lower it for more small ones.
const RIVER_MIN_FLOW := 140.0

# The flood sorts hexes by height into this many "buckets" (faster than sorting).
const _BUCKETS := 4096
const _LOW := 0.28
const _HIGH := 1.2

var hex_flow := PackedFloat32Array()
var rivers: Array = []

var _world: WorldMap
var _height := PackedFloat32Array()   # height at each hex centre (plus a little noise)
var _down := PackedInt32Array()       # downstream neighbour of each hex, -1 for sea
var _order := PackedInt32Array()      # land hexes, from lowest (near the sea) to highest


func generate(world: WorldMap) -> void:
	_world = world
	_sample_heights()
	_flood()
	_accumulate_flow()
	_trace_rivers()


func _sample_heights() -> void:
	_height.resize(HexGrid.COUNT)
	for id in HexGrid.COUNT:
		var c := HexGrid.center(id)
		# Some extra bumpiness, only for the water, makes small valleys. Rivers
		# then wind and merge into networks instead of running in straight lines.
		_height[id] = _world.height_at(c.x, c.y) + MapNoise.fbm((c.x - WorldMap.WEST_OCEAN_KM) / 90.0 + 31.0, c.y / 90.0, 3) * 0.05


func _bucket(h: float) -> int:
	return clampi(int((h - _LOW) / (_HIGH - _LOW) * _BUCKETS), 0, _BUCKETS - 1)


func _flood() -> void:
	_down.resize(HexGrid.COUNT)
	_down.fill(-1)
	var visited := PackedByteArray()
	visited.resize(HexGrid.COUNT)
	var filled := _height.duplicate()
	# Each bucket is a list of hexes waiting to be visited, lowest bucket first.
	var buckets: Array[PackedInt32Array] = []
	buckets.resize(_BUCKETS)
	var read_pos := PackedInt32Array()
	read_pos.resize(_BUCKETS)

	# Seeds: sea hexes that touch land.
	for id in HexGrid.COUNT:
		if _world.hex_land[id]:
			continue
		visited[id] = 1
		for dir in 6:
			var n := HexGrid.neighbour(id, dir)
			if n >= 0 and _world.hex_land[n]:
				buckets[_bucket(filled[id])].append(id)
				break

	var current := 0
	while current < _BUCKETS:
		if read_pos[current] >= buckets[current].size():
			current += 1
			continue
		var c := buckets[current][read_pos[current]]
		read_pos[current] += 1
		if _world.hex_land[c]:
			_order.append(c)
		for dir in 6:
			var n := HexGrid.neighbour(c, dir)
			if n < 0 or visited[n] or not _world.hex_land[n]:
				continue
			visited[n] = 1
			_down[n] = c
			# Filling hollows: a hex is never lower than the one it drains into.
			filled[n] = maxf(_height[n], filled[c] + 0.00001)
			var b := maxi(_bucket(filled[n]), current)
			buckets[b].append(n)


func _accumulate_flow() -> void:
	hex_flow.resize(HexGrid.COUNT)
	hex_flow.fill(0.0)
	# From the highest hex to the lowest, so each hex has received all of its
	# upstream water before passing it on.
	for i in range(_order.size() - 1, -1, -1):
		var h := _order[i]
		# More rain falls on high ground.
		hex_flow[h] += 1.0 + 1.5 * clampf((_height[h] - 0.45) / 0.2, 0.0, 1.0)
		var d := _down[h]
		if d >= 0 and _world.hex_land[d]:
			hex_flow[d] += hex_flow[h]


func _is_river(h: int) -> bool:
	return _world.hex_land[h] and hex_flow[h] >= RIVER_MIN_FLOW


func _trace_rivers() -> void:
	# Count how many river hexes flow into each hex. Sources have none.
	var inflows := PackedInt32Array()
	inflows.resize(HexGrid.COUNT)
	for h in HexGrid.COUNT:
		if _is_river(h) and _down[h] >= 0:
			inflows[_down[h]] += 1

	# Trace from each source. Start with the biggest so main rivers are traced
	# first and tributaries stop where they join them.
	var sources: Array[int] = []
	for h in HexGrid.COUNT:
		if _is_river(h) and inflows[h] == 0:
			sources.append(h)
	sources.sort_custom(func(a: int, b: int) -> bool: return hex_flow[a] > hex_flow[b])

	var river_of_hex := PackedInt32Array()   # which traced river owns each hex
	river_of_hex.resize(HexGrid.COUNT)
	river_of_hex.fill(-1)
	var joins: Array[int] = []               # the river each one flows into, or -1
	var hex_paths: Array[PackedInt32Array] = []

	for source in sources:
		var path := PackedInt32Array()
		var joins_river := -1
		var h := source
		while true:
			path.append(h)
			if not _world.hex_land[h]:
				break  # reached the sea
			if path.size() > 1 and river_of_hex[h] >= 0:
				joins_river = river_of_hex[h]
				break  # joined a river traced earlier
			river_of_hex[h] = hex_paths.size()
			h = _down[h]
			if h < 0:
				break
		if path.size() >= 3:
			hex_paths.append(path)
			joins.append(joins_river)
		else:
			# Too short to draw; let tributaries treat these hexes as unclaimed.
			for p in path:
				if river_of_hex[p] == hex_paths.size():
					river_of_hex[p] = -1

	# Turn hex paths into smooth lines.
	for path in hex_paths:
		var points := PackedVector2Array()
		var flows := PackedFloat32Array()
		for i in path.size():
			var id := path[i]
			var p := HexGrid.center(id) + _jitter(id)
			if i == path.size() - 1 and not _world.hex_land[id]:
				# River mouth: stop part of the way into the sea hex.
				p = points[i - 1].lerp(p, 0.6)
			points.append(p)
			flows.append(hex_flow[id] if _world.hex_land[id] else hex_flow[path[i - 1]])
		var smooth := _smooth(points, flows)
		rivers.append({"points": smooth[0], "flows": smooth[1]})

	# Make each tributary end exactly on the river it joins.
	for i in rivers.size():
		if joins[i] < 0:
			continue
		var points: PackedVector2Array = rivers[i].points
		var target: PackedVector2Array = rivers[joins[i]].points
		var end := points[points.size() - 1]
		var best := target[0]
		for t in target:
			if t.distance_squared_to(end) < best.distance_squared_to(end):
				best = t
		points[points.size() - 1] = best
		rivers[i].points = points


## A small fixed offset for each hex, so river bends do not sit on a grid.
func _jitter(id: int) -> Vector2:
	return Vector2(MapNoise.hash01(id, 1) - 0.5, MapNoise.hash01(id, 2) - 0.5) * 4.0


## Chaikin smoothing: replace every corner with two points a quarter of the
## way along each side. Twice over, this turns zig-zags into gentle curves.
## The first and last points stay where they are.
func _smooth(points: PackedVector2Array, flows: PackedFloat32Array) -> Array:
	for pass_number in 2:
		var p2 := PackedVector2Array([points[0]])
		var f2 := PackedFloat32Array([flows[0]])
		for i in points.size() - 1:
			p2.append(points[i].lerp(points[i + 1], 0.25))
			p2.append(points[i].lerp(points[i + 1], 0.75))
			f2.append(flows[i])
			f2.append(flows[i + 1])
		p2.append(points[points.size() - 1])
		f2.append(flows[flows.size() - 1])
		points = p2
		flows = f2
	return [points, flows]
