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
## Where somebody holds waters that are not theirs: the shipping lanes that run
## through them (named as in SeaLanes.lanes), and the ports (by their cells) that lie
## in them -> the countries that hold them. See look_at_seas.
var held_lanes := {}
var held_ports := {}
var sea_lanes := SeaLanes.new()
## Aircraft: they do not march, so AirForce flies them.
var air := AirForce.new()
## Warships: Army sails them, Navy decides and fights.
var navy := Navy.new()
## Sandbox mode: which rules are switched on, and for whom.
var cheats := Cheats.new()
## The player's country (their units' messages are shown).
var player := 1
## Simulation time in sim seconds since the start (1 sim second = 5 game minutes).
var time := 0.0
## Country id -> how many times further it sees than in 1900 (see Research).
var sight_factor := {}
## Places that a country's spies watch today (see ForeignAffairs): whose, and where.
var eyes_side := PackedInt32Array()
var eyes_at := PackedVector2Array()
const EYES_KM := 70.0

var _world: WorldMap
var _politics: PoliticalMap
var _next_id := 1
# "side:kind" -> how many such units the country has ever had, for their names.
var _numbers := {}
# Cost tables for route finding, one per unit kind and country (see _cost_table).
var _cost_tables := {}
# Speeds of each unit kind in every cell (see _paces_of).
var _paces := {}
# For each cell: how much faster its road is than open country (0: none), and the
# hours per km of its railway. The same for all kinds of units.
var _road_bonus := PackedFloat64Array()
var _rail_paces := PackedFloat32Array()
# Sea lanes each country may use (between its own ports), made when needed.
var _links := {}
# RoadNetwork.ways with the ports marked, for route finding.
var _ways := PackedInt32Array()
## Marching is worked out this often, in sim seconds (0.5 = 2.5 game minutes).
## Between two ticks the units are drawn gliding along (see shown_position).
const TICK := 0.5
## How often to look which shipping lanes are cut, in sim seconds (a game hour).
const SEAS_EVERY := 12.0
var _seas_timer := 0.0
# Has anybody taken waters since then?
var _seas_changed := false
const HOURS_PER_SIM_SECOND := GameClock.MINUTES_PER_SIM_SECOND / 60.0
## Up to this many units of a group stand together in one hex. A bigger group
## fills more hexes side by side, this far apart.
const STACK := 4
## On the Earth: field units at the start = ARMY_SIZE x (millions of people) ^ ARMY_POWER.
const ARMY_SIZE := 2.0
const ARMY_POWER := 0.55
const MOST_AT_START := 60
## How much closer together they stand on a border with an enemy in a war that is
## already going on, with another enemy, near the capital, and in far colonies.
const AT_WAR_CLOSER := 16.0
const ENEMY_CLOSER := 5.0
const HOME_CLOSER := 3.0
const FAR_CLOSER := 0.4
const HOME_KM := 1000.0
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
var _aircraft_by_side := {}
var _ships: Array[Unit] = []
var _ships_count := -1
var _ships_by_side := {}
# On the Earth: kind of unit -> cells with new roads its tables do not know yet.
var _late_cells := {}


## The land and the borders, before there are any units (enough to show the
## countries of the Earth on the start screen).
func look_at(world: WorldMap, politics: PoliticalMap) -> void:
	_world = world
	_politics = politics
	types.load_data()
	grid.setup(world, politics)
	tell_cheats()
	field.set_map(Globe.WIDTH, {"width": HexGrid.WIDTH, "radius": HexGrid.RADIUS, "row": HexGrid.ROW_SPACING,
			"cols": HexGrid.COLS, "rows": HexGrid.ROWS},
			{"km": MovementGrid.CELL_KM, "cols": MovementGrid.COLS, "rows": MovementGrid.ROWS})
	var kinds_of_land := range(UnitTypes.TERRAIN_KEYS.size())
	field.set_rules({"ship_kmh": types.ship_speed_kmh, "loading_hours": SeaLanes.LOADING_HOURS,
			"in_battle_speed": types.in_battle_speed, "dug_in": types.dug_in, "retreating": types.retreating,
			"fort_cover": types.fort_cover, "fort_cover_km": types.fort_cover_km,
			"terrain_speed": kinds_of_land.map(types.terrain_factor),
			"terrain_cover": kinds_of_land.map(types.defence_factor)}, grid.terrain)
	politics.waters.setup(politics, world, field)


