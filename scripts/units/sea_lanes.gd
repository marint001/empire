## SeaLanes: ports, and the shipping routes between them.
##
## In 1900 armies crossed the sea on troop transports, from port to port.
## A port is any town within about 12 km of the sea, and also any town that is
## alone on its island (it has a harbour on the nearest shore, so it can always
## be reached). A country with no port on its home land gets a harbour on the
## shore nearest to one of its towns, with a road to it. At the start of the game the shortest sea route between every
## pair of ports is worked out (over the sea cells of the movement grid, on
## all CPU cores) and saved next to the map, so later starts just load it. Route finding then uses
## each sea lane as one more link in the road and rail network: march to a
## port, sail, and land at the other port. Warships are in Navy.
##
## Countries can build more ports during the game (a Facility). Their routes are
## worked out on another thread when the port is finished, and are not in the
## saved file: they are worked out again when a game is loaded.
class_name SeaLanes
extends RefCounted

## Time to board and to land again, in game hours, added to every crossing.
const LOADING_HOURS := 6.0
## With more ports than this, not every port has a lane to every other one.
const MOST_ALL_LINKED := 120
## Then each has lanes to about so many of its own country's ports, not further
## away than so many cells.
const NEAR_LINKS := 8
const NEAR_CELLS := 90

## One entry per port: { "city": City it belongs to, "at": where troops
## board (km), "cell": movement cell of that point, "dock": nearest sea cell }.
## A port built during the game has "facility" in place of "city".
var ports: Array = []
## For route finding: port cell -> Array of [other port cell, hours].
var links := {}
## Vector2i(from cell, to cell) -> the route's points in km, town to town.
var lanes := {}
# Ports whose routes are being worked out now: [task, port, result].
var _tasks: Array = []
static var _straits: Array = []


## Step 1, before roads are built: decide where the ports are. Returns the
## harbours away from towns, country id -> Array of positions, which need
## roads to them.
func find_ports(world: WorldMap, grid: MovementGrid, politics: PoliticalMap) -> Dictionary:
	ports = []
	var on_island := {}  # island -> how many towns
	for city in politics.cities:
		var island := politics.island_of(city.hex)
		on_island[island] = on_island.get(island, 0) + 1
	var cells := MapTables.by_owner(grid.owner, politics.countries.size())
	for city in politics.cities:
		var alone: bool = on_island[politics.island_of(city.hex)] == 1
		if _near_sea(world, city.position) or alone:
			var dock := _nearest_sea_cell(grid, city.position, 5 if alone else 3)
			if dock >= 0:
				ports.append({"city": city, "at": city.position,
						"cell": MovementGrid.cell_at(city.position), "dock": dock})
	var harbours := {}
	for c in politics.country_list():
		if c.cities.is_empty():
			continue
		var home := politics.island_of(c.capital_hex)
		var has_port := ports.any(func(p: Dictionary) -> bool:
				return p.city.owner == c.id and politics.island_of(p.city.hex) == home)
		if has_port:
			continue
		# Of the country's own coast on its home land, the cell nearest to one
		# of its towns there.
		var best := {}
		var best_d := INF
		for cell: int in cells[c.id]:
			if not grid.land[cell]:
				continue
			var at := MovementGrid.centre(cell)
			if politics.island_of(HexGrid.hex_at(at.x, at.y)) != home:
				continue
			var dock := _nearest_sea_cell(grid, at, 1)
			if dock < 0:
				continue
			for city in c.cities:
				var d := at.distance_to(city.position)
				if politics.island_of(city.hex) == home and d < best_d:
					best_d = d
					best = {"city": city, "at": at, "cell": cell, "dock": dock}
		if not best.is_empty():
			ports.append(best)
			harbours[c.id] = [best.at]
	return harbours


## Step 2, after roads: work out the shipping lanes between the ports.
func build(world: WorldMap, grid: MovementGrid, ship_speed_kmh: float) -> void:
	# The lanes only change with the map and the ports, so they are saved.
	var fingerprint := str(ship_speed_kmh) + str(passages(grid))
	for p: Dictionary in ports:
		fingerprint += ",%d:%d" % [p.cell, p.dock]
	var path := world.cache_path("sea_lanes_%x.bin" % (fingerprint.hash() & 0xFFFFFFFF))
	if FileAccess.file_exists(path):
		var saved: Variant = FileAccess.open(path, FileAccess.READ).get_var()
		if saved is Array and (saved as Array).size() == 2:
			links = saved[0]
			lanes = saved[1]
			return
	_work_out_lanes(grid, ship_speed_kmh)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_var([links, lanes])


