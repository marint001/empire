## RoadNetwork: the roads and railways of the whole map.
##
## The network is made of links. A link joins two neighbouring movement cells
## (20 km squares) and can carry a railway, a road or both, each of some tier
## (data/ways.json: steam railway, diesel railway... country road, paved road...).
## Every cell with a link has a node: the town or fort there, or else a good
## low spot near the middle of the cell. Between two nodes a link curves
## smoothly into the next one, winds a little (more in the mountains), and
## crosses rivers on bridges. Units on the road follow exactly these curves.
##
## The first lines are made at the start of the game, ported from the
## prototype's genRoads(): each line is the cheapest route between two places,
## avoiding the sea and preferring flat land, and joining lines already built.
## Changed for 1900, when railways were how armies and goods moved:
## - a railway from each capital to each of its towns, and to the middle of
##   its border, where its army stands (armies lived off such railways),
## - a road from each capital to its fort, balloon post and harbour,
## - a road across each land border, between the nearest towns of the two countries.
## Later ones are built by the player and the computer countries (RoadWorks).
class_name RoadNetwork
extends RefCounted

## A link was built or upgraded: its cells and those next to it look different.
signal links_changed(changed: Array)

const DATA_PATH := "res://data/ways.json"
## Lines longer than this many cells are not built (the prototype's limit).
const MAX_CELLS := 160
## Border roads only join towns closer than this (km).
const MAX_BORDER_ROAD_KM := 700.0
## A link is drawn and travelled as this many straight pieces.
const PIECES := 14
## In `ways`: bits 0 to 7 are railways leaving in the 8 directions of
## MovementGrid.STEPS, bits 8 to 15 roads, and this one marks a port.
const PORT_BIT := 1 << 16
## How much dearer than on the plains it is to build through a cell.
const BUILDING_COSTS := {WorldMap.Terrain.PEAKS: 8.0, WorldMap.Terrain.MOUNTAINS: 4.0, WorldMap.Terrain.HILLS: 1.6, WorldMap.Terrain.FOREST: 1.2,
		WorldMap.Terrain.DESERT: 1.2, WorldMap.Terrain.JUNGLE: 1.8, WorldMap.Terrain.TUNDRA: 1.8, WorldMap.Terrain.ICE: 8.0}


## One stretch of road or railway between two neighbouring cells, a < b.
class Link:
	var a := 0
	var b := 0
	## Tier of the railway and of the road: 0 = none, 1 = the first kind in ways.json.
	var rail := 0
	var road := 0
	## The two lines from a to b, in km (roads wind more than railways).
	var rail_points := PackedVector2Array()
	var road_points := PackedVector2Array()
	## 1 for each point on a bridge.
	var rail_bridges := PackedByteArray()
	var road_bridges := PackedByteArray()

	func points(by_rail: bool) -> PackedVector2Array:
		return rail_points if by_rail else road_points


## The data file, as read.
var data := {}
## Vector2i(a, b) with a < b -> Link, for everything built.
var links := {}
## For each cell, which directions railways and roads leave in (see PORT_BIT).
var ways := PackedInt32Array()

var _world: WorldMap
var _grid: MovementGrid
# Cell -> Array of the cells it is linked to, built or planned.
var _neighbours := {}
# Links under construction, like `links`.
var _planned := {}
# Cell -> where its lines meet.
var _nodes := {}
var _noise := FastNoiseLite.new()
# River pieces near each cell: cell -> PackedVector2Array of pairs of points.
var _river_pieces := {}
# Building costs while the first lines are made, and for which countries they are.
var _costs := PackedFloat32Array()
var _costs_of := []
# BUILDING_COSTS for every terrain.
# Tables for rail_km(): 1 km per km, and no way at all.
var _even := PackedFloat32Array()
var _closed := PackedFloat32Array()
var _by_terrain := PackedFloat32Array()