func setup(world: WorldMap, politics: PoliticalMap) -> void:
	if _world == null:
		look_at(world, politics)
	politics.waters.changed.connect(func(_hexes: PackedInt32Array) -> void: _seas_changed = true)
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
		_aircraft_by_side = {}
		for u in _aircraft:
			if not _aircraft_by_side.has(u.side):
				var list: Array[Unit] = []
				_aircraft_by_side[u.side] = list
			(_aircraft_by_side[u.side] as Array[Unit]).append(u)
	return _aircraft


## The aircraft units of one country. (Do not change it.)
func aircraft_of(side: int) -> Array[Unit]:
	aircraft()
	if _aircraft_by_side.has(side):
		return _aircraft_by_side[side]
	var none: Array[Unit] = []
	return none


## All warships of the world, in the order of `units`. (Do not change it.)
func ships() -> Array[Unit]:
	if _ships_count != units.size():
		_ships_count = units.size()
		_ships = []
		_ships_by_side = {}
		for u in units:
			if u.domain != "sea":
				continue
			_ships.append(u)
			if not _ships_by_side.has(u.side):
				var list: Array[Unit] = []
				_ships_by_side[u.side] = list
			(_ships_by_side[u.side] as Array[Unit]).append(u)
	return _ships


## The warships of one country. (Do not change it.)
func ships_of(side: int) -> Array[Unit]:
	ships()
	if _ships_by_side.has(side):
		return _ships_by_side[side]
	var none: Array[Unit] = []
	return none


## Units came, went or changed sides: make the lists above again.
func units_changed() -> void:
	_by_side_count = -1
	_ships_count = -1
	_aircraft_count = -1
	_told_units = -1


## The field, knowing about all units, wars and cities as they are now.
func sync() -> WarField:
	if _told_units != units.size():
		_told_units = units.size()
		field.set_units(units)
	if _told_wars != _politics.wars_version:
		_told_wars = _politics.wars_version
		field.set_wars(_politics.war_table(), _politics.war_columns)
	if _told_cities != _politics.cities_version:
		_told_cities = _politics.cities_version
		var at := PackedVector2Array()
		var owners := PackedInt32Array()
		for city in _politics.cities:
			at.append(city.position)
			owners.append(city.owner)
		field.set_cities(at, owners)
	return field


## The places spies watch from now on.
func set_eyes(sides: PackedInt32Array, at: PackedVector2Array) -> void:
	eyes_side = sides
	eyes_at = at
	field.set_eyes(eyes_side, eyes_at, EYES_KM)


## Rules of sandbox mode changed that the field follows.
func tell_cheats() -> void:
	field.set_cheats(cheats.unhurt(_politics.countries.size()), cheats.see_all)


## A saved game was loaded: tell the field everything again.
func forget_told() -> void:
	units_changed()
	_told_wars = -1
	_told_cities = -1
	tell_cheats()
	set_eyes(eyes_side, eyes_at)


# ---------------------------------------------------------------- orders

