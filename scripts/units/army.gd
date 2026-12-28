## Army: all units and installations of all countries, their movement, and
## what each country can see.
##
## Set up once with setup(); then step(dt) is called for every fixed
## simulation step (GameClock.sim_step), and collect_routes() once a frame.
class_name Army
extends RefCounted

## A message for the player, for example "1st Infantry Div reached its position".
## `tone` colours it: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A unit was destroyed or disbanded and has been taken off the map.
signal unit_removed(u: Unit)

var units: Array[Unit] = []
var types := UnitTypes.new()
var grid := MovementGrid.new()
var roads := RoadNetwork.new()
var pathfinder := Pathfinder.new()
var sea_lanes := SeaLanes.new()
## Aircraft: they do not march, so AirForce flies them.
var air := AirForce.new()
## The player's country (their units' messages are shown).
var player := 1
## Simulation time in sim seconds since the start (1 sim second = 5 game minutes).
var time := 0.0
## Country id -> how many times further it sees than in 1900 (see Research).
var sight_factor := {}

var _world: WorldMap
var _politics: PoliticalMap
var _next_id := 1
# "side:kind" -> how many such units the country has ever had, for their names.
var _numbers := {}
# Cost tables for route finding, one per unit kind and country (see _cost_table).
var _cost_tables := {}
# Speeds of each unit kind in every cell, and the list of land cells (see _paces_of).
var _paces := {}
var _land_cells := PackedInt32Array()
# Sea lanes each country may use (between its own ports), made when needed.
var _links := {}
# RoadNetwork.ways with the ports marked, for route finding.
var _ways := PackedInt32Array()
## Marching is worked out this often, in sim seconds (0.5 = 2.5 game minutes).
## Between two ticks the units are drawn gliding along (see shown_position).
const TICK := 0.5
const HOURS_PER_SIM_SECOND := GameClock.MINUTES_PER_SIM_SECOND / 60.0
## Up to this many units of a group stand together in one hex. A bigger group
## fills more hexes side by side, this far apart.
const STACK := 4
const FRONT_KM := 12.0
## This close to its target a unit marches straight at it, instead of along
## a planned route (which starts by joining the nearest road, often backwards).
const STRAIGHT_KM := 40.0
## Two stretches of a route this close together count as the same place.
const SPUR_KM := 2.5
var _tick_timer := 0.0
# Movement cells whose holder changed since the last route was planned.
var _changed_cells := PackedInt32Array()
## Who sees, reaches and fires at whom: worked out in C++ on all cores for all
## units together (native/src/war_field.h). Get it from sync().
var field := WarField.new()
# What the field was told last: how many units, and which versions of the wars
# and cities (-1: tell it again).
var _told_units := -1
var _told_wars := -1
var _told_cities := -1
# Country id -> its units, in the order of `units` (see of_side), and how many
# units there were when the lists were made (-1: make them again).
var _by_side := {}
var _by_side_count := -1
var _aircraft: Array[Unit] = []
var _aircraft_count := -1


func setup(world: WorldMap, politics: PoliticalMap) -> void:
	_world = world
	_politics = politics
	types.load_data()
	grid.setup(world, politics)
	field.set_map(Globe.WIDTH, {"width": HexGrid.WIDTH, "radius": HexGrid.RADIUS, "row": HexGrid.ROW_SPACING,
			"cols": HexGrid.COLS, "rows": HexGrid.ROWS},
			{"km": MovementGrid.CELL_KM, "cols": MovementGrid.COLS, "rows": MovementGrid.ROWS})
	var kinds_of_land := range(UnitTypes.TERRAIN_KEYS.size())
	field.set_rules({"ship_kmh": types.ship_speed_kmh, "loading_hours": SeaLanes.LOADING_HOURS,
			"in_battle_speed": types.in_battle_speed, "dug_in": types.dug_in, "retreating": types.retreating,
			"fort_cover": types.fort_cover, "fort_cover_km": types.fort_cover_km,
			"terrain_speed": kinds_of_land.map(types.terrain_factor),
			"terrain_cover": kinds_of_land.map(types.defence_factor)}, grid.terrain)
	_place_units()
	var places := {}
	for u in units:
		if not u.mobile:
			if not places.has(u.side):
				places[u.side] = []
			places[u.side].append(u.position)
	# Harbours away from towns get a road too.
	var harbours := sea_lanes.find_ports(world, grid, politics)
	for side: int in harbours:
		if not places.has(side):
			places[side] = []
		places[side].append_array(harbours[side])
	var fronts := {}
	for u in units:
		if u.kind == "infantry" and not fronts.has(u.side):
			fronts[u.side] = u.position  # the first stands in the middle of the border
	roads.build(world, grid, politics, places, fronts)
	sea_lanes.build(world, grid, types.ship_speed_kmh)
	roads_built()
	politics.hex_changed.connect(func(hex: int) -> void:
			_changed_cells.append_array(grid.cells_of_hex(hex)))
	politics.territory_changed.connect(_all_borders_changed)
	look_again()


## The units and installations of one country, in the order of `units`. Use
## this instead of going through all the units of the world. (Do not change it.)
func of_side(side: int) -> Array[Unit]:
	if _by_side_count != units.size():
		_by_side = {}
		_by_side_count = units.size()
		for u in units:
			if not _by_side.has(u.side):
				var list: Array[Unit] = []
				_by_side[u.side] = list
			(_by_side[u.side] as Array[Unit]).append(u)
	if not _by_side.has(side):
		var none: Array[Unit] = []
		return none
	return _by_side[side]