## places: for each country id, the installations its roads lead to
## (Array of Vector2 positions). fronts: where its army stands, country id ->
## position.
func build(world: WorldMap, grid: MovementGrid, politics: PoliticalMap, places: Dictionary,
		fronts: Dictionary) -> void:
	_world = world
	_grid = grid
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	ways.resize(MovementGrid.COUNT)
	_noise.seed = MapNoise.SEED
	_noise.frequency = 1.0 / 18.0  # bends about 18 km long
	_noise.fractal_octaves = 2
	for river: Dictionary in world.rivers:
		var points: PackedVector2Array = river.points
		for i in points.size() - 1:
			var cell := MovementGrid.cell_at((points[i] + points[i + 1]) / 2.0)
			if not _river_pieces.has(cell):
				_river_pieces[cell] = PackedVector2Array()
			_river_pieces[cell].append(points[i])
			_river_pieces[cell].append(points[i + 1])
	# Lines meet in the towns, and at the forts and harbours.
	for city in politics.cities:
		_nodes[MovementGrid.cell_at(city.position)] = city.position
	for side: int in places:
		for p: Vector2 in places[side]:
			if not _nodes.has(MovementGrid.cell_at(p)):
				_nodes[MovementGrid.cell_at(p)] = p

	for c in politics.country_list():
		if c.cities.is_empty():
			continue
		if MapPlan.is_earth():
			_join_towns(c, politics, places.get(c.id, []))
			continue
		var capital := c.cities[0].position
		for i in range(1, c.cities.size()):
			_add_line(capital, c.cities[i].position, true, [c.id])
		if fronts.has(c.id):
			_add_line(capital, fronts[c.id], true, [c.id])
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
	_costs.clear()
	_costs_of = []
	_shape_all(links.values())


# ---------------------------------------------------------------- questions

## The link between two cells, or null. With `planned`, also ones under construction.
func link_between(a: int, b: int, planned := false) -> Link:
	var key := Vector2i(mini(a, b), maxi(a, b))
	if links.has(key):
		return links[key]
	return _planned.get(key) if planned else null


func has_rail(cell: int) -> bool:
	return ways[cell] & 0xff != 0


func has_way(cell: int) -> bool:
	return ways[cell] & 0xffff != 0


## Where the lines through a cell meet (its centre if there are none).
func node_of(cell: int) -> Vector2:
	return _nodes.get(cell, MovementGrid.centre(cell))


## Where lines through a cell meet, or would meet if one were built.
func spot(cell: int) -> Vector2:
	return _nodes[cell] if _nodes.has(cell) else _good_spot(cell)


## How many times a straight line between two cells crosses water.
func crossings(a: int, b: int) -> int:
	var line := Link.new()
	line.a = mini(a, b)
	line.b = maxi(a, b)
	line.rail_bridges = _bridges(PackedVector2Array([spot(a), (spot(a) + spot(b)) / 2.0, spot(b)]), line)
	return bridge_count(line, true)


## Tier number `tier` (from 1) of the railways or roads in data/ways.json.
func kind(rail: bool, tier: int) -> Dictionary:
	var list: Array = data["rail" if rail else "road"]
	return list[clampi(tier - 1, 0, list.size() - 1)]


## The best tier among the railways (or roads) that leave a cell; 0 if none.
func tier_at(cell: int, rail: bool) -> int:
	var best := 0
	for n: int in _neighbours.get(cell, []):
		var link := link_between(cell, n)
		if link != null:
			best = maxi(best, link.rail if rail else link.road)
	return best


## The points of a link when travelling from one of its cells to the other.
func points_from(link: Link, from_cell: int, by_rail: bool) -> PackedVector2Array:
	var points := link.points(by_rail)
	if from_cell != link.a:
		points = points.duplicate()
		points.reverse()
	return points


## "Steam railway", "Country road", both, or "" within `km` of a point.
func describe_at(p: Vector2, km: float) -> String:
	var cell := MovementGrid.cell_at(p)
	if cell < 0:
		return ""
	var found := {}
	for i in 9:
		var row := cell / MovementGrid.COLS + i / 3 - 1
		if row < 0 or row >= MovementGrid.ROWS:
			continue
		var c := row * MovementGrid.COLS + posmod(cell % MovementGrid.COLS + i % 3 - 1, MovementGrid.COLS)
		for n: int in _neighbours.get(c, []):
			var link := link_between(c, n)
			if link == null or c != link.a:
				continue
			for rail: bool in [true, false]:
				var tier := link.rail if rail else link.road
				var points := link.points(rail)
				for k in (points.size() - 1 if tier > 0 else 0):
					if Geometry2D.get_closest_point_to_segment(p, points[k], points[k + 1]).distance_to(p) < km:
						found[rail] = kind(rail, tier).name
						break
	return " and ".join(PackedStringArray(found.values()))


