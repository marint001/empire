## Automated checks for units, roads and route finding:
##   Godot_console.exe --headless --path . --script res://tests/test_units.gd
extends SceneTree

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	var started := Time.get_ticks_msec()
	army.setup(world, politics)
	print("      army and roads set up in %.2f s" % ((Time.get_ticks_msec() - started) / 1000.0))

	# --- units
	for c in politics.country_list():
		var mine := army.units.filter(func(u: Unit) -> bool: return u.side == c.id)
		var field := mine.filter(func(u: Unit) -> bool: return u.mobile)
		_check(field.size() == (3 if c.island else 6), "%s has %d field units" % [c.name, field.size()])
		_check(mine.any(func(u: Unit) -> bool: return u.kind == "fort"), "%s has a fort" % c.name)
		_check(mine.any(func(u: Unit) -> bool: return u.kind == "balloon"), "%s has an observation balloon" % c.name)
	var off_land := army.units.filter(func(u: Unit) -> bool:
			return politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) != u.side)
	_check(off_land.is_empty(), "every unit starts on its own country's land (%d do not)" % off_land.size())

	# --- roads and railways
	var rails := roads_of(army, true)
	var roads := roads_of(army, false)
	print("      %d railways, %d roads" % [rails, roads])
	# Every town on its capital's land mass has a railway, or (when its own
	# country's land does not connect them, as for a pocket of land) a port.
	var cut_off := []
	for city in politics.cities:
		var capital: Country = politics.countries[city.owner]
		if city.is_capital or politics.island_of(city.hex) != politics.island_of(capital.capital_hex):
			continue
		var cell := MovementGrid.cell_at(city.position)
		if army.grid.way[cell] != MovementGrid.Way.RAIL and not army.sea_lanes.is_port(cell):
			cut_off.append(city.name)
	_check(cut_off.is_empty(), "every town on its capital's land has a railway or a port %s" % str(cut_off))

	# --- ports and shipping
	print("      %d ports, %d sea lanes" % [army.sea_lanes.ports.size(), army.sea_lanes.lanes.size()])
	var island_towns := politics.cities.filter(func(city: City) -> bool:
			return politics.island_of(city.hex) != politics.island_of(politics.countries[city.owner].capital_hex))
	_check(not island_towns.is_empty(), "some towns are on islands (%d)" % island_towns.size())
	var unreachable := 0
	for city: City in island_towns:
		var trooper: Unit = null
		for u in army.units:
			if u.side == city.owner and u.kind == "infantry":
				trooper = u
				break
		var cells: Array = Pathfinder.find(MovementGrid.cell_at(trooper.position), MovementGrid.cell_at(city.position),
				army._cost_table(trooper), army._network, army._links_for(city.owner))
		if (cells[0] as PackedInt32Array).is_empty():
			unreachable += 1
			print("      no route to %s" % city.name)
	_check(unreachable == 0, "troops can reach every island town by ship (%d cannot)" % unreachable)
	_check(roads >= 10, "roads lead to forts, balloons and across borders")

	# --- routes
	var valdoria := politics.countries[1]
	var inf: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.kind == "infantry")[0]
	var far_town := valdoria.cities[valdoria.cities.size() - 1].position
	started = Time.get_ticks_msec()
	var route: Array = Pathfinder.find(MovementGrid.cell_at(inf.position), MovementGrid.cell_at(far_town),
			army._cost_table(inf), army.grid.way)
	var ms := Time.get_ticks_msec() - started
	var cells: PackedInt32Array = route[0]
	print("      route of %d cells, %.1f hours, found in %d ms" % [cells.size(), route[1], ms])
	_check(not cells.is_empty(), "an infantry division finds a route to a far town")
	# (The first and last cells may be border or coast cells.)
	_check(Array(cells.slice(1, -1)).all(func(c: int) -> bool: return army.grid.owner[c] == 1),
			"the route stays inside Valdoria (at peace)")
	_check(ms < 200, "route found quickly (%d ms)" % ms)

	# Many routes at once on worker threads, like an AI turn.
	started = Time.get_ticks_msec()
	var field := army.units.filter(func(u: Unit) -> bool: return u.mobile)
	for u: Unit in field:
		var home := politics.countries[u.side].capital_position
		army.order_move(u, home)
	army.pathfinder.wait_all()
	army.collect_routes()
	ms = Time.get_ticks_msec() - started
	# Units on another island than their capital cannot get home without ships.
	var same_land := field.filter(func(u: Unit) -> bool:
			return politics._island[HexGrid.hex_at(u.position.x, u.position.y)] \
					== politics._island[politics.countries[u.side].capital_hex])
	var moving := same_land.filter(func(u: Unit) -> bool: return not u.path.is_empty())
	print("      %d routes on worker threads in %d ms" % [field.size(), ms])
	_check(moving.size() == same_land.size(), "every field unit on the capital's land got a route home (%d of %d)" % [moving.size(), same_land.size()])

	# The unit actually travels and arrives.
	var hours := inf.route_hours
	var steps := 0
	while not inf.path.is_empty() and steps < 2000000:
		army.step(GameClock.STEP_SECONDS)
		steps += 1
	var game_hours := steps * GameClock.STEP_SECONDS * GameClock.MINUTES_PER_SIM_SECOND / 60.0
	print("      the march took %.1f game hours (estimate %.1f)" % [game_hours, hours])
	_check(inf.position.distance_to(valdoria.capital_position) < 1.0, "the unit arrives at the capital")
	_check(absf(game_hours - hours) < hours * 0.1 + 0.5, "the travel time estimate is right")

	# A voyage: march to a port, sail, and land on an island town.
	var island_town: City = null
	for city in politics.cities:
		if city.owner == 1 and politics.island_of(city.hex) != politics.island_of(valdoria.capital_hex):
			island_town = city
	_check(island_town != null, "Valdoria has a town on an island")
	_check(army.order_move(inf, island_town.position) == "", "a unit can be ordered to %s" % island_town.name)
	army.pathfinder.wait_all()
	army.collect_routes()
	_check(inf.path_sea.has(1), "the route to %s includes a sea crossing" % island_town.name)
	var voyage_estimate := inf.route_hours
	var sailed := false
	steps = 0
	while not inf.path.is_empty() and steps < 2000000:
		army.step(GameClock.STEP_SECONDS)
		sailed = sailed or inf.at_sea()
		steps += 1
	game_hours = steps * GameClock.STEP_SECONDS * GameClock.MINUTES_PER_SIM_SECOND / 60.0
	print("      the voyage took %.1f game hours (estimate %.1f)" % [game_hours, voyage_estimate])
	_check(sailed and inf.position.distance_to(island_town.position) < 1.0, "the unit sails and lands at %s" % island_town.name)
	_check(absf(game_hours - voyage_estimate) < voyage_estimate * 0.1 + 0.5, "the voyage time estimate is right")

	# Around the world: a ship crossing the join goes the short way, without a jump.
	var across: Array = MovementGrid.spread({MovementGrid.cell_at(Vector2(5000, 1300)): 0.0}, _sea_cost(army), 0, 0)
	var other_side := MovementGrid.cell_at(Vector2(120, 1300))
	_check(across[0][other_side] < 300.0, "a sea route over the join is short (%.0f km)" % across[0][other_side])
	var sailor := army.types.make("infantry", 1, "Sailor", Vector2(5060, 1300))
	sailor.path = PackedVector2Array([Vector2(60, 1300)])
	sailor.path_sea = PackedByteArray([1])
	var biggest_jump := 0.0
	var ticks := 0
	while not sailor.path.is_empty() and ticks < 10000:
		var was := sailor.position
		army._move(sailor, 0.1)
		biggest_jump = maxf(biggest_jump, Globe.distance(was, sailor.position))
		ticks += 1
	_check(sailor.position.distance_to(Vector2(60, 1300)) < 1.0 and biggest_jump < 1.0,
			"a ship sails over the join (%d ticks)" % ticks)

	# A search must not change the cost table it shares with other searches.
	var shared := _sea_cost(army)
	var inland := MovementGrid.cell_at(valdoria.capital_position)
	Pathfinder.find(MovementGrid.cell_at(Vector2(300, 900)), inland, shared, army.grid.way)
	_check(shared[inland] == INF, "route searches leave the shared cost table alone")

	# At peace, foreign land is out of bounds.
	var why := army.order_move(inf, politics.countries[2].capital_position)
	_check(why != "", "cannot march into another country at peace: %s" % why)
	_check(army.order_move(inf, Vector2(10, 10)) != "", "cannot march into the sea")

	# Sight: the player sees their own surroundings, not a far country.
	army.player = 1
	_check(army.can_see(1, valdoria.capital_position), "Valdoria sees its capital")
	_check(not army.can_see(1, politics.countries[8].capital_position), "Valdoria cannot see the Lumaran capital")

	# Captured land: the quick update of the route tables gives the same answer
	# as working them out from scratch.
	army._cost_table(inf)
	politics.set_war(1, 2, true)
	army.wars_changed()
	army._cost_table(inf)
	for h in HexGrid.COUNT:
		if politics.owner[h] == 2 and HexGrid.row_of(h) % 40 < 20:
			politics.set_owner(h, 1)
	army._refresh_borders()
	var quick := army._cost_table(inf)
	var quick_owners := army.grid.owner.duplicate()
	army._all_borders_changed()
	_check(quick == army._cost_table(inf) and quick_owners == army.grid.owner,
			"updating only the captured cells matches a full update")
	politics.set_war(1, 2, false)
	army.wars_changed()

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _sea_cost(army: Army) -> PackedFloat32Array:
	var cost := PackedFloat32Array()
	cost.resize(MovementGrid.COUNT)
	for c in MovementGrid.COUNT:
		cost[c] = INF if army.grid.land[c] else 1.0
	return cost


func roads_of(army: Army, rail: bool) -> int:
	return army.roads.lines.filter(func(l: Dictionary) -> bool: return l.rail == rail).size()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