## All aircraft units of the world, in the order of `units`. (Do not change it.)
func aircraft() -> Array[Unit]:
	if _aircraft_count != units.size():
		_aircraft_count = units.size()
		_aircraft = []
		_aircraft.assign(sync().aircraft())
	return _aircraft


## Units came, went or changed sides: make the lists above again.
func units_changed() -> void:
	_by_side_count = -1
	_aircraft_count = -1
	_told_units = -1


## The field, knowing about all units, wars and cities as they are now.
func sync() -> WarField:
	if _told_units != units.size():
		_told_units = units.size()
		field.set_units(units)
	if _told_wars != _politics.wars_version:
		_told_wars = _politics.wars_version
		field.set_wars(_politics.war_table(), PoliticalMap.WAR_COLUMNS)
	if _told_cities != _politics.cities_version:
		_told_cities = _politics.cities_version
		var at := PackedVector2Array()
		var owners := PackedInt32Array()
		for city in _politics.cities:
			at.append(city.position)
			owners.append(city.owner)
		field.set_cities(at, owners)
	return field


## A saved game was loaded: tell the field everything again.
func forget_told() -> void:
	units_changed()
	_told_wars = -1
	_told_cities = -1


# ---------------------------------------------------------------- orders

## Order a unit to move to a point. The route is worked out on a background
## thread; the unit starts moving when it arrives (usually the next frame).
## With `later`, a unit on the move finishes its present march first and goes
## there next. Returns "" if the order was accepted, or the reason it was not.
func order_move(u: Unit, target: Vector2, later := false) -> String:
	if u.domain == "air":
		return air.order_to(u, target)
	var refused := _check_order(u, target)
	if refused != "":
		return refused
	if later and u.target == null and u.is_moving():
		u.orders.append(target)
		u.player_order = u.side == player
		return ""
	u.target = null
	_new_order(u)
	_request_route(u, target)
	return ""


## Order several units to one place. Up to four stand together in the hex; a
## bigger group forms a line of such stacks, facing the way they came.
## Returns "" if they were sent, or the reason they were not.
func order_group(list: Array, target: Vector2, later := false) -> String:
	var refused := ""
	for u: Unit in list:
		if u.domain == "air":
			var why := air.order_to(u, target)
			refused = why if why != "" else refused
	list = list.filter(func(u: Unit) -> bool: return u.domain != "air")
	if list.is_empty():
		return refused
	var closed := _check_order(list[0], target)
	if closed != "":
		return closed
	var spots := formation(list, target)
	for u: Unit in list:
		var why := order_move(u, spots[u], later)
		if why != "":
			refused = why
	return refused


## Where each unit of a group stands at the end of a march: Unit -> position.
func formation(list: Array, target: Vector2) -> Dictionary:
	var out := {}
	if list.size() <= STACK:
		for u: Unit in list:
			out[u] = target
		return out
	# The way the group marches: from its middle to the target.
	var middle := Vector2.ZERO
	for u: Unit in list:
		middle += Globe.delta(target, u.position) / list.size()
	var forward := -middle.normalized() if middle.length() > 1.0 else Vector2.UP
	var side := forward.orthogonal()
	# The leftmost units take the leftmost place, so their ways do not cross.
	# The artillery is dealt out last, so that every stack gets its share.
	var row := list.duplicate()
	row.sort_custom(func(a: Unit, b: Unit) -> bool:
			return Globe.delta(target, a.position).dot(side) < Globe.delta(target, b.position).dot(side))
	var guns := row.filter(func(u: Unit) -> bool: return u.line == "artillery")
	var others := row.filter(func(u: Unit) -> bool: return u.line != "artillery")
	var stacks := ceili(list.size() / float(STACK))
	for i in stacks:
		var spot := side * (i - (stacks - 1) / 2.0) * FRONT_KM
		# In the sea or over a closed border: stand closer to the target.
		var tries := 0
		while tries < 4 and _check_order(row[0], Globe.wrap(target + spot)) != "":
			spot *= 0.5
			tries += 1
		var at := Globe.wrap(target + spot) if tries < 4 else target
		for kind: Array in [others, guns]:
			for k in range(kind.size() * i / stacks, kind.size() * (i + 1) / stacks):
				out[kind[k]] = at
	return out


## Order a unit to attack an enemy unit: it closes to firing range and keeps
## following it. Returns "" if accepted, or the reason it was not.
func order_attack(u: Unit, enemy: Unit) -> String:
	if u.domain == "air":
		return air.order_attack(u, enemy)
	if enemy.flying:
		return "Only fighters can attack aircraft in the air."
	if not _politics.at_war(u.side, enemy.side):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[enemy.side].name
	if not u.fights():
		return "%s cannot fight." % u.name
	var refused := _check_order(u, enemy.position, true)
	if refused != "":
		return refused
	if u.target != enemy:
		u.target_since = time
	u.target = enemy
	_new_order(u)
	u.chase_requested = -1.0e9
	_chase(u)
	return ""


## A new order replaces whatever the unit was doing. For the player's units it
## counts as the player's order; ArmyAI and Supply clear that for their own.
func _new_order(u: Unit) -> void:
	u.orders.clear()
	u.resupplying = false
	u.recovering = false
	u.helping = null
	u.player_order = u.side == player


