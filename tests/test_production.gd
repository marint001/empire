## Tests for training new units: the queue, what a unit costs, capture, and
## how the computer countries use it. Run with:
##   godot --headless --path . --script res://tests/test_production.gd
extends SceneTree

const DAY := 24

var _failed := 0
var politics := PoliticalMap.new()
var army := Army.new()
var economy := Economy.new()
var production: Production


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	economy.setup(world, politics, army)
	production = economy.production
	var said: Array[String] = []
	production.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	var e := economy.of(1)

	# --- the start
	for c in politics.country_list():
		_check(production.places(c.id, "land").size() == 1, "%s starts with an army base" % c.name)
	var base := production.places(1, "land")[0]
	_check(production.unit_kinds("land") == (["infantry", "cavalry", "artillery"] as Array[String]),
			"infantry, cavalry and artillery can be trained: %s" % [production.unit_kinds("land")])

	# --- one unit
	e.treasury = 5000.0
	e.stock.mil = 500.0
	var infantry: Dictionary = army.types.kinds.infantry
	var men := economy.people.under_arms(1)
	var units := army.units.size()
	_check(production.order(base, "infantry") == "", "the base takes an order for infantry")
	_check(base.paid and is_equal_approx(e.treasury, 5000.0 - float(infantry.cost)), "the money is taken when training starts")
	_check(is_equal_approx(e.stock.mil, 500.0 - float(infantry.goods)), "so are the military goods")
	_check(is_equal_approx(economy.people.under_arms(1) - men, 0.015), "and 15,000 men are called up")
	_check(production.order(base, "cavalry") == "" and base.queue.size() == 2, "a second unit waits in the queue")
	_check(is_equal_approx(e.treasury, 5000.0 - float(infantry.cost)), "nothing is paid for a unit that waits")
	_run_days(1, int(infantry.days) - 1)
	_check(army.units.size() == units, "the unit is not ready a day early")
	_run_days(1, 1)
	_check(army.units.size() == units + 1, "it is ready after %d days" % infantry.days)
	var u: Unit = army.units[-1]
	_check(u.kind == "infantry" and u.side == 1 and Globe.distance(u.position, base.position) < 15.0,
			"the new unit stands at the base: %s" % u.name)
	_check(army.units.filter(func(v: Unit) -> bool: return v.side == 1 and v.name == u.name).size() == 1, "its name is its own")
	_check(army.order_move(u, politics.countries[1].capital_position) == "", "it takes orders")
	_check(said.any(func(t: String) -> bool: return u.name in t), "the player is told")
	_check(base.paid and base.queue == (["cavalry"] as Array[String]), "the next unit starts by itself")

	# --- cancelling
	var cavalry: Dictionary = army.types.kinds.cavalry
	_run_days(1, int(cavalry.days) / 2)
	var before := e.treasury
	production.cancel(base, 0)
	_check(absf(e.treasury - before - float(cavalry.cost) / 2.0) < 1.0, "cancelling half-way gives half the money back")
	_check(base.queue.is_empty() and not base.paid, "and empties the queue")
	_check(is_equal_approx(production.men_in_training(1), 0.0), "and sends the men home")

	# --- waiting
	e.treasury = 50.0
	production.order(base, "artillery")
	_check(not base.paid and "money" in production.waiting_for(base), "without money the queue waits")
	said.clear()
	_run_days(1, 3)
	_check(said.size() == 1, "the player hears that once: %s" % [said])
	e.treasury = 5000.0
	e.stock.mil = 0.0
	_check("military goods" in production.waiting_for(base), "without military goods as well")
	e.stock.mil = 500.0
	_run_days(1, 1)
	_check(base.paid, "it goes on when the goods are there")
	var most: float = economy.people.data.most_soldiers
	production.cancel(base, 0)
	economy.people.data.most_soldiers = 0.0
	production.order(base, "infantry")
	_check("men" in production.waiting_for(base), "a country cannot make everyone a soldier")
	economy.people.data.most_soldiers = most

	# --- what is refused
	while base.queue.size() < Production.MAX_QUEUE:
		production.order(base, "infantry")
	_check(production.order(base, "infantry") != "", "a full queue takes no more")
	var farm: Facility = economy.facilities.filter(func(f: Facility) -> bool: return f.owner == 1 and f.kind == "farm")[0]
	_check(production.order(farm, "infantry") != "", "a farm trains nobody")
	_check(production.order(base, "fort") != "", "a fort cannot be trained")

	# --- the buildings
	_check(economy.build(1, "airfield", base.hex + 1).contains("research"), "airfields need research")
	_check(economy.build(1, "shipyard", base.hex + 1).contains("research"), "shipyards too")
	economy.kinds.shipyard.erase("needs_research")
	var coast := economy.buildable_hexes("shipyard", 1)
	_check(not coast.is_empty(), "once researched, a shipyard has room on the coast (%d hexes)" % coast.size())
	_check(Array(coast).all(func(h: int) -> bool: return _by_the_sea(world, h)), "and only there")
	economy.kinds.shipyard.needs_research = true
	var spots := economy.buildable_hexes("armybase", 1)
	_check(not spots.is_empty() and economy.build(1, "armybase", spots[0]) == "", "a second army base can be built")
	var second := production.places(1, "land")[1]
	_check(production.order(second, "infantry") != "", "it trains nobody before it is finished")

	# --- capture
	_check(not base.queue.is_empty(), "the base is busy")
	politics.set_owner(base.hex, 3)
	_check(base.owner == 3 and base.queue.is_empty() and not base.paid, "a captured base loses its queue and changes hands")

	# --- computer countries
	var side := 2
	var e2 := economy.of(side)
	var full := _field_units(side)
	for v in army.units.filter(func(v: Unit) -> bool: return v.side == side and v.mobile).slice(0, 2):
		v.alive = false
	army.remove_dead()
	_check(_field_units(side) == full - 2, "a computer country lost two units")
	for day in 130:
		e2.treasury = maxf(e2.treasury, 2000.0)
		e2.stock.mil = maxf(e2.stock.mil, 200.0)
		_days(1)
	_check(_field_units(side) == full, "it has trained two new ones (%d of %d)" % [_field_units(side), full])
	var peace: Dictionary = production.wanted(side)
	politics.set_war(side, 3, true)
	var war: Dictionary = production.wanted(side)
	_check(war.infantry > peace.infantry, "in a war it wants more infantry (%d instead of %d)" % [war.infantry, peace.infantry])
	politics.set_owner(production.places(side, "land")[0].hex, 3)
	_check(production.places(side, "land").is_empty(), "it loses its army base")
	for day in 10:
		e2.treasury = maxf(e2.treasury, 2000.0)
		_days(1)
	_check(production.places(side, "land").size() == 1, "and builds a new one")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


## Only the training of one country, without the rest of the economy.
func _run_days(side: int, days: int) -> void:
	for h in days * DAY:
		production.hour_passed(side)


## The whole economy.
func _days(days: int) -> void:
	for h in days * DAY:
		economy.step(Economy.HOUR)


func _field_units(side: int) -> int:
	return army.units.filter(func(u: Unit) -> bool: return u.side == side and u.mobile and u.alive).size()


func _by_the_sea(world: WorldMap, h: int) -> bool:
	for direction in 6:
		var n := HexGrid.neighbour(h, direction)
		if n >= 0 and not world.hex_land[n]:
			return true
	return false


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