## Km by railway from a cell to a few others (INF: not at all), at most `radius`
## cells away. Counted from cell to cell, not along the curves: quick, for the
## big networks of the Earth.
func rail_km(from: int, to: PackedInt32Array, radius: int) -> PackedFloat32Array:
	if _even.size() != MovementGrid.COUNT:
		_even.resize(MovementGrid.COUNT)
		_even.fill(1.0)
		_closed.resize(MovementGrid.COUNT)
		_closed.fill(INF)
	return MovementGrid.native.hours_to(from, to, _even, [], _closed, _even, ways, Vector2i(MovementGrid.COLS, MovementGrid.ROWS),
			MovementGrid.CELL_KM, radius, true)


## Km by railway from a cell to every cell the railways reach: cell -> km.
func rail_distances(from: int) -> Dictionary:
	var best := {from: 0.0}
	var heap := MinHeap.new()
	heap.push(from, 0.0)
	while not heap.is_empty():
		var g := heap.top_cost()
		var c := heap.pop()
		if g > best[c] + 0.01:  # the heap rounds a little
			continue
		for n: int in _neighbours.get(c, []):
			var link := link_between(c, n)
			if link == null or link.rail == 0:
				continue
			var d := g + Globe.distance(node_of(c), node_of(n))
			if d < best.get(n, INF):
				best[n] = d
				heap.push(n, d)
	return best


# ---------------------------------------------------------------- building

## Lay a railway or road of some tier between two neighbouring cells.
func add_link(from: int, to: int, rail: bool, tier: int) -> void:
	var link := _join(from, to)
	var key := Vector2i(link.a, link.b)
	_planned.erase(key)
	links[key] = link
	if rail:
		link.rail = maxi(link.rail, tier)
	else:
		link.road = maxi(link.road, tier)
	var shift := 0 if rail else 8
	ways[from] |= 1 << (MovementGrid.direction(from, to) + shift)
	ways[to] |= 1 << (MovementGrid.direction(to, from) + shift)


## Mark a line as under construction, so its curves are known in advance.
func plan_line(cells: PackedInt32Array) -> void:
	for i in cells.size() - 1:
		_join(cells[i], cells[i + 1])
	_reshape(cells)


## Forget the parts of a line that were never built.
func drop_plan(cells: PackedInt32Array) -> void:
	for i in cells.size() - 1:
		var key := Vector2i(mini(cells[i], cells[i + 1]), maxi(cells[i], cells[i + 1]))
		if _planned.has(key):
			_planned.erase(key)
			_neighbours[key.x].erase(key.y)
			_neighbours[key.y].erase(key.x)
	_reshape(cells)


## The link between two cells, made (as planned) if there is none yet.
func _join(from: int, to: int) -> Link:
	var link := link_between(from, to, true)
	if link != null:
		return link
	link = Link.new()
	link.a = mini(from, to)
	link.b = maxi(from, to)
	_planned[Vector2i(link.a, link.b)] = link
	for pair: Array in [[from, to], [to, from]]:
		if not _neighbours.has(pair[0]):
			_neighbours[pair[0]] = []
		_neighbours[pair[0]].append(pair[1])
		if not _nodes.has(pair[0]):
			_nodes[pair[0]] = _good_spot(pair[0])
	return link


## Work out the curves again for the links that touch these cells.
func _reshape(cells: PackedInt32Array) -> void:
	var changed := {}
	for c in cells:
		for n: int in _neighbours.get(c, []):
			changed[Vector2i(mini(c, n), maxi(c, n))] = true
	var list: Array = []
	for key: Vector2i in changed:
		var link := link_between(key.x, key.y, true)
		_shape(link)
		list.append(link)
	links_changed.emit(list)


## Tell the drawing that a link was built or upgraded.
func link_built(from: int, to: int) -> void:
	links_changed.emit([link_between(from, to)])


# ---------------------------------------------------------------- shape

## A low, dry spot near the middle of a cell, where a road would go.
func _good_spot(cell: int) -> Vector2:
	var centre := MovementGrid.centre(cell)
	var best := centre
	var best_score := INF
	for y in range(-1, 2):
		for x in range(-1, 2):
			var p := centre + Vector2(x, y) * 4.5 + Vector2(_noise.get_noise_2dv(centre + Vector2(x, y) * 50.0),
					_noise.get_noise_2dv(centre - Vector2(x, y) * 50.0)) * 3.0
			var score := _world.height_at(p.x, p.y) * 10.0 + absf(_noise.get_noise_2dv(p * 3.0))
			if not _world.is_land_at(p.x, p.y):
				score += 100.0
			if score < best_score:
				best_score = score
				best = p
	return best