func _check_order(u: Unit, target: Vector2, attacking := false) -> String:
	if not u.mobile:
		return "%s cannot move." % u.name
	if u.at_sea():
		return "%s is at sea; it takes new orders once it has landed." % u.name
	if not attacking and not _world.is_land_at(target.x, target.y):
		return "Ground units cannot go into the sea."
	refresh_borders()
	var holder := _politics.owner_of(HexGrid.hex_at(target.x, target.y))
	if holder > 0 and holder != u.side and not _politics.at_war(u.side, holder):
		return "That is %s territory: troops may only go there at war." % _politics.countries[holder].name
	return ""


func _request_route(u: Unit, target: Vector2) -> void:
	refresh_borders()
	u.destination = target
	u.waiting_for_route = true
	var tag := "%s:%d" % [u.kind, u.side]
	var cost := _cost_table(u)
	if _must_leave(u):
		cost = _withdrawal_table(u)
		tag += ":out"
	pathfinder.request(u.id, u.position, target, cost, _lanes_for(u.side), tag)


## Is the unit standing on land it may not use (another country's, after a
## peace)? Then it may cross any land to get back.
func _must_leave(u: Unit) -> bool:
	var cell := MovementGrid.cell_at(u.position)
	return cell >= 0 and grid.land[cell] and _cost_table(u).open[cell] == INF


## Apply routes that have been worked out. Call once a frame.
func collect_routes() -> void:
	for result: Array in pathfinder.collect():
		var u := unit_by_id(result[0])
		if u == null or not u.waiting_for_route:
			continue
		u.waiting_for_route = false
		var cells: PackedInt32Array = result[1]
		if cells.is_empty():
			if u.side == player:
				message.emit("%s cannot find a route there." % u.name, "warn")
			u.target = null
			u.orders.clear()
			continue
		_set_path(u, cells)


## Turn a route (a list of cells) into the points the unit travels through:
## along the curves of roads and railways where they link two cells, along the
## sea lane where two cells are far apart, and else from cell to cell, ending
## exactly at the destination.
func _set_path(u: Unit, cells: PackedInt32Array) -> void:
	var points := PackedVector2Array()
	var sea := PackedByteArray()
	var speeds := PackedFloat32Array()
	for i in range(1, cells.size()):
		var from := cells[i - 1]
		var to := cells[i]
		var lane := Vector2i(from, to)
		if not MovementGrid.adjacent(from, to) and sea_lanes.lanes.has(lane):
			var lane_points: PackedVector2Array = sea_lanes.lanes[lane]
			for k in lane_points.size():
				points.append(lane_points[k])
				sea.append(0 if k == 0 else 1)
				speeds.append(0.0)
			continue
		var link := roads.link_between(from, to)
		if link != null:
			var by_rail := link.rail > 0
			var way := roads.points_from(link, from, by_rail)
			var paces := _paces_of(u.kind)
			var pace: PackedFloat32Array = paces.rail if by_rail else paces.road
			var speed := 2.0 / (pace[from] + pace[to])
			# Join the first link, and leave the last one, at the nearest spot.
			if i == 1:
				way = _cut_start(way, u.position)
			if i == cells.size() - 1:
				way.reverse()
				way = _cut_start(way, u.destination)
				way.reverse()
			var joined := not points.is_empty() and points[-1].distance_to(way[0]) < 0.01
			for k in range(1 if joined else 0, way.size()):
				points.append(way[k])
				sea.append(0)
				speeds.append(speed if k > 0 else 0.0)
		elif i < cells.size() - 1:
			points.append(roads.node_of(to))
			sea.append(0)
			speeds.append(0.0)
	points.append(u.destination)
	sea.append(0)
	speeds.append(0.0)
	_straighten(u, points, sea, speeds)
	_cut_spurs(u.position, points, sea, speeds)
	u.set_route(points, sea, speeds)
	u.wait_hours = 0.0
	u.route_hours = hours_left(u)


## The part of a line that is still ahead for someone standing at `p`: it
## starts at the point of the line nearest to them.
static func _cut_start(line: PackedVector2Array, p: Vector2) -> PackedVector2Array:
	var best := 0
	var best_at := line[0]
	var best_d := INF
	for k in line.size() - 1:
		var at := Geometry2D.get_closest_point_to_segment(p, line[k], line[k + 1])
		if at.distance_to(p) < best_d:
			best_d = at.distance_to(p)
			best_at = at
			best = k
	var out := PackedVector2Array([best_at])
	for k in range(best + 1, line.size()):
		if line[k].distance_to(best_at) > 0.01:
			out.append(line[k])
	return out