func _work_out_lanes(grid: MovementGrid, ship_speed_kmh: float) -> void:
	var costs := _sailing_costs(grid, ship_speed_kmh)
	if ports.size() > MOST_ALL_LINKED:
		_link_nearest(costs, ship_speed_kmh)
		return
	# One search from each port's dock, all at once on worker threads.
	var searches := []
	searches.resize(ports.size())
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
			searches[i] = MovementGrid.spread({ports[i].dock: 0.0}, costs, 0, 0), ports.size())
	WorkerThreadPool.wait_for_group_task_completion(task)

	links = {}
	lanes = {}
	for i in ports.size():
		var a: Dictionary = ports[i]
		var best: PackedFloat32Array = searches[i][0]
		var came_from: PackedInt32Array = searches[i][1]
		for j in ports.size():
			var b: Dictionary = ports[j]
			if i == j or a.cell == b.cell or best[b.dock] == INF:
				continue
			_link(a, b, came_from, ship_speed_kmh)


# With hundreds of ports: from each only the lanes to its nearest ports, and from
# the first port of each country (the one nearest to its capital) to all its
# ports, however far. Longer journeys go from port to port.
func _link_nearest(costs: RouteCosts, ship_speed_kmh: float) -> void:
	var main := {}  # country -> its first port
	for i in ports.size():
		var city: City = ports[i].city
		var side := city.owner
		if not main.has(side) or city.is_capital or (not (ports[main[side]].city as City).is_capital \
				and city.population > (ports[main[side]].city as City).population):
			main[side] = i
	var found := []
	found.resize(ports.size())
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
			var a: Dictionary = ports[i]
			var side := (a.city as City).owner
			var first: bool = main[side] == i
			var search := MovementGrid.spread({a.dock: 0.0}, costs, a.dock, 0 if first else NEAR_CELLS)
			var best: PackedFloat32Array = search[0]
			var near := []
			for j in ports.size():
				if j != i and ports[j].cell != a.cell and best[ports[j].dock] < INF:
					near.append([best[ports[j].dock], j])
			near.sort()
			var out := []
			var any := 0
			var own := 0
			for each: Array in near:
				var b: Dictionary = ports[each[1]]
				var same: bool = (b.city as City).owner == side
				# (Those of other countries count when they are captured.)
				if (same and (first or own < NEAR_LINKS)) or any < NEAR_LINKS / 2:
					out.append([each[1], MovementGrid.route(search[1], a.dock, b.dock)])
				any += 1
				own += int(same)
			found[i] = out, ports.size(), -1, false, "Sea lanes")
	WorkerThreadPool.wait_for_group_task_completion(task)
	links = {}
	lanes = {}
	for i in ports.size():
		for each: Array in found[i]:
			_add_lane(ports[i], ports[each[0]], each[1], ship_speed_kmh)
			var way: PackedInt32Array = each[1].duplicate()
			way.reverse()
			_add_lane(ports[each[0]], ports[i], way, ship_speed_kmh)


## Straits and canals of the Earth that are too narrow for the movement grid: the
## land cells that ships go through all the same (data/earth/passages.json).
## `later`: also those that opened after 1900.
static func passages(grid: MovementGrid, later := false) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not MapPlan.is_earth():
		return out
	if _straits.is_empty():
		_straits = JSON.parse_string(FileAccess.get_file_as_string("res://data/earth/passages.json")).passages
	for each: Dictionary in _straits:
		if each.has("from") and not later:
			continue
		var points: Array = each.points.map(func(p: Array) -> Vector2: return Earth.place(p[0], p[1]))
		for i in points.size() - 1:
			var way := Globe.delta(points[i], points[i + 1])
			var steps := ceili(way.length() / 4.0)
			for k in steps + 1:
				var c := MovementGrid.cell_at(Globe.wrap(points[i] + way * k / steps))
				if c >= 0 and grid.land[c] and c not in out:
					out.append(c)
	return out


# Sailing costs, in hours per km: open on the sea, closed on land.
static func _sailing_costs(grid: MovementGrid, ship_speed_kmh: float) -> RouteCosts:
	var costs := RouteCosts.new()
	costs.open = MapTables.sea_costs(grid.land, 1.0 / ship_speed_kmh)
	for c in passages(grid):
		costs.open[c] = 1.0 / ship_speed_kmh
	costs.ways.resize(MovementGrid.COUNT)  # no roads at sea
	return costs


# ---------------------------------------------------------------- ports built during the game

## A new port is finished: begin to work out its routes to all other ports.
func open_port(f: Facility, grid: MovementGrid, ship_speed_kmh: float) -> void:
	var cell := MovementGrid.cell_at(f.position)
	var dock := _nearest_sea_cell(grid, f.position, 3)
	if dock < 0 or ports.any(func(p: Dictionary) -> bool: return p.cell == cell):
		return  # there is a port already
	var port := {"facility": f, "at": f.position, "cell": cell, "dock": dock}
	ports.append(port)
	_begin(port, grid, ship_speed_kmh)


## After loading a game: the routes of the ports that were built.
func reopen(grid: MovementGrid, ship_speed_kmh: float) -> void:
	for port: Dictionary in ports:
		if port.has("facility") and not links.has(port.cell):
			_begin(port, grid, ship_speed_kmh)