## Order a unit to move to a point. The route is worked out on a background
## thread; the unit starts moving when it arrives (usually the next frame).
## With `later`, a unit on the move finishes its present march first and goes
## there next. Returns "" if the order was accepted, or the reason it was not.
func order_move(u: Unit, target: Vector2, later := false) -> String:
	if u.domain == "air":
		return air.order_to(u, target)
	if u.domain == "sea":
		return navy.order_to(u, target, later)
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
	var fleet := list.filter(func(u: Unit) -> bool: return u.domain == "sea")
	if not fleet.is_empty():
		var why := navy.order_fleet(fleet, target, later)
		refused = why if why != "" else refused
	list = list.filter(func(u: Unit) -> bool: return u.domain == "land")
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
	if u.domain == "sea":
		return navy.order_attack(u, enemy)
	if enemy.flying:
		return "Only fighters can attack aircraft in the air."
	if not _politics.at_war(u.side, enemy.side):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[enemy.side].name
	if not u.fights():
		return "%s cannot fight." % u.name
	if Navy.afloat(enemy):
		return "Troops cannot attack ships at sea. Send warships or aircraft."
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
	if u.domain == "sea":
		return "" if navy.water_near(u, target) != Vector2.INF else "Ships can only sail at sea."
	if not attacking and not _world.is_land_at(target.x, target.y):
		return "Ground units cannot go into the sea."
	refresh_borders()
	var holder := _politics.owner_of(HexGrid.hex_at(target.x, target.y))
	if not _politics.may_enter(u.side, holder):
		return "That is %s territory: troops may only go there at war, or through allies in the same war." % _politics.countries[holder].name
	return ""


func _request_route(u: Unit, target: Vector2) -> void:
	refresh_borders()
	u.destination = target
	u.waiting_for_route = true
	var tag := "%s:%d" % [u.kind, u.side]
	var cost := _cost_table(u)
	if u.domain == "sea":
		pathfinder.request([u.id, target], u.position, target, cost, {}, tag)
		return
	if _must_leave(u):
		cost = _withdrawal_table(u)
		tag += ":out"
	pathfinder.request([u.id, target], u.position, target, cost, _lanes_for(u.side), tag)


## Is the unit standing on land it may not use (another country's, after a
## peace)? Then it may cross any land to get back.
func _must_leave(u: Unit) -> bool:
	var cell := MovementGrid.cell_at(u.position)
	return cell >= 0 and grid.land[cell] and _cost_table(u).at(cell) == INF


## Apply routes that have been worked out. Call once a frame. With `most_ms`,
## it stops after so many milliseconds and goes on in the next call: when
## thousands of units are sent somewhere at once, the picture does not stop.
func collect_routes(most_ms := INF) -> void:
	var began := Time.get_ticks_usec()
	while true:
		var result := pathfinder.next_result()
		if result.is_empty():
			return
		_take_route(result)
		if Time.get_ticks_usec() - began > most_ms * 1000.0:
			return


func _take_route(result: Array) -> void:
	var u := unit_by_id(result[0][0])
	if u == null or not u.waiting_for_route or u.destination != result[0][1]:
		return  # it is gone, or was sent somewhere else since
	u.waiting_for_route = false
	var cells: PackedInt32Array = result[1]
	if cells.is_empty():
		if navy.send_ashore(u):
			return
		if u.side == player:
			message.emit("%s cannot find a route there." % u.name, "warn")
		u.target = null
		u.orders.clear()
		return
	_set_path(u, cells)


## Turn a route (a list of cells) into the points the unit travels through:
## along the curves of roads and railways where they link two cells, along the
## sea lane where two cells are far apart, and else from cell to cell, ending
## exactly at the destination.
func _set_path(u: Unit, cells: PackedInt32Array) -> void:
	if u.domain == "sea":
		navy.set_course(u, cells)
		return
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
	# Leave out the zigzags from cell to cell across open country, and places
	# where it runs up a line and straight back again.
	var costs := _withdrawal_table(u) if _must_leave(u) else _cost_table(u)
	sync().shape_route(u, points, sea, speeds, costs.open, costs.limits(), SPUR_KM)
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
	if u.domain == "sea":
		u.target_building = null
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
	_seas_timer += dt
	if _seas_timer >= SEAS_EVERY:
		_seas_timer = 0.0
		if _seas_changed:
			look_at_seas()
	# Finer steps change nothing you could see and cost a lot at 100× speed.
	_tick_timer += dt
	if _tick_timer < TICK - 1e-6:
		return
	dt = _tick_timer
	_tick_timer = 0.0
	# First every unit with a target decides where to go, then all march at the
	# same time: each one sees the others where they stood when the tick began.
	for u: Unit in sync().chasers(player, time, STRAIGHT_KM):
		if u.domain != "sea":  # (see Navy)
			_chase(u)
	var events := field.march(HOURS_PER_SIM_SECOND * dt, time)
	for i in range(0, events.size(), 2):
		_after_march(events[i], events[i + 1])
	navy.carry_decks()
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
	var costs := _cost_table(u)
	if sync().straight_hours(u.position, aim, costs.open, costs.limits()) == INF:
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
	return field.hours_left(u)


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
	factors.resize(_politics.countries.size())
	factors.fill(1.0)
	for side: int in sight_factor:
		factors[side] = sight_factor[side]
	sync().look_again(factors, types.city_sight_km, AirForce.PARKED_SIGHT_KM)