## Routes go from the middle of one 20 km cell to the next, in zigzags. Across
## open country nobody marches like that: leave out the points that only make
## the march longer. Points on roads and railways stay, so units follow them.
func _straighten(u: Unit, points: PackedVector2Array, sea: PackedByteArray, speeds: PackedFloat32Array) -> void:
	var cost := (_withdrawal_table(u) if _must_leave(u) else _cost_table(u)).open
	# The first and last cell may be mostly sea, or just over a border.
	var ends := [MovementGrid.cell_at(u.position), MovementGrid.cell_at(u.destination)]
	var kept := PackedVector2Array()
	var kept_sea := PackedByteArray()
	var kept_speeds := PackedFloat32Array()
	var from := u.position
	var i := 0
	while i < points.size():
		# Look ahead for as long as going straight there is no slower.
		var hours := _line_hours(from, points[i], cost, ends)
		var ahead := i
		while ahead + 1 < points.size() and not sea[ahead] and not sea[ahead + 1] \
				and speeds[ahead] == 0.0 and speeds[ahead + 1] == 0.0:
			hours += _line_hours(points[ahead], points[ahead + 1], cost, ends)
			if _line_hours(from, points[ahead + 1], cost, ends) > hours + 0.01:
				break
			ahead += 1
		kept.append(points[ahead])
		kept_sea.append(sea[ahead])
		kept_speeds.append(speeds[ahead])
		from = points[ahead]
		i = ahead + 1
	points.clear()
	points.append_array(kept)
	sea.clear()
	sea.append_array(kept_sea)
	speeds.clear()
	speeds.append_array(kept_speeds)


## Where lines meet, a route can run a little way up one of them and straight
## back again. Nobody marches like that: leave out the piece covered twice.
static func _cut_spurs(start: Vector2, points: PackedVector2Array, sea: PackedByteArray, speeds: PackedFloat32Array) -> void:
	var i := 0
	while i < points.size() - 1:
		var before := points[i - 1] if i > 0 else start
		var came := Globe.delta(before, points[i])
		var goes := Globe.delta(points[i], points[i + 1])
		if sea[i] or sea[i + 1] or came.length_squared() < 1.0e-6 \
				or came.normalized().dot(goes.normalized()) > -0.3:
			i += 1
			continue
		# It turns back here. How far do the ways in and out run side by side?
		var a := i
		var b := i
		while true:
			if a > 0 and b < points.size() - 1 and not sea[a] and not sea[b + 1] \
					and Globe.distance(points[a - 1], points[b + 1]) < SPUR_KM:
				a -= 1
				b += 1
			elif b < points.size() - 1 and not sea[b + 1] and Globe.distance(points[a], points[b + 1]) < SPUR_KM:
				b += 1
			elif a > 0 and not sea[a] and Globe.distance(points[a - 1], points[b]) < SPUR_KM:
				a -= 1
			else:
				break
		if a == b:
			i += 1  # a real turn
			continue
		# Go from point a straight to point b (never leave out the last point).
		var cut_from := a + 1
		for k in range(b - 1, cut_from - 1, -1):
			points.remove_at(k)
			sea.remove_at(k)
			speeds.remove_at(k)
		if b == a + 1 and b < points.size() - 1:
			# Two points almost on the same spot: one of them will do.
			points.remove_at(a)
			sea.remove_at(a)
			speeds.remove_at(a)
		elif b == a + 1:
			i += 1
			continue
		i = maxi(0, a - 1)


## Game hours to march in a straight line (INF if it leaves the open land).
static func _line_hours(a: Vector2, b: Vector2, cost: PackedFloat32Array, ends: Array) -> float:
	var way := Globe.delta(a, b)
	var pieces := maxi(1, ceili(way.length() / 4.0))
	var hours := 0.0
	for k in pieces:
		var c := MovementGrid.cell_at(Globe.wrap(a + way * ((k + 0.5) / pieces)))
		if c < 0:
			return INF
		hours += cost[c] if cost[c] != INF else (0.2 if c in ends else INF)
	return hours * way.length() / pieces


## Stop a unit where it is and forget its further orders (not while at sea:
## it sails on to the far port).
## Aircraft come home.
func halt(u: Unit) -> void:
	if u.domain == "air":
		air.recall(u)
		return
	u.orders.clear()
	u.resupplying = false
	u.recovering = false
	if u.at_sea():
		return
	_stop(u)


func _stop(u: Unit) -> void:
	u.set_route(PackedVector2Array(), PackedByteArray(), PackedFloat32Array())
	u.waiting_for_route = false
	u.wait_hours = 0.0


# ---------------------------------------------------------------- simulation

## Called for every fixed simulation step; dt is in sim seconds.
func step(dt: float) -> void:
	time += dt
	take_new_ports(false)
	# Finer steps change nothing you could see and cost a lot at 100× speed.
	_tick_timer += dt
	if _tick_timer < TICK - 1e-6:
		return
	dt = _tick_timer
	_tick_timer = 0.0
	# First every unit with a target decides where to go, then all march at the
	# same time: each one sees the others where they stood when the tick began.
	for u: Unit in sync().chasers(player, time, STRAIGHT_KM):
		_chase(u)
	var events := field.march(HOURS_PER_SIM_SECOND * dt, time)
	for i in range(0, events.size(), 2):
		_after_march(events[i], events[i + 1])
	air.tick(dt)
	look_again()
	update_visibility()


## Where to draw a unit right now: gliding from where it was at the last tick
## to where it is, so marching looks smooth at slow speeds too.
func shown_position(u: Unit) -> Vector2:
	if not u.mobile or u.previous_position == u.position:
		return u.position
	var step_taken := Globe.delta(u.previous_position, u.position)
	if step_taken.length_squared() > (4900.0 if u.domain == "air" else 100.0):
		return u.position  # it was put somewhere else, not marched there
	return Globe.wrap(u.position - step_taken * (1.0 - tick_share()))


## How much of the time between two marching ticks is over (0 to 1).
func tick_share() -> float:
	return clampf(_tick_timer / TICK, 0.0, 1.0)


