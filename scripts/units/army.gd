## Army: all units and installations of all countries, their movement, and
## what each country can see.
##
## Set up once with setup(); then step(dt) is called for every fixed
## simulation step (GameClock.sim_step), and collect_routes() once a frame.
class_name Army
extends RefCounted

## A message for the player, for example "1st Infantry Div reached its position".
signal message(text: String)

## The order of the prototype's division numbers.
const ORDINALS := ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th"]

var units: Array[Unit] = []
var types := UnitTypes.new()
var grid := MovementGrid.new()
var roads := RoadNetwork.new()
var pathfinder := Pathfinder.new()
## The player's country (their units' messages are shown).
var player := 1

var _world: WorldMap
var _politics: PoliticalMap
var _next_id := 1
# Cost tables for route finding, one per unit kind and country (see _cost_table).
var _cost_tables := {}
var _seen_timer := 0.0
var _borders_dirty := false


func setup(world: WorldMap, politics: PoliticalMap) -> void:
	_world = world
	_politics = politics
	types.load_data()
	grid.setup(world, politics)
	_place_units()
	var places := {}
	for u in units:
		if not u.mobile:
			if not places.has(u.side):
				places[u.side] = []
			places[u.side].append(u.position)
	roads.build(grid, politics, places)
	politics.hex_changed.connect(func(_hex: int) -> void: _borders_changed())


# ---------------------------------------------------------------- orders

## Order a unit to move to a point. The route is worked out on a background
## thread; the unit starts moving when it arrives (usually the next frame).
## Returns "" if the order was accepted, or the reason it was not.
func order_move(u: Unit, target: Vector2) -> String:
	if not u.mobile:
		return "%s cannot move." % u.name
	if not _world.is_land_at(target.x, target.y):
		return "Ground units cannot go into the sea."
	_refresh_borders()
	var holder := _politics.owner_of(HexGrid.hex_at(target.x, target.y))
	if holder != u.side and not _politics.at_war(u.side, holder):
		return "That is %s territory: troops may only go there at war." % _politics.countries[holder].name
	u.destination = target
	u.waiting_for_route = true
	pathfinder.request(u.id, u.position, target, _cost_table(u), grid.way,
			"%s:%d" % [u.kind, u.side])
	return ""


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
				message.emit("%s cannot find a land route there." % u.name)
			continue
		# Walk through the centre of each cell, ending exactly at the destination.
		var points := PackedVector2Array()
		for i in range(1, cells.size() - 1):
			points.append(MovementGrid.centre(cells[i]))
		points.append(u.destination)
		u.path = points
		u.route_hours = travel_hours(u, u.position, points)


## Stop a unit where it is.
func halt(u: Unit) -> void:
	u.path = PackedVector2Array()
	u.waiting_for_route = false


# ---------------------------------------------------------------- simulation

## Called for every fixed simulation step; dt is in sim seconds.
func step(dt: float) -> void:
	for u in units:
		if u.mobile and not u.path.is_empty():
			_move(u, dt)
	_seen_timer += dt
	if _seen_timer >= 0.25:
		_seen_timer = 0.0
		update_visibility()


func _move(u: Unit, dt: float) -> void:
	# km per sim second = km per hour x hours per sim second.
	var km := speed_kmh_at(u, u.position) * GameClock.MINUTES_PER_SIM_SECOND / 60.0 * dt
	while km > 0.0 and not u.path.is_empty():
		var next := u.path[0]
		var d := u.position.distance_to(next)
		if absf(next.x - u.position.x) > 0.5:
			u.facing = 1 if next.x > u.position.x else -1
		if d <= km:
			u.position = next
			km -= d
			u.path.remove_at(0)
		else:
			u.position += (next - u.position) / d * km
			km = 0.0
	if u.path.is_empty() and u.side == player:
		message.emit("%s reached its position." % u.name)