## Work out the curves of a link from where its neighbours are.
func _shape(link: Link) -> void:
	var from: Vector2 = _nodes[link.a]
	var to: Vector2 = _nodes[link.b]
	var length := from.distance_to(to)
	var leave := _leaving(link.a, link.b) * length
	var arrive := -_leaving(link.b, link.a) * length
	var rough: float = 1.8 if _is_rough(_grid.terrain[link.a]) or _is_rough(_grid.terrain[link.b]) else 1.0
	for rail: bool in [true, false]:
		var winding := (1.6 if rail else 4.0) * rough  # km to the side, at most
		var points := PackedVector2Array()
		for i in PIECES + 1:
			var t := float(i) / PIECES
			# A Hermite curve: leaves and arrives in the given directions.
			var p := from * (2 * t * t * t - 3 * t * t + 1) + leave * (t * t * t - 2 * t * t + t) \
					+ to * (3 * t * t - 2 * t * t * t) + arrive * (t * t * t - t * t)
			# Winding, fading out towards the nodes so that links still meet.
			var off := _noise.get_noise_2d(p.x + (0.0 if rail else 5000.0), p.y) * winding * sin(PI * t)
			var aside := (to - from).orthogonal() / maxf(length, 0.1)
			p += aside * off
			if i > 0 and i < PIECES and not _world.is_land_at(p.x, p.y):
				# Keep to the shore where a small detour does it.
				for step: float in [2.0, -2.0, 4.0, -4.0]:
					var q := p + aside * step
					if _world.is_land_at(q.x, q.y):
						p = q
						break
			points.append(p)
		var bridges := _bridges(points, link)
		if rail:
			link.rail_points = points
			link.rail_bridges = bridges
		else:
			link.road_points = points
			link.road_bridges = bridges


## The direction in which a line leaves a cell towards `to`. If another line
## arrives from roughly the other side, both share one direction there, so
## they join without a kink.
func _leaving(cell: int, to: int) -> Vector2:
	var here: Vector2 = _nodes[cell]
	var out := (_nodes[to] as Vector2 - here).normalized()
	var straightest := out
	var best := -0.35  # turns sharper than about 110 degrees keep their corner
	for n: int in _neighbours[cell]:
		if n == to:
			continue
		var other := (_nodes[n] as Vector2 - here).normalized()
		if out.dot(other) < best:
			best = out.dot(other)
			straightest = (out - other).normalized()
	return straightest


## Which points of a line are on a bridge: over a river or over water.
func _bridges(points: PackedVector2Array, link: Link) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(points.size())
	var rivers := PackedVector2Array()
	for y in range(mini(link.a, link.b) / MovementGrid.COLS - 1, maxi(link.a, link.b) / MovementGrid.COLS + 2):
		for x in range(mini(link.a % MovementGrid.COLS, link.b % MovementGrid.COLS) - 1,
				maxi(link.a % MovementGrid.COLS, link.b % MovementGrid.COLS) + 2):
			rivers.append_array(_river_pieces.get(y * MovementGrid.COLS + x, PackedVector2Array()))
	for i in points.size() - 1:
		var wet := not _world.is_land_at(points[i].x, points[i].y)
		for k in range(0, rivers.size(), 2):
			if wet:
				break
			wet = Geometry2D.segment_intersects_segment(points[i], points[i + 1], rivers[k], rivers[k + 1]) != null
		if wet:
			out[i] = 1
			out[i + 1] = 1
	return out


## How many bridges a planned or built link has.
func bridge_count(link: Link, rail: bool) -> int:
	var flags := link.rail_bridges if rail else link.road_bridges
	var count := 0
	for i in flags.size():
		if flags[i] and (i == 0 or not flags[i - 1]):
			count += 1
	return count


# ---------------------------------------------------------------- the first lines

