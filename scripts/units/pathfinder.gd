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
##    and a long way to go), fall back to one big search over the whole map,
##    ships included.
## Searching small areas plus the network is much cheaper than searching the
## whole continent every time, and it naturally prefers trains for long trips.
##
## Costs are in game hours per km, so a route's cost is its travel time.
## Finished routes are kept in a cache, so asking again is instant.
##
## Use:  request(key, start, goal, costs, lanes, tag)  then each frame  next_result().
class_name Pathfinder
extends RefCounted

const LOCAL_RADIUS := 8
const MAX_CACHE := 2000

# Finished results waiting to be handed out: Arrays [key, cells, hours].
var _finished: Array = []
var _mutex := Mutex.new()
# Results that next_result() is handing out, and which is next.
var _collected: Array = []
var _next := 0
var _tasks := PackedInt32Array()
var _cache := {}
# Goes up when the cache is cleared: a search that began before that must not
# put its route, which may cross a border that has moved, in the new cache.
var _edition := 0


## Start working out a route. `key` comes back with the result, so the
## caller knows which request it answers. `costs` is read by another thread, so
## it must not be changed after this (make a new one instead).
func request(key: Variant, start: Vector2, goal: Vector2, costs: RouteCosts,
		lanes: Dictionary, cache_tag: String) -> void:
	var s := MovementGrid.cell_at(start)
	var t := MovementGrid.cell_at(goal)
	var cache_key := "%s:%d:%d" % [cache_tag, s, t]
	# (Also only looking in the cache needs the lock: a search that ends at this
	# moment puts its route in, and that can move the whole table.)
	_mutex.lock()
	var known := _cache.has(cache_key)
	if known:
		var hit: Array = _cache[cache_key]
		_finished.append([key, hit[0], hit[1]])
	_mutex.unlock()
	if known:
		return
	var task := WorkerThreadPool.add_task(_work.bind(key, s, t, costs, lanes, cache_key, _edition), false, "Route")
	_tasks.append(task)


## The next finished route: [key, cells, hours], or an empty array if there is
## none yet. `cells` is empty when no way leads there.
func next_result() -> Array:
	if _next >= _collected.size():
		_collected = _collect()
		_next = 0
		if _collected.is_empty():
			return []
	_next += 1
	return _collected[_next - 1]


## All finished routes since the last call.
func _collect() -> Array:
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
	_edition += 1
	_mutex.unlock()


## Wait for all routes being worked out (used by tests).
func wait_all() -> void:
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks = PackedInt32Array()


## Runs on a worker thread.
func _work(key: Variant, s: int, t: int, costs: RouteCosts, lanes: Dictionary, cache_key: String,
		edition: int) -> void:
	var result := find(s, t, costs, lanes)
	_mutex.lock()
	_finished.append([key, result[0], result[1]])
	if _cache.size() > MAX_CACHE:
		_cache.clear()
	if edition == _edition:
		_cache[cache_key] = result
	_mutex.unlock()


## The route from cell s to cell t: [cells, hours]. Cells empty if none.
## `lanes` are the sea lanes between ports. Consecutive cells that are far
## apart in the result are a sea crossing.
static func find(s: int, t: int, costs: RouteCosts, lanes: Dictionary = {}) -> Array:
	if MovementGrid.native != null:
		return MovementGrid.native.find(s, t, costs.open, costs.limits(), costs.road, costs.rail, costs.ways,
				Vector2i(MovementGrid.COLS, MovementGrid.ROWS), MovementGrid.CELL_KM, LOCAL_RADIUS, lanes)
	var none := [PackedInt32Array(), 0.0]
	if s < 0 or t < 0:
		return none
	if costs.at(t) == INF:
		# The goal's cell is mostly sea (a coastal target): let it be entered
		# at walking pace on plains. The table is shared with other searches
		# (Godot hands arrays over without copying), so change a copy.
		var open := costs.table().duplicate()
		open[t] = 1.0 / 5.0
		costs = costs.with_open(open)
	if s == t:
		return [PackedInt32Array([s]), 0.0]
	var near_start: Array = MovementGrid.spread({s: 0.0}, costs, s, LOCAL_RADIUS)
	var near_goal: Array = MovementGrid.spread({t: 0.0}, costs, t, LOCAL_RADIUS)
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
		if costs.ways[c] and near_start[0][c] < INF:
			on_ramps[c] = near_start[0][c]
	if not on_ramps.is_empty():
		var network: Array = MovementGrid.spread(on_ramps, costs, 0, 0, true, lanes)
		var exit := -1
		for c in _cells_around(t):
			if costs.ways[c] and network[0][c] < INF and near_goal[0][c] < INF:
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
		# Candidate 3: a long trip with no roads near either end: search
		# everywhere, ships included (slower, but rare).
		var everywhere: Array = MovementGrid.spread({s: 0.0}, costs, 0, 0, false, lanes)
		if everywhere[0][t] == INF:
			return none
		best_cells = MovementGrid.route(everywhere[1], s, t)
		best_hours = everywhere[0][t]
	return [best_cells, best_hours]


static func _cells_around(centre: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cx := centre % MovementGrid.COLS
	var cy := centre / MovementGrid.COLS
	for y in range(maxi(0, cy - LOCAL_RADIUS), mini(MovementGrid.ROWS, cy + LOCAL_RADIUS + 1)):
		for x in range(cx - LOCAL_RADIUS, cx + LOCAL_RADIUS + 1):
			out.append(y * MovementGrid.COLS + posmod(x, MovementGrid.COLS))
	return out