## Update which other countries' units the player can see.
func update_visibility() -> void:
	var spotted := sync().update_visibility(player, _politics.owner)
	navy.hide_submarines()
	for u: Unit in spotted:
		if not u.seen:
			continue  # a submarine under water
		message.emit("Spotted: %s %s." % [_politics.countries[u.side].name, u.name], "warn")
	air.look_at_radar()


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
	_ships_count = -1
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
		if not u.mobile or not u.alive or u.domain != "land" or (u.side != a and u.side != b):
			continue
		var holder := _politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y))
		if not _politics.may_enter(u.side, holder):
			u.target = null
			u.orders.clear()
			u.helping = null
			if _politics.owner_of(HexGrid.hex_at(u.home.x, u.home.y)) != u.side:
				u.home = own_place_near(u)  # its post is not theirs any more
			_request_route(u, u.home)


## Put a unit somewhere else at once: its new post.
func put_at(u: Unit, at: Vector2) -> void:
	if u.mobile:
		u.target = null
		u.helping = null
		u.orders.clear()
		_stop(u)
	u.position = at
	u.previous_position = at
	u.home = at
	u.garrison = at
	u.last_seen = at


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
	var hexes := MapTables.by_owner(_politics.owner, _politics.countries.size())
	var foes := _foes_at_start() if MapPlan.is_earth() else {}
	for c in _politics.country_list():
		var own := _every_other(hexes[c.id])
		# Hexes on the land border with another country.
		var others := PackedByteArray()
		others.resize(_politics.countries.size())
		others.fill(1)
		others[0] = 0
		others[c.id] = 0
		var border := _every_other(_politics.border_of(c.id, others))
		if MapPlan.is_earth():
			_place_earth_units(rng, c, own, border, foes.get(c.id, {}))
			continue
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