## On the Earth a country can have a hundred towns, on several continents: a
## railway joins those on the same land mass in the shortest way, with a few more
## between towns near each other. A road leads to each fort and harbour from the
## nearest town.
func _join_towns(c: Country, politics: PoliticalMap, places: Array) -> void:
	var on_island := {}
	for city in c.cities:
		var island := politics.island_of(city.hex)
		if not on_island.has(island):
			on_island[island] = PackedVector2Array()
		on_island[island].append(city.position)
	for towns: PackedVector2Array in on_island.values():
		# Prim's way: always the shortest step from a town that is joined to one that is not.
		var from := PackedInt32Array()
		var gap := PackedFloat32Array()
		from.resize(towns.size())
		gap.resize(towns.size())
		gap.fill(INF)
		gap[0] = 0.0
		var joined := {}
		while joined.size() < towns.size():
			var next := -1
			for i in towns.size():
				if not joined.has(i) and (next < 0 or gap[i] < gap[next]):
					next = i
			joined[next] = true
			if next != 0:
				_add_line(towns[from[next]], towns[next], true, [c.id])
			for i in towns.size():
				var d := Globe.distance(towns[next], towns[i])
				if not joined.has(i) and d < gap[i]:
					gap[i] = d
					from[i] = next
		for i in towns.size():
			# The second nearest town: rings instead of dead ends.
			var near := []
			for k in towns.size():
				if k != i:
					near.append([Globe.distance(towns[i], towns[k]), k])
			near.sort()
			if near.size() > 1 and near[1][0] < 450.0 and near[1][1] > i:
				_add_line(towns[i], towns[near[1][1]], true, [c.id])
	for p: Vector2 in places:
		var best: City = c.cities[0]
		for city in c.cities:
			if Globe.distance_squared(city.position, p) < Globe.distance_squared(best.position, p):
				best = city
		_add_line(best.position, p, false, [c.id])


## Roads that have always been there (see RoadWorks.bring_up_to_date). Each is
## [the new town, where to, the country].
func add_roads(list: Array) -> void:
	for road: Array in list:
		var cell := MovementGrid.cell_at(road[0])
		if not _nodes.has(cell):
			_nodes[cell] = road[0]
		_add_line(road[0], road[1], false, [road[2]])
	_costs.clear()
	_costs_of = []
	# The curves of the new ones, and of those that they join.
	var touched := {}
	for link: Link in links.values():
		if link.road_points.is_empty():
			for cell: int in [link.a, link.b]:
				for other: int in _neighbours[cell]:
					touched[link_between(cell, other)] = true
	_shape_all(touched.keys())


## Each link's shape only depends on where the lines meet: all cores at once.
func _shape_all(list: Array) -> void:
	if list.is_empty():
		return
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: _shape(list[i]), list.size(), -1, false, "Roads")
	WorkerThreadPool.wait_for_group_task_completion(task)


func _add_line(from: Vector2, to: Vector2, rail: bool, countries: Array) -> void:
	var cost := _cost_for(countries)
	var cells := MovementGrid.a_star(MovementGrid.cell_at(from), MovementGrid.cell_at(to), cost, 0.5)
	if cells.is_empty() or cells.size() > MAX_CELLS:
		return
	for i in cells.size() - 1:
		add_link(cells[i], cells[i + 1], rail, 1)
	# Later lines join the new one.
	for c in cells:
		if cost[c] != INF:
			_costs[c] = 0.5


## The prototype's roadCost: flat land is cheap, hills dearer, mountains much
## dearer, an existing line cheapest. Cells outside the countries are closed.
func _cost_for(countries: Array) -> PackedFloat32Array:
	var sorted := countries.duplicate()
	sorted.sort()
	if _costs_of != sorted:
		_costs_of = sorted
		_costs = land_costs(countries, 0xffff, 0.5)
	return _costs


## How hard it is to build through each cell held by these countries (INF
## elsewhere). Cells with a line of the kinds in `reuse` (bits of `ways`)
## cost only `reuse_cost`, so new lines join it.
func land_costs(countries: Array, reuse: int, reuse_cost: float) -> PackedFloat32Array:
	if _by_terrain.is_empty():
		_by_terrain.resize(256)
		_by_terrain.fill(1.0)
		for terrain: int in BUILDING_COSTS:
			_by_terrain[terrain] = BUILDING_COSTS[terrain]
	var allowed := PackedByteArray()
	allowed.resize(256)
	for id: int in countries:
		allowed[id] = 1
	return MapTables.building_costs(_grid.land, _grid.owner, _grid.terrain, ways, allowed, _by_terrain, reuse, reuse_cost)


static func _is_rough(terrain: int) -> bool:
	return terrain >= WorldMap.Terrain.HILLS and terrain != WorldMap.Terrain.DESERT
