## RoadNetwork: the roads and railways, made at the start of the game.
##
## Ported from the prototype's genRoads(): each line is the cheapest route
## between two places over the movement grid, avoiding the sea and preferring
## flat land, and re-using roads already built (so lines join up into a network).
## Changed for 1900, when railways were how armies and goods moved:
## - a railway from each capital to each of its towns,
## - a road from each capital to its fort and balloon post,
## - a road across each land border, between the nearest towns of the two countries.
## Lines stay inside the country (or the two countries, for border roads).
class_name RoadNetwork
extends RefCounted

## Lines longer than this many cells are not built (the prototype's limit).
const MAX_CELLS := 160
## Border roads only join towns closer than this (km).
const MAX_BORDER_ROAD_KM := 700.0

## Each line: { "points": PackedVector2Array (smoothed, in km), "rail": bool }.
var lines: Array = []

var _grid: MovementGrid
# Building costs for each group of countries, keyed by the sorted ids. Kept
# up to date as lines are added, so later lines re-use earlier ones.
var _costs := {}


## places: for each country id, the installations its roads lead to
## (Array of Vector2 positions).
func build(grid: MovementGrid, politics: PoliticalMap, places: Dictionary) -> void:
	_grid = grid
	lines = []
	for c in politics.country_list():
		if c.cities.is_empty():
			continue
		var capital := c.cities[0].position
		for i in range(1, c.cities.size()):
			_add_line(capital, c.cities[i].position, true, [c.id])
		for p: Vector2 in places.get(c.id, []):
			_add_line(capital, p, false, [c.id])
	for a in politics.country_list():
		for b_id in politics.neighbours[a.id]:
			if b_id < a.id:
				continue
			var b := politics.countries[b_id]
			var pair: Array = []
			var nearest := INF
			for ca in a.cities:
				for cb in b.cities:
					var d := Globe.distance(ca.position, cb.position)
					if d < nearest:
						nearest = d
						pair = [ca.position, cb.position]
			if nearest < MAX_BORDER_ROAD_KM:
				_add_line(pair[0], pair[1], false, [a.id, b_id])


func _add_line(from: Vector2, to: Vector2, rail: bool, countries: Array) -> void:
	var cost := _cost_for(countries)
	var cells := MovementGrid.a_star(MovementGrid.cell_at(from), MovementGrid.cell_at(to), cost, 0.5)
	if cells.is_empty() or cells.size() > MAX_CELLS:
		return
	var level := MovementGrid.Way.RAIL if rail else MovementGrid.Way.ROAD
	for c in cells:
		_grid.way[c] = maxi(_grid.way[c], level)
		# Every group's costs learn about the new line, so later lines join it.
		for key: String in _costs:
			if _costs[key][c] != INF:
				_costs[key][c] = 0.5
	var points := PackedVector2Array([from])
	for i in range(1, cells.size() - 1):
		points.append(MovementGrid.centre(cells[i]))
	points.append(to)
	lines.append({"points": _smooth(_smooth(points)), "rail": rail})


## The prototype's roadCost: flat land is cheap, hills dearer, mountains much
## dearer, an existing road cheapest. Cells outside the countries are closed.
func _cost_for(countries: Array) -> PackedFloat32Array:
	var sorted := countries.duplicate()
	sorted.sort()
	var key := str(sorted)
	if _costs.has(key):
		return _costs[key]
	var cost := PackedFloat32Array()
	cost.resize(MovementGrid.COUNT)
	for c in MovementGrid.COUNT:
		if not _grid.land[c] or not (_grid.owner[c] in countries):
			cost[c] = INF
		elif _grid.way[c] != MovementGrid.Way.NONE:
			cost[c] = 0.5
		else:
			match _grid.terrain[c]:
				WorldMap.Terrain.PEAKS:
					cost[c] = 8.0
				WorldMap.Terrain.MOUNTAINS:
					cost[c] = 4.0
				WorldMap.Terrain.HILLS:
					cost[c] = 1.6
				WorldMap.Terrain.FOREST:
					cost[c] = 1.2
				_:
					cost[c] = 1.0
	_costs[key] = cost
	return cost


## Rounds off corners (Chaikin's method, as the prototype did): every corner
## is replaced by two points a quarter of the way along each side.
static func _smooth(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() < 3:
		return points
	var out := PackedVector2Array([points[0]])
	for i in points.size() - 1:
		out.append(points[i].lerp(points[i + 1], 0.25))
		out.append(points[i].lerp(points[i + 1], 0.75))
	out.append(points[points.size() - 1])
	return out