## One unit alone marches for a while (see WarField.march for all of them).
func _move(u: Unit, dt: float) -> void:
	_after_march(u, field.march_one(u, HOURS_PER_SIM_SECOND * dt, time))


## A unit came to a port, or to the end of its route.
func _after_march(u: Unit, event: WarField.MarchEvent) -> void:
	if event == WarField.BOARDS_SHIP and u.side == player:
		message.emit("%s is boarding ships." % u.name, "")
	if event != WarField.ARRIVED:
		return
	if not u.orders.is_empty():
		# On to the next place it was sent to, if it still may go there.
		var next_stop := u.orders[0]
		u.orders.remove_at(0)
		if _check_order(u, next_stop) == "":
			_request_route(u, next_stop)
			return
		u.orders.clear()
	if u.side == player and u.player_order and not u.resupplying:
		message.emit("%s reached its position." % u.name, "")


## Is a unit held up by a fight? It was hit in the last two hours, and it is
## still in the hex where the fight caught it (or within 5 km of the spot, if
## that was at the edge of the hex).
func in_battle(u: Unit) -> bool:
	return field.in_battle(u, time)


## Follow the unit's attack target: close to firing range, re-plan the route
## when the target has moved, give up when it is gone (the prototype's rules).
## Called when there is something to decide: WarField.needs_chasing (in C++) asks
## the same questions first, so change both together.
func _chase(u: Unit) -> void:
	var enemy := u.target
	var seen_now := u.side != player or enemy.visible
	if not enemy.alive or enemy.flying or not _politics.at_war(u.side, enemy.side) or not (seen_now or enemy.seen):
		u.target = null
		u.target_lost = time
		halt(u)
		return
	# The player's units only know where the enemy was last seen.
	var aim := enemy.position if seen_now else enemy.last_seen
	var stop_at := u.range_km * 0.85 if seen_now else 2.0
	var gap := Globe.distance(u.position, aim)
	# Once it stands in range it stays there while the enemy does, too.
	if gap <= stop_at + 0.1 or (seen_now and u.path.is_empty() and not u.waiting_for_route and gap <= u.range_km * 0.98):
		if not u.path.is_empty() or u.waiting_for_route:
			halt(u)
		if not seen_now and enemy.mobile:
			message.emit("%s lost contact with the enemy %s." % [u.name, enemy.name.to_lower()], "warn")
			u.target = null
			u.target_lost = time
		return
	if u.at_sea():
		return
	if gap < STRAIGHT_KM and _march_straight(u, aim):
		return
	if u.waiting_for_route:
		return
	var end := u.path[u.path.size() - 1] if not u.path.is_empty() else Vector2.INF
	# Re-plan when the target has moved away from the route's end (at most
	# every half hour, as each plan is a search). Far away, a small move of the
	# target does not matter yet.
	if (u.path.is_empty() or Globe.distance(end, aim) > maxf(5.0, gap * 0.3)) and time - u.chase_requested > 6.0:
		u.chase_requested = time
		_request_route(u, aim)


## The last stretch to a target: straight over open land. Returns false if
## something is in the way (the sea, a closed border), and a route is needed.
func _march_straight(u: Unit, aim: Vector2) -> bool:
	if not u.path.is_empty() and not u.waiting_for_route and u.path.size() == 1 \
			and Globe.distance(u.path[0], aim) < 1.0:
		return true  # already on its way there
	refresh_borders()
	var ends := [MovementGrid.cell_at(u.position), MovementGrid.cell_at(aim)]
	if _line_hours(u.position, aim, _cost_table(u).open, ends) == INF:
		return false
	u.waiting_for_route = false  # a route still being planned is not needed now
	u.destination = aim
	u.wait_hours = 0.0
	u.set_route(PackedVector2Array([aim]), PackedByteArray([0]), PackedFloat32Array([0.0]))
	u.route_hours = hours_left(u)
	return true


## How fast a unit marches across open land at a point, in km per hour.
func speed_kmh_at(u: Unit, p: Vector2) -> float:
	if u.domain == "air":
		return u.speed_kmh
	var c := MovementGrid.cell_at(p)
	return u.speed_kmh * types.terrain_factor(grid.terrain[c]) if c >= 0 else u.speed_kmh


## Game hours until a moving unit is at its destination.
func hours_left(u: Unit) -> float:
	var hours := maxf(u.wait_hours, 0.0)
	var p := u.position
	var was_at_sea := false
	for i in u.path.size():
		var q := u.path[i]
		var km := Globe.distance(p, q)
		var by_sea := u.path_sea[i] == 1
		if by_sea:
			if not was_at_sea and i > 0:
				hours += SeaLanes.LOADING_HOURS
			hours += km / types.ship_speed_kmh
		elif u.path_speed[i] > 0.0:
			hours += km / u.path_speed[i]
		else:
			# Look at the land every few km along the way.
			var pieces := maxi(1, ceili(km / 5.0))
			for k in pieces:
				hours += km / pieces / speed_kmh_at(u, Globe.wrap(p + Globe.delta(p, q) * ((k + 0.5) / pieces)))
		was_at_sea = by_sea
		p = q
	return hours


# ---------------------------------------------------------------- sight

