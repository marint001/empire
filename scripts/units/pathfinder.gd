## Pathfinder: works out routes for units, on background threads.
##
## How a route is found (the "road network" plan from the design):
## 1. Look around the start, up to LOCAL_RADIUS cells away (about 170 km),
##    for the quickest way to every nearby cell. Do the same around the goal.
## 2. If the goal is that close, going straight there is one candidate.
## 3. From every road, railway or port cell reached near the start, follow
##    only the network (a few thousand cells, so this is quick), including
##    sea lanes between ports, to the network cells near the goal. That is the
##    other candidate.
## 4. Take the quicker of the two. If neither works (no roads near either end
##    and a long way to go), fall back to one big search over the whole map:
##    first over land, and if the goal cannot be reached by land, with ships.
## Searching small areas plus the network is much cheaper than searching the
## whole continent every time, and it naturally prefers trains for long trips.
##
## Costs are in game hours per km, so a route's cost is its travel time.
## Finished routes are kept in a cache, so asking again is instant.
##
## Use:  request(key, start, goal, cost, ways)  then each frame  collect().
class_name Pathfinder
extends RefCounted

const LOCAL_RADIUS := 8
const MAX_CACHE := 2000

# Finished results waiting for collect(): Arrays [key, cells, hours].
var _finished: Array = []
var _mutex := Mutex.new()
var _tasks := PackedInt32Array()
var _cache := {}


## Start working out a route. `key` comes back with the result, so the
## caller knows which request it answers. `cost` is read by another thread, so
## it must not be changed after this (change a duplicate() instead).
func request(key: Variant, start: Vector2, goal: Vector2, cost: PackedFloat32Array,
		ways: PackedByteArray, links: Dictionary, cache_tag: String) -> void:
	var s := MovementGrid.cell_at(start)
	var t := MovementGrid.cell_at(goal)
	var cache_key := "%s:%d:%d" % [cache_tag, s, t]
	if _cache.has(cache_key):
		var hit: Array = _cache[cache_key]
		_mutex.lock()
		_finished.append([key, hit[0], hit[1]])
		_mutex.unlock()
		return
	var task := WorkerThreadPool.add_task(_work.bind(key, s, t, cost, ways, links, cache_key), false, "Route")
	_tasks.append(task)


## Finished routes since the last call: Arrays [key, cells, hours]. `cells`
## is empty when there is no route.
func collect() -> Array:
	# Tell Godot about tasks that have ended, so it can clean them up.
	var still := PackedInt32Array()
	for task in _tasks:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
		else:
			still.append(task)
	_tasks = still
	_mutex.lock()
	var out := _finished
	_finished = []
	_mutex.unlock()
	return out


## Forget cached routes (call when borders, wars or roads change).
func clear_cache() -> void:
	_mutex.lock()
	_cache.clear()
	_mutex.unlock()


## Wait for all routes being worked out (used by tests).
func wait_all() -> void:
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks = PackedInt32Array()


## Runs on a worker thread.
func _work(key: Variant, s: int, t: int, cost: PackedFloat32Array, ways: PackedByteArray,
		links: Dictionary, cache_key: String) -> void:
	var result := find(s, t, cost, ways, links)
	_mutex.lock()
	_finished.append([key, result[0], result[1]])
	if _cache.size() > MAX_CACHE:
		_cache.clear()
	_cache[cache_key] = result
	_mutex.unlock()


## The route from cell s to cell t: [cells, hours]. Cells empty if none.
## `ways` marks the network cells (roads, railways, ports) and `links` the
## sea lanes between ports. Consecutive cells that are far apart in the
## result are a sea crossing.
static func find(s: int, t: int, cost: PackedFloat32Array, ways: PackedByteArray,
		links: Dictionary = {}) -> Array:
	var none := [PackedInt32Array(), 0.0]
	if s < 0 or t < 0:
		return none
	if cost[t] == INF:
		# The goal's cell is mostly sea (a coastal target): let it be entered
		# at walking pace on plains. The table is shared with other searches
		# (Godot hands arrays over without copying), so change a copy.
		cost = cost.duplicate()
		cost[t] = 1.0 / 5.0
	if s == t:
		return [PackedInt32Array([s]), 0.0]
	var near_start: Array = MovementGrid.spread({s: 0.0}, cost, s, LOCAL_RADIUS)
	var near_goal: Array = MovementGrid.spread({t: 0.0}, cost, t, LOCAL_RADIUS)
	var best_hours := INF
	var best_cells := PackedInt32Array()

	# Candidate 1: straight there, if the goal is close.
	var direct: float = near_start[0][t]
	if direct < INF:
		best_hours = direct
		best_cells = MovementGrid.route(near_start[1], s, t)

	# Candidate 2: get on the road/rail network near the start, ride it, get off near the goal.
	var on_ramps := {}
	for c in _cells_around(s):
		if ways[c] and near_start[0][c] < INF:
			on_ramps[c] = near_start[0][c]
	if not on_ramps.is_empty():
		var network: Array = MovementGrid.spread(on_ramps, cost, 0, 0, ways, links)
		var exit := -1
		for c in _cells_around(t):
			if ways[c] and network[0][c] < INF and near_goal[0][c] < INF:
				var total: float = network[0][c] + near_goal[0][c]
				if total < best_hours:
					best_hours = total
					exit = c
		if exit >= 0:
			# Network part, back from the exit to where it got on.
			var ride := PackedInt32Array()
			var c := exit
			while c != -1:
				ride.append(c)
				c = network[1][c]
			ride.reverse()
			var entry := ride[0]
			best_cells = MovementGrid.route(near_start[1], s, entry)
			best_cells.append_array(ride.slice(1))
			# Off the network: near_goal's steps lead from the exit towards the goal.
			c = near_goal[1][exit]
			while c != -1:
				best_cells.append(c)
				c = near_goal[1][c]

	if best_cells.is_empty():
		# Candidate 3: a long trip with no roads near either end.
		var cheapest := INF
		for c in cost:
			cheapest = minf(cheapest, c)
		best_cells = MovementGrid.a_star(s, t, cost, cheapest, cost[t])
		if not best_cells.is_empty():
			best_hours = route_hours(best_cells, cost)
		elif not links.is_empty():
			# No way over land: search everywhere, ships included (slower, but rare).
			var everywhere: Array = MovementGrid.spread({s: 0.0}, cost, 0, 0, PackedByteArray(), links)
			if everywhere[0][t] == INF:
				return none
			best_cells = MovementGrid.route(everywhere[1], s, t)
			best_hours = everywhere[0][t]
		else:
			return none
	return [best_cells, best_hours]


## Travel time along a list of cells, in hours.
static func route_hours(cells: PackedInt32Array, cost: PackedFloat32Array) -> float:
	var hours := 0.0
	for i in range(1, cells.size()):
		var km := Globe.distance(MovementGrid.centre(cells[i - 1]), MovementGrid.centre(cells[i]))
		var a := cost[cells[i - 1]] if cost[cells[i - 1]] != INF else 1.0
		hours += km * (a + cost[cells[i]]) * 0.5
	return hours


static func _cells_around(centre: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cx := centre % MovementGrid.COLS
	var cy := centre / MovementGrid.COLS
	for y in range(maxi(0, cy - LOCAL_RADIUS), mini(MovementGrid.ROWS, cy + LOCAL_RADIUS + 1)):
		for x in range(cx - LOCAL_RADIUS, cx + LOCAL_RADIUS + 1):
			out.append(y * MovementGrid.COLS + posmod(x, MovementGrid.COLS))
	return out