func _begin(port: Dictionary, grid: MovementGrid, ship_speed_kmh: float) -> void:
	var costs := _sailing_costs(grid, ship_speed_kmh)
	var result := []
	var task := WorkerThreadPool.add_task(func() -> void:
			result.append_array(MovementGrid.spread({port.dock: 0.0}, costs, 0, 0)), false, "Port")
	_tasks.append([task, port, result])


## Take over the routes that are ready (all of them with `wait`). True if there
## are new ones.
func collect(ship_speed_kmh: float, wait := false) -> bool:
	if _tasks.is_empty():
		return false
	var still: Array = []
	var found := false
	for t: Array in _tasks:
		if not wait and not WorkerThreadPool.is_task_completed(t[0]):
			still.append(t)
			continue
		WorkerThreadPool.wait_for_task_completion(t[0])
		found = true
		var near := []
		for other: Dictionary in ports:
			if other.cell != t[1].cell and t[2][0][other.dock] < INF:
				near.append(other)
		if ports.size() > MOST_ALL_LINKED:
			near = _few_of(near, t[1], t[2][0])
		for other: Dictionary in near:
			_link(t[1], other, t[2][1], ship_speed_kmh)
			# The same way back.
			var back: PackedVector2Array = (lanes[Vector2i(t[1].cell, other.cell)] as PackedVector2Array).duplicate()
			back.reverse()
			lanes[Vector2i(other.cell, t[1].cell)] = back
			if not links.has(other.cell):
				links[other.cell] = []
			links[other.cell] = (links[other.cell] as Array).filter(func(l: Array) -> bool: return l[0] != t[1].cell)
			links[other.cell].append([t[1].cell, links[t[1].cell].back()[1]])
	_tasks = still
	return found


# On the Earth, for a new port: its nearest ports, and its country's largest.
func _few_of(all: Array, port: Dictionary, hours: PackedFloat32Array) -> Array:
	var side := holder(port)
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return hours[a.dock] < hours[b.dock])
	var out := []
	var own := 0
	var main := {}
	for other: Dictionary in all:
		var same := holder(other) == side
		if (same and own < NEAR_LINKS) or out.size() < NEAR_LINKS / 2:
			out.append(other)
		own += int(same)
		if same and other.has("city") and (main.is_empty() or (other.city as City).population > (main.city as City).population):
			main = other
	if not main.is_empty() and not out.has(main):
		out.append(main)
	return out


# The lane from port a to port b, along the cells of a search from a's dock.
func _link(a: Dictionary, b: Dictionary, came_from: PackedInt32Array, ship_speed_kmh: float) -> void:
	_add_lane(a, b, MovementGrid.route(came_from, a.dock, b.dock), ship_speed_kmh)


func _add_lane(a: Dictionary, b: Dictionary, cells: PackedInt32Array, ship_speed_kmh: float) -> void:
	var points := PackedVector2Array([a.at])
	for c in cells:
		points.append(MovementGrid.centre(c))
	points.append(b.at)
	var km := 0.0
	for k in points.size() - 1:
		km += Globe.distance(points[k], points[k + 1])
	lanes[Vector2i(a.cell, b.cell)] = points
	if not links.has(a.cell):
		links[a.cell] = []
	links[a.cell] = (links[a.cell] as Array).filter(func(l: Array) -> bool: return l[0] != b.cell)
	links[a.cell].append([b.cell, LOADING_HOURS + km / ship_speed_kmh])


## The country that holds a port, and where it is as a hex.
static func holder(p: Dictionary) -> int:
	return (p.facility as Facility).owner if p.has("facility") else (p.city as City).owner


static func hex_of(p: Dictionary) -> int:
	return (p.facility as Facility).hex if p.has("facility") else (p.city as City).hex


## True if a movement cell is a port.
func is_port(cell: int) -> bool:
	return links.has(cell)


## The country holding the port in a cell (it changes hands with its town), or 0.
func port_owner(cell: int) -> int:
	for p: Dictionary in ports:
		if p.cell == cell:
			return holder(p)
	return 0


static func _near_sea(world: WorldMap, p: Vector2) -> bool:
	var km := 24.0 if MapPlan.is_earth() else 12.0  # (towns stand in the middle of their hex)
	for i in 12:
		var a := i * TAU / 12.0
		if not world.is_land_at(p.x + cos(a) * km, p.y + sin(a) * km):
			return true
	return false


## The nearest sea cell to a point, at most `reach` cells away (-1 if none).
static func _nearest_sea_cell(grid: MovementGrid, p: Vector2, reach: int) -> int:
	var best := -1
	var best_d := INF
	var centre := MovementGrid.cell_at(p)
	var cx := centre % MovementGrid.COLS
	var cy := centre / MovementGrid.COLS
	for y in range(maxi(0, cy - reach), mini(MovementGrid.ROWS, cy + reach + 1)):
		for x in range(cx - reach, cx + reach + 1):
			var c := y * MovementGrid.COLS + posmod(x, MovementGrid.COLS)
			if not grid.land[c]:
				var d := Globe.distance(MovementGrid.centre(c), p)
				if d < best_d:
					best_d = d
					best = c
	return best