## How fast a unit goes at a point, in km per hour.
func speed_kmh_at(u: Unit, p: Vector2) -> float:
	var c := MovementGrid.cell_at(p)
	if c < 0:
		return u.speed_kmh
	match grid.way[c]:
		MovementGrid.Way.RAIL:
			return types.rail_speed_kmh
		MovementGrid.Way.ROAD:
			return u.speed_kmh * types.road_bonus * maxf(types.terrain_factor(grid.terrain[c]), 0.7)
	return u.speed_kmh * types.terrain_factor(grid.terrain[c])


## Travel time along points from a start, in game hours.
func travel_hours(u: Unit, from: Vector2, points: PackedVector2Array) -> float:
	var hours := 0.0
	var p := from
	for q in points:
		hours += p.distance_to(q) / speed_kmh_at(u, (p + q) / 2.0)
		p = q
	return hours


# ---------------------------------------------------------------- sight

## Everything a country can see with: [position, range in km] for its units,
## installations and cities.
func sensors(side: int) -> Array:
	var out := []
	for u in units:
		if u.side == side:
			out.append([u.position, u.sight_km])
	for city in _politics.cities:
		if city.owner == side:
			out.append([city.position, City.VIEW_RANGE])
	return out


## Can a country see a point right now?
func can_see(side: int, p: Vector2) -> bool:
	for s: Array in sensors(side):
		var r: float = s[1]
		if (s[0] as Vector2).distance_squared_to(p) <= r * r:
			return true
	return false


## Update which other countries' units the player can see.
func update_visibility() -> void:
	var mine := sensors(player)
	for u in units:
		if u.side == player:
			continue
		u.visible = false
		for s: Array in mine:
			var r: float = s[1]
			if (s[0] as Vector2).distance_squared_to(u.position) <= r * r:
				u.visible = true
				break
		if u.visible:
			u.seen = true
			u.last_seen = u.position


func unit_by_id(id: int) -> Unit:
	for u in units:
		if u.id == id:
			return u
	return null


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
				var d := o.capital_position.distance_to(capital)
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
		var counts := {}
		for i in picks.size():
			var kind: String = kinds[i]
			counts[kind] = counts.get(kind, 0) + 1
			var unit_name := "%s %s" % [ORDINALS[counts[kind] - 1], types.kinds[kind].short]
			# Stand a little back from the border; artillery further back.
			var at := _towards(picks[i], capital, 90.0 if kind == "artillery" else 45.0)
			_add(rng, kind, c.id, unit_name, at)
	for u in units:
		u.facing = 1 if u.position.x < _politics.countries[u.side].capital_position.x else -1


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


static func _towards(from: Vector2, to: Vector2, km: float) -> Vector2:
	var d := from.distance_to(to)
	if d < 0.001:
		return from
	return from + (to - from) / d * km


# ---------------------------------------------------------------- route costs

## The cost table for a unit's routes: for each movement cell, game hours
## per km for this kind of unit, or INF where it may not go (the sea, and
## other countries' land unless at war with them). Made once per kind and
## country and kept until borders or wars change.
func _cost_table(u: Unit) -> PackedFloat32Array:
	var key := "%s:%d" % [u.kind, u.side]
	if _cost_tables.has(key):
		return _cost_tables[key]
	var cost := PackedFloat32Array()
	cost.resize(MovementGrid.COUNT)
	for c in MovementGrid.COUNT:
		var holder := grid.owner[c]
		if not grid.land[c] or (holder != u.side and not _politics.at_war(u.side, holder)):
			cost[c] = INF
		else:
			cost[c] = 1.0 / speed_kmh_at(u, MovementGrid.centre(c))
	_cost_tables[key] = cost
	return cost


## A hex changed hands. Many can change in one step, so the work is done
## once, the next time a route is needed.
func _borders_changed() -> void:
	_borders_dirty = true


func _refresh_borders() -> void:
	if not _borders_dirty:
		return
	_borders_dirty = false
	grid.update_owners(_politics)
	_cost_tables.clear()
	pathfinder.clear_cache()
