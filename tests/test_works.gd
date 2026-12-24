## Tests for building roads and railways. Run with:
##   godot --headless --path . --script res://tests/test_works.gd
extends SceneTree

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	army.player = 1
	var economy := Economy.new()
	economy.setup(world, politics, army)
	var works := RoadWorks.new()
	works.setup(politics, army, economy)
	var said := []
	works.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	var roads := army.roads
	var e := economy.of(1)
	var capital: Vector2 = politics.countries[1].capital_position

	# Plan a railway from the capital to a division on the border.
	var inf: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.kind == "infantry")[-1]
	var end := MovementGrid.centre(MovementGrid.cell_at(inf.position))
	var land := works.land_for(1, true)
	var started := Time.get_ticks_msec()
	var line := works.plan(1, capital, end, true, land)
	print("      planned in %d ms: %d km (%d new), %s, %d days %s" % [Time.get_ticks_msec() - started, line.km,
			line.new_km, CountryEconomy.money(line.cost), line.days, line.error])
	_check(line.error == "" and line.new_km > 50.0, "a railway can be planned to the border")
	_check(line.cost > line.new_km * 0.6 * 0.99 and line.days > line.new_km / 5.0 * 0.99, "its price and time follow its length")
	_check(works.plan(1, capital, politics.countries[2].capital_position, true, land).error != "",
			"no line into another country")
	var town: Vector2 = politics.countries[1].cities[1].position
	_check(works.plan(1, capital, town, true, land).error != "", "no second railway where there is one")
	var lost := politics.cities.filter(func(c: City) -> bool:
			return not works._holds(c.owner, MovementGrid.cell_at(c.position)))
	_check(lost.is_empty(), "every town, by the sea too, counts as its country's land (%d do not)" % lost.size())
	_check(works.snap(capital + Vector2(8, 5), 1) == capital, "a click near a town means the town")

	# Not without money.
	var full := e.treasury
	e.treasury = 1.0
	_check(works.start(1, capital, end, true) != "", "no money, no railway")
	e.treasury = full

	# How long the journey takes before and after.
	var costs := army._cost_table(inf)
	var a := MovementGrid.cell_at(capital)
	var b := MovementGrid.cell_at(end)
	var before: float = Pathfinder.find(a, b, costs)[1]
	_check(works.start(1, capital, end, true) == "", "the work begins")
	_check(is_equal_approx(e.treasury, full - line.cost), "it is paid for")
	var project: RoadWorks.Project = works.projects[0]
	var links_before := roads.links.size()
	var foreign := {}  # lines the computer countries begin
	var hours := 0
	var halfway := false
	while works.projects.has(project) and hours < 24 * 400:
		works.step(RoadWorks.HOUR)
		_note_foreign(works, foreign)
		hours += 1
		if not halfway and project.share() > 0.5:
			halfway = roads.links.size() > links_before
	print("      built in %.1f days (planned %.1f)" % [hours / 24.0, line.days])
	_check(halfway, "finished stretches can be used while the rest is being built")
	# (Spending on infrastructure makes the work a little faster or slower.)
	_check(absf(hours / 24.0 - line.days) < line.days * 0.2 + 1.0, "it takes about the planned time")
	var tables := army._cost_table(inf)
	var after: float = Pathfinder.find(a, b, tables)[1]
	print("      the journey took %.1f hours, now %.1f" % [before, after])
	_check(after < before * 0.7, "troops travel much faster by the new railway")
	_check(said.any(func(t: String) -> bool: return "finished" in t), "the player is told (%s)" % said[-1])

	# A better kind upgrades the line and makes it faster.
	works.rail_tech[1] = 2
	var upgrade := works.plan(1, capital, end, true, works.land_for(1, true))
	_check(upgrade.error == "" and upgrade.cost < upgrade.km * 0.9 * 4.0, "with research, the line can be upgraded")
	works.rail_tech[1] = 1

	# A road beside the railway, then the enemy takes the land.
	_check(works.start(1, capital, end, false) == "", "a road can be built too")
	project = works.projects[-1]
	var money := e.treasury
	for cell in project.cells:
		var p := MovementGrid.centre(cell)
		if cell != project.cells[0]:
			politics.set_owner(HexGrid.hex_at(p.x, p.y), 2)
	works.step(RoadWorks.HOUR)
	_check(not works.projects.has(project) and e.treasury > money, "work stops when the land is lost, and money is saved")

	# Two years: the computer countries improve their railways, within reason.
	links_before = roads.links.size()
	started = Time.get_ticks_msec()
	var worst := 0
	for h in 24 * 730:
		var t := Time.get_ticks_msec()
		works.step(RoadWorks.HOUR)
		_note_foreign(works, foreign)
		worst = maxi(worst, Time.get_ticks_msec() - t)
	print("      two years of works in %d ms (worst hour %d ms): %d lines, %d new links" % [
			Time.get_ticks_msec() - started, worst, foreign.size(), roads.links.size() - links_before])
	_check(foreign.size() >= 2, "computer countries build railways: %s" % ", ".join(PackedStringArray(foreign.values())))
	_check(foreign.size() < 40, "but not too many")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _note_foreign(works: RoadWorks, foreign: Dictionary) -> void:
	for p in works.projects:
		if p.side != 1:
			foreign[p] = p.name


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
