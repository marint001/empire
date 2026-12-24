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
	_check(rails >= 15, "railways link the capitals to their towns")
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

	# At peace, foreign land is out of bounds.
	var why := army.order_move(inf, politics.countries[2].capital_position)
	_check(why != "", "cannot march into another country at peace: %s" % why)
	_check(army.order_move(inf, Vector2(10, 10)) != "", "cannot march into the sea")

	# Sight: the player sees their own surroundings, not a far country.
	army.player = 1
	_check(army.can_see(1, valdoria.capital_position), "Valdoria sees its capital")
	_check(not army.can_see(1, politics.countries[8].capital_position), "Valdoria cannot see the Lumaran capital")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func roads_of(army: Army, rail: bool) -> int:
	return army.roads.lines.filter(func(l: Dictionary) -> bool: return l.rail == rail).size()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
