## MovementGrid: the map cut into 20 km squares ("cells") for finding routes
## (MapPlan can set another size).
##
## Ported from the prototype: routes are planned on this coarse grid (256 x
## 130 cells, wrapping around east to west) instead of the 10 km hexes, which keeps route finding cheap.
## Each cell knows whether it is land, its terrain and which country holds it.
## Roads and railways between cells are in RoadNetwork.
##
## Cell number = row * COLS + column. Moves go to the 8 surrounding cells
## (diagonals too), but never cut the corner of a sea or blocked cell.
class_name MovementGrid
extends RefCounted

static var CELL_KM := 20.0
static var COLS := 256  # 5120 / 20
static var ROWS := 130  # 2600 / 20
static var COUNT := COLS * ROWS

## The same searches in C++ (native/src/route_search.cpp), many times as fast.
## null where the library is missing: then the ones below are used. Both must
## always give the same routes (tests/test_native.gd).
static var native: Object = ClassDB.instantiate("RouteSearch") if ClassDB.class_exists("RouteSearch") else null

## 1 for land cells, 0 for sea.
var land := PackedByteArray()
## The terrain kind at each cell's centre (a WorldMap.Terrain value).
var terrain := PackedByteArray()
## The country holding each cell (its centre hex); 0 for sea.
var owner := PackedByteArray()

# The hex that decides who holds each cell, and the other way round.
var _hex_of_cell := PackedInt32Array()
var _cells_of_hex := {}

# The 8 directions: column change, row change, and the step length in cells.
const STEPS := [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(0, 1, 1), Vector3(0, -1, 1),
		Vector3(1, 1, 1.41421356), Vector3(1, -1, 1.41421356), Vector3(-1, 1, 1.41421356),
		Vector3(-1, -1, 1.41421356)]


## Only for MapPlan.
static func set_size(width_km: float, height_km: float, cell_km: float) -> void:
	CELL_KM = cell_km
	COLS = roundi(width_km / cell_km)
	ROWS = ceili(height_km / cell_km)
	COUNT = COLS * ROWS


func setup(world: WorldMap, politics: PoliticalMap) -> void:
	var here := MapTables.cells(world.heights, world.terrain, Vector2i(WorldMap.IMAGE_WIDTH, WorldMap.IMAGE_HEIGHT), WorldMap.PIXELS_PER_KM,
			WorldMap.SEA_LEVEL, Vector2i(COLS, ROWS), CELL_KM)
	land = here[0]
	terrain = here[1]
	update_owners(politics)


## Copy who holds each cell from the hex territory: the holder of the hex at
## the cell's centre, or of the nearest land hex on a ragged coast.
func update_owners(politics: PoliticalMap) -> void:
	if _hex_of_cell.is_empty():
		_hex_of_cell.resize(COUNT)
		_hex_of_cell.fill(-1)
		for c in COUNT:
			if not land[c]:
				continue
			var p := centre(c)
			var h := HexGrid.hex_at(p.x, p.y)
			if politics.owner_of(h) == 0:
				h = politics.land_hex_near(p)
			_hex_of_cell[c] = h
			if h >= 0:
				if not _cells_of_hex.has(h):
					_cells_of_hex[h] = PackedInt32Array()
				_cells_of_hex[h].append(c)
	owner = MapTables.holders(_hex_of_cell, politics.owner)


## The same for a few cells only, after captures.
func update_cells(cells: PackedInt32Array, politics: PoliticalMap) -> void:
	for c in cells:
		owner[c] = politics.owner_of(_hex_of_cell[c])


## The cells whose holder follows this hex (usually none or one).
func cells_of_hex(h: int) -> PackedInt32Array:
	return _cells_of_hex.get(h, PackedInt32Array())


## The cell containing a point in km, or -1 north or south of the map.
static func cell_at(p: Vector2) -> int:
	var i := floori(p.x / CELL_KM)
	var j := floori(p.y / CELL_KM)
	if j < 0 or j >= ROWS:
		return -1
	return j * COLS + posmod(i, COLS)


## Columns between two columns, the short way around the world.
static func column_gap(a: int, b: int) -> int:
	var d := absi(a - b)
	return mini(d, COLS - d)


## True if two cells touch (including corners).
static func adjacent(a: int, b: int) -> bool:
	return column_gap(a % COLS, b % COLS) <= 1 and absi(a / COLS - b / COLS) <= 1


## The direction (an index of STEPS) from a cell to one next to it, or -1.
static func direction(from: int, to: int) -> int:
	var dx := posmod(to % COLS - from % COLS + 1, COLS) - 1
	var dy := to / COLS - from / COLS
	for i in 8:
		if int(STEPS[i].x) == dx and int(STEPS[i].y) == dy:
			return i
	return -1


## The centre of a cell, in km.
static func centre(c: int) -> Vector2:
	return Vector2((c % COLS + 0.5) * CELL_KM, (c / COLS + 0.5) * CELL_KM)