static func _every_other(hexes: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for h in hexes:
		if h & 1 == 0:
			out.append(h)
	return out


## On the Earth: country id -> { enemy -> how close together to stand there }.
func _foes_at_start() -> Dictionary:
	var out := {}
	for what: Array in [["enemies", ENEMY_CLOSER], ["wars", AT_WAR_CLOSER]]:
		for pair in Nations.pairs(_politics, what[0]):
			for side: int in [pair.x, pair.y]:
				if not out.has(side):
					out[side] = {}
				out[side][pair.x + pair.y - side] = what[1]
	return out


## The army of a real country at the start: bigger the more people it has, and
## spread along all of its borders, most of it where its enemies and its capital
## are. An island nation has it spread over the land. `foes`: see above.
func _place_earth_units(rng: RandomNumberGenerator, c: Country, own: PackedInt32Array, border: PackedInt32Array, foes: Dictionary) -> void:
	var count := clampi(roundi(ARMY_SIZE * (0.4 + 0.8 * c.technology) * pow(_politics.people_at_start[c.id], ARMY_POWER)), 1, MOST_AT_START)
	var pool := PackedVector2Array()
	var weights := PackedFloat32Array()
	var capital := c.capital_position
	var guards := 0  # how much border is there near the capital?
	for h in (own if border.is_empty() else border):
		var at := HexGrid.center(h)
		var km := Globe.distance(at, capital)
		guards += int(km < HOME_KM)
		pool.append(at)
		weights.append(HOME_CLOSER if km < HOME_KM else 1.0 if km < HOME_KM * 2.5 else FAR_CLOSER)
	if guards < 20:  # Britain and its colonies: some stay at home
		for h in own:
			if Globe.distance_squared(HexGrid.center(h), capital) < HOME_KM * HOME_KM / 4.0:
				pool.append(HexGrid.center(h))
				weights.append(HOME_CLOSER)
	for foe: int in foes:
		var only := PackedByteArray()
		only.resize(_politics.countries.size())
		only[foe] = 1
		for h in _every_other(_politics.border_of(c.id, only)):
			var at := HexGrid.center(h)
			pool.append(at)
			weights.append(foes[foe] * (1.0 if Globe.distance(at, capital) < HOME_KM * 2.5 else FAR_CLOSER * FAR_CLOSER))
	if pool.is_empty():
		pool.append(capital)
		weights.append(1.0)
	var front := pool[0]
	for p in pool:
		if Globe.distance_squared(p, capital) < Globe.distance_squared(front, capital):
			front = p
	if count >= 3:
		_add(rng, "fort", c.id, "Fort %s" % c.cities[0].name, _towards(capital, front, minf(95.0, Globe.distance(capital, front) * 0.8)))
		_add(rng, "balloon", c.id, "%s balloon post" % c.cities[0].name, _towards(capital, front, minf(120.0, Globe.distance(capital, front) * 0.6)))
	var kinds: Array = ["infantry", "infantry", "artillery"] if c.island \
			else ["infantry", "cavalry", "infantry", "artillery", "infantry", "cavalry"]
	var picks := field.spread(pool, count, front, weights)
	for i in count:
		var kind: String = kinds[i % kinds.size()]
		var post := picks[i % picks.size()]
		var town := c.cities[0].position
		for city in c.cities:
			if Globe.distance_squared(city.position, post) < Globe.distance_squared(town, post):
				town = city.position
		# A little back from the border, towards the nearest town.
		var back := minf(90.0 if kind == "artillery" else 45.0, Globe.distance(post, town) * 0.7)
		_add(rng, kind, c.id, _next_name(kind, c.id), _towards(post, town, back))


## The name of a country's next unit of a kind: "4th Infantry Div". Numbers of
## units that were destroyed are not used again.
func _next_name(kind: String, side: int) -> String:
	var key := "%d:%s" % [side, types.kinds[kind].short]
	_numbers[key] = _numbers.get(key, 0) + 1
	if types.kinds[kind].get("domain", "land") == "sea":
		return "%s %d" % [types.kinds[kind].short, _numbers[key]]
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
	if u.domain == "sea":
		navy.fit_out(u)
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
	if u.domain == "sea":
		return navy.costs(u)
	var key := "%s:%d" % [u.kind, u.side]
	if _cost_tables.has(key):
		return _cost_tables[key]
	var allowed := PackedByteArray()
	allowed.resize(_politics.countries.size())
	for id in range(1, allowed.size()):
		allowed[id] = int(_politics.may_enter(u.side, id))
	_cost_tables[key] = _paces_of(u.kind).for_country(grid.owner, allowed, _port_cells(u.side), 1.0 / types.kinds[u.kind].speed_kmh)
	return _cost_tables[key]


## The costs for a kind of unit if it could go anywhere on land, whoever
## holds it. Kept until roads or railways change.
func _paces_of(kind: String) -> RouteCosts:
	if _paces.has(kind):
		return _paces[kind]
	var speed := _marching_speed(kind)
	var out := RouteCosts.new()
	out.ways = _ways
	var by_terrain := PackedFloat32Array()
	by_terrain.resize(256)
	var on_roads := PackedFloat64Array()
	on_roads.resize(256)
	for i in UnitTypes.TERRAIN_KEYS.size():
		by_terrain[i] = 1.0 / (speed * types.terrain_factor(i))
		on_roads[i] = maxf(types.terrain_factor(i), 0.7)
	out.open = MapTables.paces(grid.land, grid.terrain, by_terrain)
	if _road_bonus.is_empty():
		_road_bonus.resize(MovementGrid.COUNT)
		_rail_paces.resize(MovementGrid.COUNT)
		_rail_paces.fill(INF)
		for c in MapTables.with_bits(_ways, 0xffff):
			_look_at_way(c)
	out.road = MapTables.road_paces(_road_bonus, grid.terrain, on_roads, speed)
	out.rail = _rail_paces
	_paces[kind] = out
	return out


## Speed over open plains of a kind of unit, or of supply wagons ("wagon").
func _marching_speed(kind: String) -> float:
	return types.wagon_kmh if kind == "wagon" else types.kinds[kind].speed_kmh


## The costs for a country's supplies: trains and wagons, only over its own
## land and that of allies in the same war. `depots` are cells that are open even if they are mostly sea.
func supply_costs(side: int, depots: Array) -> RouteCosts:
	refresh_borders()
	var paces := _paces_of("wagon")
	var own := PackedByteArray()
	own.resize(_politics.countries.size())
	own[side] = 1
	for friend in _politics.lets_through(side):
		own[friend] = 1
	return paces.for_country(grid.owner, own, PackedInt32Array(depots), 1.0 / types.wagon_kmh)


func _look_at_way(c: int) -> void:
	_road_bonus[c] = roads.kind(false, roads.tier_at(c, false)).march_bonus
	_rail_paces[c] = 1.0 / float(roads.kind(true, roads.tier_at(c, true)).speed_kmh)


## Roads or railways were built in these cells: routes may use them from now on.
func roads_built(cells := PackedInt32Array()) -> void:
	_ways = roads.ways.duplicate()
	field.set_ways(_ways)
	if not _road_bonus.is_empty():
		_rail_paces = _rail_paces.duplicate()
		for c in cells:
			_look_at_way(c)
	for p: Dictionary in sea_lanes.ports:
		_ways[p.cell] |= RoadNetwork.PORT_BIT
	for kind: String in _paces:
		if MapPlan.is_earth():
			# Somewhere a road is finished almost every hour, and these tables are
			# big: one kind of unit after the other (see learn_roads).
			_late_cells[kind] = _late_cells.get(kind, PackedInt32Array()) + cells
		else:
			_learn_roads(kind, cells)
	if not MapPlan.is_earth():
		_cost_tables.clear()
		pathfinder.clear_cache()


## One kind of unit learns about roads built lately (once a game hour).
func learn_roads() -> void:
	if _late_cells.is_empty():
		return
	var kind: String = _late_cells.keys()[0]
	_learn_roads(kind, _late_cells[kind])
	_late_cells.erase(kind)
	_cost_tables.clear()
	pathfinder.clear_cache()


func _learn_roads(kind: String, cells: PackedInt32Array) -> void:
	# New tables: searches on other threads may be reading the old ones.
	var old: RouteCosts = _paces[kind]
	var costs := old.with_open(old.open)
	costs.road = old.road.duplicate()
	costs.rail = _rail_paces
	costs.ways = _ways
	for c in cells:
		costs.road[c] = 1.0 / (_marching_speed(kind) * _road_bonus[c] * maxf(types.terrain_factor(grid.terrain[c]), 0.7))
	_paces[kind] = costs


## A port town on the shore may sit in a cell that is mostly sea: its own
## country can still march in and out of it.
func _port_cells(side: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for p: Dictionary in sea_lanes.ports:
		if SeaLanes.holder(p) == side:
			out.append(p.cell)
	return out


## A port was built: ships can use it as soon as its routes are worked out.
func open_port(f: Facility) -> void:
	sea_lanes.open_port(f, grid, types.ship_speed_kmh)


## Let the routes use new ports whose sea lanes are ready.
func take_new_ports(wait: bool) -> void:
	if sea_lanes.collect(types.ship_speed_kmh, wait):
		_seas_changed = _seas_changed or not _politics.waters.held.is_empty()
		_cost_tables.clear()
		_links.clear()
		roads_built()


## Somebody took waters: which shipping lanes and ports lie in them? (At most once a
## game hour, because all routes have to be planned anew after it.)
func look_at_seas() -> void:
	_seas_changed = false
	var docks := PackedInt32Array()
	for p: Dictionary in sea_lanes.ports:
		docks.append(p.dock)
	var found := MapTables.cut_off(_politics.waters.held, sea_lanes.lanes, docks, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING,
			Vector2i(MovementGrid.COLS, MovementGrid.ROWS), MovementGrid.CELL_KM)
	var ports_now := {}
	for i: int in found[1]:
		ports_now[sea_lanes.ports[i].cell] = found[1][i]
	if found[0] == held_lanes and ports_now == held_ports:
		return
	var before := {}
	for p: Dictionary in sea_lanes.ports:
		if SeaLanes.holder(p) == player:
			before[p.cell] = is_cut_off(p)
	held_lanes = found[0]
	held_ports = ports_now
	_links.clear()
	pathfinder.clear_cache()
	for now: bool in [true, false]:
		var names := PackedStringArray()
		for p: Dictionary in sea_lanes.ports:
			if before.has(p.cell) and before[p.cell] != now and is_cut_off(p) == now:
				names.append((p.facility as Facility).name if p.has("facility") else (p.city as City).name)
		if names.is_empty():
			continue
		var where := ", ".join(names.slice(0, 3)) + (" and %d more ports" % (names.size() - 3) if names.size() > 3 else "")
		if now:
			message.emit("The enemy holds the waters off %s: troop and merchant ships cannot pass until a warship of ours takes them back." % where, "bad")
		else:
			message.emit("The waters off %s are free again: ships can pass." % where, "good")


## Does an enemy hold the water in front of a port? The port itself stays open,
## but no troop ship and no merchant can pass there.
func is_cut_off(p: Dictionary) -> bool:
	return held_ports.has(p.cell) and _enemy_among(SeaLanes.holder(p), held_ports[p.cell])


## The share of a country's ports (the large ones count for more) that merchants can
## still reach: 1 for a country without ports, which trades over land.
func open_to_trade(side: int) -> float:
	if held_ports.is_empty():
		return navy.trade_left(side)
	var all := 0.0
	var free := 0.0
	for p: Dictionary in sea_lanes.ports:
		if SeaLanes.holder(p) == side:
			var size := 0.05 + ((p.city as City).population if p.has("city") else 0.0)
			all += size
			free += 0.0 if is_cut_off(p) else size
	return free / all * navy.trade_left(side) if all > 0.0 else 1.0


func _enemy_among(side: int, holders: PackedInt32Array) -> bool:
	for holder in holders:
		if _politics.at_war(side, holder):
			return true
	return false


## The sea lanes a country can use: between ports it holds, as long as no enemy
## holds waters on the way. Then other lanes may still lead there.
## (Navy.send_ashore lands troops anywhere else.)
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
			out[from] = (sea_lanes.links[from] as Array).filter(func(link: Array) -> bool:
					return own.has(link[0]) and not (held_lanes.has(Vector2i(from, link[0]))
							and _enemy_among(side, held_lanes[Vector2i(from, link[0])])))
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


## Bring the land that routes may use up to date with captured land. Many hexes
## can change hands in one step, so this is done once, when the next route is
## needed, and only for the cells that changed.
func refresh_borders() -> void:
	if _changed_cells.is_empty():
		return
	grid.update_cells(_changed_cells, _politics)
	_cost_tables.clear()
	_changed_cells.clear()
	_links.clear()  # a port may have changed hands
	pathfinder.clear_cache()
