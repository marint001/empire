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
## port, sail, and land at the other port. Ships are not attacked yet; navies
## come in a later step.
class_name SeaLanes
extends RefCounted

## Time to board and to land again, in game hours, added to every crossing.
const LOADING_HOURS := 6.0

## One entry per port: { "city": City it belongs to, "at": where troops
## board (km), "cell": movement cell of that point, "dock": nearest sea cell }.
var ports: Array = []
## For route finding: port cell -> Array of [other port cell, hours].
var links := {}
## Vector2i(from cell, to cell) -> the route's points in km, town to town.
var lanes := {}


## Step 1, before roads are built: decide where the ports are. Returns the
## harbours away from towns, country id -> Array of positions, which need
## roads to them.
func find_ports(world: WorldMap, grid: MovementGrid, politics: PoliticalMap) -> Dictionary:
	ports = []
	for city in politics.cities:
		var alone := true
		for other in politics.cities:
			if other != city and politics.island_of(other.hex) == politics.island_of(city.hex):
				alone = false
				break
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
		for cell in MovementGrid.COUNT:
			if not grid.land[cell] or grid.owner[cell] != c.id:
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
	var fingerprint := str(ship_speed_kmh)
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
	# Sailing costs, in hours per km: open on the sea, closed on land.
	var cost := PackedFloat32Array()
	cost.resize(MovementGrid.COUNT)
	for c in MovementGrid.COUNT:
		cost[c] = INF if grid.land[c] else 1.0 / ship_speed_kmh
	var costs := RouteCosts.new()
	costs.open = cost
	costs.ways.resize(MovementGrid.COUNT)  # no roads at sea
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
			var sea_cells := MovementGrid.route(came_from, a.dock, b.dock)
			var points := PackedVector2Array([a.at])
			for c in sea_cells:
				points.append(MovementGrid.centre(c))
			points.append(b.at)
			var km := 0.0
			for k in points.size() - 1:
				km += Globe.distance(points[k], points[k + 1])
			var hours := LOADING_HOURS + km / ship_speed_kmh
			lanes[Vector2i(a.cell, b.cell)] = points
			if not links.has(a.cell):
				links[a.cell] = []
			links[a.cell].append([b.cell, hours])


## True if a movement cell is a port.
func is_port(cell: int) -> bool:
	return links.has(cell)


## The country holding the port in a cell (it changes hands with its town), or 0.
func port_owner(cell: int) -> int:
	for p: Dictionary in ports:
		if p.cell == cell:
			return (p.city as City).owner
	return 0


static func _near_sea(world: WorldMap, p: Vector2) -> bool:
	for i in 12:
		var a := i * TAU / 12.0
		if not world.is_land_at(p.x + cos(a) * 12.0, p.y + sin(a) * 12.0):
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