## Everything a country can see with: [position, range in km] for its units,
## installations and cities.
func sensors(side: int) -> Array:
	var out := []
	var further: float = sight_factor.get(side, 1.0)
	for u in of_side(side):
		if u.alive:
			var km := AirForce.PARKED_SIGHT_KM if u.domain == "air" and not u.flying else u.sight_km
			out.append([u.position, km * further])
	for city in _politics.cities:
		if city.owner == side:
			out.append([city.position, types.city_sight_km * further])
	return out


## The same as circles for the fog of war (see FogSensors).
func sight_circles(side: int) -> PackedFloat32Array:
	return sync().sight_circles(side, sight_factor.get(side, 1.0), types.city_sight_km, AirForce.PARKED_SIGHT_KM)


## Can a country see a point right now?
func can_see(side: int, p: Vector2) -> bool:
	look_again()
	return field.sees(side, p)


## Every country looks around again. What it sees (Combat.sees) stays the same
## until the next time, after the next marching tick.
func look_again() -> void:
	var factors := PackedFloat64Array()
	for side in _politics.countries.size():
		factors.append(sight_factor.get(side, 1.0))
	sync().look_again(factors, types.city_sight_km, AirForce.PARKED_SIGHT_KM)


## Update which other countries' units the player can see.
func update_visibility() -> void:
	for u: Unit in sync().update_visibility(player, _politics.owner):
		message.emit("Spotted: %s %s." % [_politics.countries[u.side].name, u.name], "warn")


## Take destroyed units off the map. Called after each combat step.
func remove_dead() -> void:
	var places := sync().take_dead()
	if places.is_empty():
		return
	var gone: Array[Unit] = []
	units = units.duplicate()  # somebody may be going through the old list
	for i in range(places.size() - 1, -1, -1):
		var u := units[places[i]]
		gone.push_front(u)
		units.remove_at(places[i])
		if _by_side.has(u.side):
			var list: Array[Unit] = _by_side[u.side].duplicate()
			list.erase(u)
			_by_side[u.side] = list
	if _by_side_count >= 0:
		_by_side_count = units.size()
	_told_units = units.size()
	_aircraft_count = -1
	for u in gone:
		unit_removed.emit(u)
		# Two units that point at each other would stay in memory for good.
		u.target = null
		u.firing_at = null
		u.helping = null
		u.old_target = null


## Wars started or ended: routes and the land units may use change.
func wars_changed() -> void:
	_cost_tables.clear()
	_links.clear()
	pathfinder.clear_cache()
	for u in units:
		if u.target != null and not _politics.at_war(u.side, u.target.side):
			u.target = null


## After a peace, troops standing in the other country's land march home.
func withdraw(a: int, b: int) -> void:
	wars_changed()
	for u in units:
		if not u.mobile or not u.alive or u.domain == "air" or (u.side != a and u.side != b):
			continue
		var holder := _politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y))
		if holder > 0 and holder != u.side and not _politics.at_war(u.side, holder):
			u.target = null
			u.orders.clear()
			u.helping = null
			if _politics.owner_of(HexGrid.hex_at(u.home.x, u.home.y)) != u.side:
				u.home = own_place_near(u)  # its post is not theirs any more
			_request_route(u, u.home)


## The nearest city of the unit's own country (its own place if there is none).
func own_place_near(u: Unit) -> Vector2:
	var best := u.position
	var best_d := INF
	for city in _politics.cities:
		var d := Globe.distance(city.position, u.position)
		if city.owner == u.side and d < best_d:
			best_d = d
			best = city.position
	return best


## The real equipment of a unit: { name, specs } (empty if it has none).
func equipment_of(u: Unit) -> Dictionary:
	return types.equipment(u.kind, _politics.countries[u.side].bloc)


func unit_by_id(id: int) -> Unit:
	return sync().by_id(id)


# ---------------------------------------------------------------- set-up

## Units are placed like in the prototype: a fort between the capital and
## the border, an observation balloon (the prototype's border radar) further
## out, and the field army spread along the border. Island nations get a
## smaller army. 1900 armies: infantry, cavalry and artillery (no tanks yet).
func _place_units() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = MapNoise.SEED
	for c in _politics.country_list():
		var own := PackedInt32Array()
		for h in range(0, HexGrid.COUNT, 2):
			if _politics.owner[h] == c.id:
				own.append(h)
		# Hexes on the land border with another country.
		var border := PackedInt32Array()
		for h in own:
			for dir in 6:
				var n := HexGrid.neighbour(h, dir)
				if n >= 0 and _politics.owner[n] > 0 and _politics.owner[n] != c.id:
					border.append(h)
					break
		var capital := c.capital_position
		var front := capital
		if not border.is_empty():
			var sum := Vector2.ZERO
			for h in border:
				sum += HexGrid.center(h)
			front = sum / border.size()
		else:
			# No land border: face the nearest other capital.
			var nearest := INF
			for o in _politics.country_list():
				var d := Globe.distance(o.capital_position, capital)
				if o != c and d < nearest:
					nearest = d
					front = _towards(capital, o.capital_position, 120.0)
		var cap_name := c.cities[0].name
		var to_front := capital.distance_to(front)
		_add(rng, "fort", c.id, "Fort %s" % cap_name, _towards(capital, front, 95.0))
		_add(rng, "balloon", c.id, "%s balloon post" % cap_name, _towards(capital, front, to_front * 0.6))

		# The field army, spread out along the border.
		var pool := border
		if pool.is_empty():
			for h in own:
				if HexGrid.center(h).distance_to(front) < 200.0:
					pool.append(h)
		var kinds: Array = ["infantry", "infantry", "artillery"] if c.island \
				else ["infantry", "infantry", "infantry", "cavalry", "cavalry", "artillery"]
		var picks: Array[Vector2] = []
		for i in kinds.size():
			if pool.is_empty():
				break
			var best := Vector2.ZERO
			var best_score := -INF
			for h in pool:
				var p := HexGrid.center(h)
				var score := 0.0
				if picks.is_empty():
					score = -p.distance_to(front)  # the first goes nearest the middle of the border
				else:
					score = INF
					for q in picks:
						score = minf(score, p.distance_to(q))  # the rest spread out
				if score > best_score:
					best_score = score
					best = p
			picks.append(best)
		for i in picks.size():
			var kind: String = kinds[i]
			var unit_name := _next_name(kind, c.id)
			# Stand a little back from the border; artillery further back.
			var at := _towards(picks[i], capital, 90.0 if kind == "artillery" else 45.0)
			_add(rng, kind, c.id, unit_name, at)
	for u in units:
		u.facing = 1 if u.position.x < _politics.countries[u.side].capital_position.x else -1
		if not u.mobile:
			# Forts and balloon posts are known to everyone (as in the prototype).
			u.seen = true
			u.last_seen = u.position


