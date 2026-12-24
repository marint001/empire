## Tests for people, villages, towns and work. Run with:
##   godot --headless --path . --script res://tests/test_population.gd
extends SceneTree

var _failed := 0
var politics := PoliticalMap.new()
var army := Army.new()
var economy := Economy.new()
var people: Population


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	economy.setup(world, politics, army)
	var works := RoadWorks.new()
	works.setup(politics, army, economy)
	people = economy.people
	var said := []
	economy.message.connect(func(text: String, _tone: String) -> void: said.append(text))

	# --- the start
	var start_cities := politics.cities.size()
	var villages := people.places.filter(func(p: Population.Place) -> bool: return p.city == null)
	print("      %d cities, %d settlements beside buildings and harbours" % [start_cities, villages.size()])
	_check(villages.size() > 15, "settlements stand beside buildings away from the cities")
	_check(villages.all(func(p: Population.Place) -> bool: return p.villagers < 20000.0 and p.villagers > 100.0),
			"none of them is a town yet")
	_check(villages.all(func(p: Population.Place) -> bool: return politics.owner[p.hex] > 0), "all on somebody's land")
	var valley := _average(world, WorldMap.Terrain.PLAINS)
	var peaks := _average(world, WorldMap.Terrain.MOUNTAINS)
	print("      people per hex: plains %.0f, mountains %.0f" % [valley, peaks])
	_check(valley > peaks * 3.0, "more people live on the plains than in the mountains")
	var names := {}
	for p in people.places:
		names[p.name] = true
	_check(names.size() == people.places.size(), "every place has its own name")
	_check(politics.city_at(villages[0].hex) == null and not economy.can_build("farm", villages[0].hex, politics.owner[villages[0].hex]),
			"nothing can be built on top of a village")

	# --- moving house does not make people
	var before := people.total(1)
	var came := people._gather(villages.filter(func(p: Population.Place) -> bool: return politics.owner[p.hex] == 1)[0], 45.0, 5000.0) / 1.0e6
	_check(came > 0.001 and absf(before - people.total(1) - came) < 0.0002, "newcomers leave the countryside")
	people._recount()
	_check(absf(before - people.total(1) - came) < 0.0002, "and the running count agrees with a full count")

	# --- ten years of peace
	var totals := {}
	for c in politics.country_list():
		totals[c.id] = people.total(c.id)
	var started := Time.get_ticks_msec()
	var treasury: float = economy.of(1).treasury
	for year in 10:
		for h in 365 * 24:
			people.hour_passed()
		var towns := politics.cities.size() - start_cities
		var cities := people.places.filter(func(p: Population.Place) -> bool: return not p.old and p.people() >= 100000.0).size()
		print("      after %2d years: %d new towns (%d of them cities), Valdoria %.2fM" % [year + 1, towns, cities, people.total(1)])
		if year == 0:
			_check(towns <= 16, "one or two per country in the first year")
		if year == 2:
			_check(towns >= 5, "several within three years")
	print("      ten years of people in %d ms" % (Time.get_ticks_msec() - started))
	for c in politics.country_list():
		var share: float = people.total(c.id) / totals[c.id]
		_check(share > 1.15 and share < 1.3, "%s grew %.0f%% in ten years" % [c.name, (share - 1.0) * 100.0])
	_check(said.any(func(t: String) -> bool: return "grown into a town" in t), "the player hears about new towns: %s" % str(said.slice(0, 2)))
	var new_towns := politics.cities.filter(func(city: City) -> bool: return city.founded)
	_check(new_towns.all(func(city: City) -> bool: return people.place_of(city).city == city), "every new town belongs to its place")
	_check(is_equal_approx(economy.of(1).treasury, treasury), "their first roads cost the state nothing")
	var linked := 0
	for i in 24 * 300:
		works.step(RoadWorks.HOUR)
	for city: City in new_towns:
		if army.roads.has_way(MovementGrid.cell_at(city.position)):
			linked += 1
	print("      %d of %d new towns have a road or railway" % [linked, new_towns.size()])
	_check(linked >= new_towns.size() * 0.8, "new towns build themselves a road")
	var town: City = new_towns[0]
	_check(army.can_see(town.owner, town.position + Vector2(10, 0)), "a new town sees the land around it")
	_check(economy.can_build("power", _free_hex_near(town), town.owner), "and factories may be built near it")

	# --- a town without work shrinks to a village again
	var p := people.place_of(town)
	p.facilities.clear()
	p.city.population = 0.0141
	p.harbour = false
	for i in 150:
		people._visit(p, 10.0)
	_check(p.city == null and town not in politics.cities, "a town without work becomes a village again")

	# --- capture moves the people too
	var ours := people.total(1)
	var theirs := people.total(2)
	var village: Population.Place = null
	for q in people.places:
		if q.city == null and politics.owner[q.hex] == 2:
			village = q
	if village != null:
		var moved := (village.people() + people.countryside[village.hex]) / 1.0e6
		politics.set_owner(village.hex, 1)
		_check(absf(people.total(1) - ours - moved) < 0.0001 and absf(theirs - people.total(2) - moved) < 0.0001,
				"captured people count for the winner")

	# --- policies: health, hunger, schooling, soldiers
	var normal := people.growth_rate(1)
	economy.set_rate(1, "health", 0.04)
	_check(people.growth_rate(1) > normal + 0.008, "health care makes the population grow faster (%.1f%% instead of %.1f%%)" % [
			people.growth_rate(1) * 100.0, normal * 100.0])
	economy.of(1).shortage = {"agri": 0.8}
	_check(people.growth_rate(1) < 0.0, "in a famine it shrinks")
	economy.of(1).shortage = {}
	economy.set_rate(1, "edu", 0.05)
	for i in 24 * 365 * 5:
		var e := economy.of(1)
		e.skill += (economy.skill_target(1) - e.skill) * 0.08 / 365.0 / 24.0
	print("      five years of 5%% on schools: skill 40 -> %.0f, output ×%.2f" % [economy.of(1).skill, economy.skill_factor(1)])
	_check(economy.skill_factor(1) > 1.05, "schooling raises output over the years")
	economy._tick(1)
	var e1 := economy.of(1)
	print("      Valdoria: %.2fM workers, %.0f thousand soldiers, %.2fM industrial jobs for %.2fM workers" % [
			e1.workforce, e1.under_arms * 1000.0, e1.industry_jobs, e1.industry_workers])
	_check(e1.under_arms > 0.03 and e1.under_arms < 0.1, "the army takes men from the workforce")
	_check(e1.staffing == 1.0, "there are enough workers for the buildings")
	var kept := e1.produced.duplicate()
	for i in 200:
		var f := Facility.new()
		f.kind = "indf"
		f.owner = 1
		f.done = false
		economy.facilities.append(f)
	economy._tick(1)
	economy._tick(1)
	_check(e1.staffing < 0.7 and e1.produced.agri < kept.agri * 0.8, "with far too many buildings they lack workers")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _average(world: WorldMap, terrain: WorldMap.Terrain) -> float:
	var sum := 0.0
	var n := 0
	for h in range(0, HexGrid.COUNT, 7):
		var at := HexGrid.center(h)
		if politics.owner[h] > 0 and world.terrain_at(at.x, at.y) == terrain:
			sum += people.countryside[h]
			n += 1
	return sum / maxi(n, 1)


func _free_hex_near(city: City) -> int:
	for h in Population._hexes_around(city.position, 60.0):
		if politics.owner[h] == city.owner and economy.is_free(h):
			return h
	return -1


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