## Shortest route from cell `start` to cell `goal` with A* search.
## `cost` holds, for each cell, how long 1 km through it takes (any unit:
## hours, or just "effort"); INF means it cannot be entered. `min_cost` must
## be the smallest cost anywhere, so the search can estimate what is left.
## Returns the cells from start to goal, or an empty array if there is no route.
## Like the prototype, the goal cell can always be entered (at `goal_cost` at
## most), because towns and targets often sit in a cell that is mostly sea
## or just across a border.
## (The prototype's astar(), made to work with a table of costs.)
static func a_star(start: int, goal: int, cost: PackedFloat32Array, min_cost: float,
		goal_cost := 2.0) -> PackedInt32Array:
	if native != null:
		return native.a_star(start, goal, cost, Vector2i(COLS, ROWS), CELL_KM, min_cost, goal_cost)
	var none := PackedInt32Array()
	if start < 0 or goal < 0:
		return none
	if cost[goal] > goal_cost:
		cost = cost.duplicate()  # the table is shared: change only a copy
		cost[goal] = goal_cost
	var best := PackedFloat32Array()
	best.resize(COUNT)
	best.fill(INF)
	var came_from := PackedInt32Array()
	came_from.resize(COUNT)
	came_from.fill(-1)
	var done := PackedByteArray()
	done.resize(COUNT)
	var goal_col := goal % COLS
	var goal_row := goal / COLS
	var heap := MinHeap.new()
	best[start] = 0.0
	heap.push(start, 0.0)
	while not heap.is_empty():
		var c := heap.pop()
		if c == goal:
			return route(came_from, start, goal)
		if done[c]:
			continue
		done[c] = 1
		# The start cell counts as easy to leave, even if the unit stands
		# somewhere it could not walk into (for example just over a border).
		var here := 1.0 if c == start else cost[c]
		var cx := c % COLS
		var cy := c / COLS
		for step: Vector3 in STEPS:
			var nx := cx + int(step.x)
			var ny := cy + int(step.y)
			if ny < 0 or ny >= ROWS:
				continue
			if nx < 0:
				nx += COLS
			elif nx >= COLS:
				nx -= COLS
			var n := ny * COLS + nx
			if done[n] or cost[n] == INF:
				continue
			# No cutting corners past cells that cannot be entered.
			if step.z > 1.0 and (cost[cy * COLS + nx] == INF or cost[ny * COLS + cx] == INF):
				continue
			var g := best[c] + step.z * CELL_KM * (here + cost[n]) * 0.5
			if g < best[n]:
				best[n] = g
				came_from[n] = c
				var left := Vector2(column_gap(nx, goal_col), ny - goal_row).length() * CELL_KM * min_cost
				heap.push(n, g + left)
	return none


## Dijkstra's search from several starting cells at once, spreading out no
## further than `radius` cells from `around` (0 = no limit). `starts` maps
## cell -> starting cost. Marches across open land, and faster along the roads
## and railways that link two cells. Fills `best` (hours to reach each cell)
## and `came_from` (the step before), and returns them as [best, came_from].
## With `only_ways`, the search keeps to roads and railways.
## `lanes` adds extra connections between far-apart cells, such as sea lanes:
## cell -> Array of [other cell, hours].
static func spread(starts: Dictionary, costs: RouteCosts, around: int, radius: int,
		only_ways := false, lanes: Dictionary = {}) -> Array:
	if native != null:
		return native.spread(starts, costs.open, costs.limits(), costs.road, costs.rail, costs.ways, Vector2i(COLS, ROWS), CELL_KM,
				around, radius, only_ways, lanes)
	var cost := costs.table()
	var ways := costs.ways
	var best := PackedFloat32Array()
	best.resize(COUNT)
	best.fill(INF)
	var came_from := PackedInt32Array()
	came_from.resize(COUNT)
	came_from.fill(-1)
	# Cells already worked out. Each is done once: `best` is rounded to 32 bits,
	# so of two equally quick ways the second can look a hair better, and the
	# cell is in the heap twice. Without this, every copy makes more copies, and
	# a long search over even ground hardly ever ends.
	var done := PackedByteArray()
	done.resize(COUNT)
	var heap := MinHeap.new()
	for c: int in starts:
		best[c] = starts[c]
		heap.push(c, starts[c])
	var ax := around % COLS
	var ay := around / COLS
	var limited := radius > 0
	while not heap.is_empty():
		var g := heap.top_cost()
		var c := heap.pop()
		if done[c]:
			continue  # an old entry: already reached at least as quickly
		done[c] = 1
		var here := cost[c] if cost[c] != INF else 1.0
		if lanes.has(c):
			for lane: Array in lanes[c]:
				var to: int = lane[0]
				var lg: float = g + lane[1]
				if cost[to] != INF and lg < best[to]:
					best[to] = lg
					came_from[to] = c
					heap.push(to, lg)
		var leaving := ways[c]
		if only_ways and leaving & 0xffff == 0:
			continue
		var cx := c % COLS
		var cy := c / COLS
		for i in 8:
			var by_rail := leaving & (1 << i)
			var by_road := leaving & (256 << i)
			if only_ways and not by_rail and not by_road:
				continue
			var step: Vector3 = STEPS[i]
			var nx := cx + int(step.x)
			var ny := cy + int(step.y)
			if ny < 0 or ny >= ROWS:
				continue
			if nx < 0:
				nx += COLS
			elif nx >= COLS:
				nx -= COLS
			if limited and (column_gap(nx, ax) > radius or absi(ny - ay) > radius):
				continue
			var n := ny * COLS + nx
			if cost[n] == INF:
				continue
			var pace: float  # hours per km, twice
			if by_rail:
				pace = costs.rail[c] + costs.rail[n]
			elif by_road:
				pace = costs.road[c] + costs.road[n]
			elif step.z > 1.0 and (cost[cy * COLS + nx] == INF or cost[ny * COLS + cx] == INF):
				continue
			else:
				pace = here + cost[n]
			var ng := g + step.z * CELL_KM * pace * 0.5
			if ng < best[n]:
				best[n] = ng
				came_from[n] = c
				heap.push(n, ng)
	return [best, came_from]


## The cells from start to goal, following came_from backwards.
static func route(came_from: PackedInt32Array, start: int, goal: int) -> PackedInt32Array:
	var cells := PackedInt32Array()
	var c := goal
	while c != -1:
		cells.append(c)
		if c == start:
			break
		c = came_from[c]
	cells.reverse()
	return cells