## The name of a country's next unit of a kind: "4th Infantry Div". Numbers of
## units that were destroyed are not used again.
func _next_name(kind: String, side: int) -> String:
	var key := "%d:%s" % [side, types.kinds[kind].short]
	_numbers[key] = _numbers.get(key, 0) + 1
	return "%s %s" % [ordinal(_numbers[key]), types.kinds[kind].short]


## 1 -> "1st", 12 -> "12th", 22 -> "22nd".
static func ordinal(n: int) -> String:
	var ending := "th"
	if n % 100 < 11 or n % 100 > 13:
		ending = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, ending]


## A new unit joins a country's army, at full strength.
func add_unit(kind: String, side: int, at: Vector2) -> Unit:
	var u := types.make(kind, side, _next_name(kind, side), at)
	u.id = _next_id
	_next_id += 1
	u.previous_position = at
	units.append(u)
	units_changed()
	return u


## A fixed unit: a fort or an air-defence site that was built. Everyone knows
## where it is, like the forts of the start.
func add_fixed(kind: String, side: int, unit_name: String, at: Vector2) -> Unit:
	var u := types.make(kind, side, unit_name, at)
	u.id = _next_id
	_next_id += 1
	u.previous_position = at
	u.fixed = true
	u.mobile = false
	u.seen = true
	u.last_seen = at
	units.append(u)
	units_changed()
	return u


## A new unit a little behind another one of its country (see Starts).
func add_beside(kind: String, u: Unit) -> Unit:
	var spot := _towards(u.position, _politics.countries[u.side].capital_position, 14.0)
	var h := _politics.land_hex_near(spot, func(hex: int) -> bool: return _politics.owner[hex] == u.side)
	return add_unit(kind, u.side, HexGrid.center(h) if h >= 0 else u.position)


func _add(rng: RandomNumberGenerator, kind: String, side: int, unit_name: String, at: Vector2) -> void:
	# Put it on the country's own land, on the nearest hex (like the prototype).
	var mine := func(h: int) -> bool: return _politics.owner[h] == side
	var h := _politics.land_hex_near(at, mine)
	if h >= 0:
		at = HexGrid.center(h) + Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))
	var u := types.make(kind, side, unit_name, at)
	u.id = _next_id
	_next_id += 1
	units.append(u)
	units_changed()


static func _towards(from: Vector2, to: Vector2, km: float) -> Vector2:
	var way := Globe.delta(from, to)
	if way.length() < 0.001:
		return from
	return Globe.wrap(from + way.normalized() * km)


# ---------------------------------------------------------------- route costs

## The costs for a unit's routes. Made once per kind and country and kept
## until borders, wars or roads change.
func _cost_table(u: Unit) -> RouteCosts:
	var key := "%s:%d" % [u.kind, u.side]
	if _cost_tables.has(key):
		return _cost_tables[key]
	# Start from everything closed, and open the land it may use.
	var cost := PackedFloat32Array()
	cost.resize(MovementGrid.COUNT)
	cost.fill(INF)
	var paces := _paces_of(u.kind)
	var pace := paces.open
	var allowed := PackedByteArray()
	allowed.resize(_politics.countries.size())
	for id in range(1, allowed.size()):
		allowed[id] = 1 if id == u.side or _politics.at_war(u.side, id) else 0
	for c in _land_cells:
		if allowed[grid.owner[c]]:
			cost[c] = pace[c]
	_open_ports(cost, u.side, u.speed_kmh)
	_cost_tables[key] = paces.with_open(cost)
	return _cost_tables[key]


## The costs for a kind of unit if it could go anywhere on land, whoever
## holds it. Kept until roads or railways change.
func _paces_of(kind: String) -> RouteCosts:
	if _paces.has(kind):
		return _paces[kind]
	if _land_cells.is_empty():
		for c in MovementGrid.COUNT:
			if grid.land[c]:
				_land_cells.append(c)
	var speed := _marching_speed(kind)
	var out := RouteCosts.new()
	out.ways = _ways
	out.open.resize(MovementGrid.COUNT)
	out.open.fill(INF)
	out.road = out.open.duplicate()
	out.rail = out.open.duplicate()
	for c in _land_cells:
		out.open[c] = 1.0 / (speed * types.terrain_factor(grid.terrain[c]))
	for c in MovementGrid.COUNT:
		if _ways[c] & 0xffff:
			_set_way_pace(out, speed, c)
	_paces[kind] = out
	return out


## Speed over open plains of a kind of unit, or of supply wagons ("wagon").
func _marching_speed(kind: String) -> float:
	return types.wagon_kmh if kind == "wagon" else types.kinds[kind].speed_kmh


## The costs for a country's supplies: trains and wagons, only over its own
## land. `depots` are cells that are open even if they are mostly sea.
func supply_costs(side: int, depots: Array) -> RouteCosts:
	refresh_borders()
	var paces := _paces_of("wagon")
	var open := PackedFloat32Array()
	open.resize(MovementGrid.COUNT)
	open.fill(INF)
	for c in _land_cells:
		if grid.owner[c] == side:
			open[c] = paces.open[c]
	for c: int in depots:
		if open[c] == INF:
			open[c] = 1.0 / types.wagon_kmh
	return paces.with_open(open)


func _set_way_pace(costs: RouteCosts, speed: float, c: int) -> void:
	var road: Dictionary = roads.kind(false, roads.tier_at(c, false))
	costs.road[c] = 1.0 / (speed * road.march_bonus * maxf(types.terrain_factor(grid.terrain[c]), 0.7))
	costs.rail[c] = 1.0 / float(roads.kind(true, roads.tier_at(c, true)).speed_kmh)


## Roads or railways were built in these cells: routes may use them from now on.
func roads_built(cells := PackedInt32Array()) -> void:
	_ways = roads.ways.duplicate()
	field.set_ways(_ways)
	for p: Dictionary in sea_lanes.ports:
		_ways[p.cell] |= RoadNetwork.PORT_BIT
	for kind: String in _paces:
		# New tables: searches on other threads may be reading the old ones.
		var old: RouteCosts = _paces[kind]
		var costs := old.with_open(old.open)
		costs.road = old.road.duplicate()
		costs.rail = old.rail.duplicate()
		costs.ways = _ways
		for c in cells:
			_set_way_pace(costs, _marching_speed(kind), c)
		_paces[kind] = costs
	for key: String in _cost_tables:
		_cost_tables[key] = _paces_of(key.get_slice(":", 0)).with_open(_cost_tables[key].open)
	pathfinder.clear_cache()


## A port town on the shore may sit in a cell that is mostly sea: its own
## country can still march in and out of it.
func _open_ports(cost: PackedFloat32Array, side: int, speed: float) -> void:
	for p: Dictionary in sea_lanes.ports:
		if SeaLanes.holder(p) == side and cost[p.cell] == INF:
			cost[p.cell] = 1.0 / speed


## A port was built: ships can use it as soon as its routes are worked out.
func open_port(f: Facility) -> void:
	sea_lanes.open_port(f, grid, types.ship_speed_kmh)


## Let the routes use new ports whose sea lanes are ready.
func take_new_ports(wait: bool) -> void:
	if sea_lanes.collect(types.ship_speed_kmh, wait):
		_cost_tables.clear()
		_links.clear()
		roads_built()


## The sea lanes a country can use: between ports it holds. (Sailing into
## an enemy harbour needs a navy, which comes later.)
func _lanes_for(side: int) -> Dictionary:
	if _links.has(side):
		return _links[side]
	var own := {}
	for p: Dictionary in sea_lanes.ports:
		if SeaLanes.holder(p) == side:
			own[p.cell] = true
	var out := {}
	for from: int in sea_lanes.links:
		if own.has(from):
			out[from] = (sea_lanes.links[from] as Array).filter(
					func(link: Array) -> bool: return own.has(link[0]))
	_links[side] = out
	return out


## Like the cost table, but any land may be crossed: for units withdrawing
## from another country's land after a peace.
func _withdrawal_table(u: Unit) -> RouteCosts:
	return _paces_of(u.kind)


## A whole country changed hands (a surrender): work everything out again.
func _all_borders_changed() -> void:
	_changed_cells.clear()
	grid.update_owners(_politics)
	_cost_tables.clear()
	_links.clear()
	pathfinder.clear_cache()


## Bring the cost tables up to date with captured land. Many hexes can change
## hands in one step, so this is done once, when the next route is needed, and
## only for the cells that changed (doing the whole map made the game stutter).
func refresh_borders() -> void:
	if _changed_cells.is_empty():
		return
	grid.update_cells(_changed_cells, _politics)
	for key: String in _cost_tables:
		var parts := key.split(":")
		var side := parts[1].to_int()
		var speed: float = types.kinds[parts[0]].speed_kmh
		var pace := _paces_of(parts[0]).open
		# Route searches on other threads may be reading the old table.
		var cost: PackedFloat32Array = (_cost_tables[key] as RouteCosts).open.duplicate()
		for c in _changed_cells:
			var holder := grid.owner[c]
			if holder == side or _politics.at_war(side, holder):
				cost[c] = pace[c]
			else:
				cost[c] = INF
		_open_ports(cost, side, speed)
		_cost_tables[key] = _paces_of(parts[0]).with_open(cost)
	_changed_cells.clear()
	_links.clear()  # a port may have changed hands
	pathfinder.clear_cache()
