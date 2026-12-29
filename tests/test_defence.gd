## Tests for step 10a: anti-aircraft guns and air-defence sites, forts that can
## be built, ports that free trapped troops, and the dots that say how strong a
## unit is. Run with:
##   godot --headless --path . --script res://tests/test_defence.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")
const ME := 1

var _failed := 0
var _game: Game
var politics: PoliticalMap
var army: Army
var economy: Economy
var combat: Combat


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	_game = Game.new(world)
	politics = _game.parts.politics
	army = _game.parts.army
	economy = _game.parts.economy
	combat = _game.parts.combat
	_test_data()
	_test_site()
	_test_fire()
	_test_fort()
	_test_port()
	_test_rating()
	_test_computer()
	_test_save(world)
	_game.finish()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _models() -> Array:
	return economy.production.unit_kinds("land").filter(func(k: String) -> bool: return economy.production.line_of(k) == "airdef")


func _test_data() -> void:
	var kinds := _models()
	_check(kinds.size() == 6, "six models of air defence, from guns to missiles")
	var rating := Rating.new(army)
	var before := 0.0
	for kind: String in kinds:
		var u := army.types.make(kind, ME, "test", Vector2.ZERO)
		_check(economy.research.needed_for("unit", kind) != "" and rating.power(u) > before and not u.fights(),
				"%s comes from research, is better than the one before, and fires at aircraft only" % u.kind)
		before = rating.power(u)


func _test_site() -> void:
	var town := politics.capital_of(ME)
	var h := economy.hex_near(ME, "aa_site", town.position)
	_check(h >= 0 and Globe.distance(HexGrid.center(h), town.position) < 25.0, "there is room beside the capital")
	_check(economy.build(ME, "aa_site", h) != "", "an air-defence site needs research first")
	for id in ["machine_tools", "quick_firing", "def_2"]:
		economy.research.learn(ME, id)
	var e := economy.of(ME)
	e.treasury = 1000.0
	_check(economy.build(ME, "aa_site", h) == "" and is_equal_approx(e.treasury, 1000.0 - economy.price_of(ME, "aa_site"))
			and economy.price_of(ME, "aa_site") > 80.0, "it is being built, and costs its guns too: %s" % CountryEconomy.money(economy.price_of(ME, "aa_site")))
	var count := army.units.size()
	for i in 24 * 23:  # a little slower than 20 days: roads are poor
		economy._tick(ME)
	var site := army.units[army.units.size() - 1]
	_check(army.units.size() == count + 1 and site.kind == "aa_gun" and not site.mobile and site.fixed, "after about 20 days it stands: %s" % site.name)
	_check(economy.facility_at(h) == null and not economy.is_free(h), "it has taken the place of the building")
	_check(site.range_air_km > Globe.distance(site.position, town.position), "it covers the town")
	_check(army.order_move(site, town.position) != "", "it cannot march")
	_check("aa_gun" in economy.production.models(ME, "land"), "army bases can train the guns as a regiment")


## Bombers of each time against air defence of the same time.
func _test_fire() -> void:
	var foe: int = politics.neighbours[ME][0]
	politics.set_war(ME, foe, true)
	army.wars_changed()
	var rounds := {"aa_gun": "bomber_biplane", "aa_radar": "bomber_prop", "sam_first": "bomber_jet",
			"sam_mobile": "bomber_strategic", "sam_patriot": "bomber_swing", "sam_layered": "bomber_stealth"}
	for kind: String in rounds:
		var at := politics.capital_of(ME).position
		var site := army.add_fixed(kind, ME, "test site", at)
		var lost := 0.0
		for i in 20:
			var plane := army.types.make(rounds[kind], foe, "test bombers", at + Vector2(400, 0))
			site.ammo = 100.0
			plane.flying = true
			# There and back, straight over the site.
			for way: Array in [[400.0, 0.0], [0.0, 400.0]]:
				var x: float = way[0]
				while x != way[1]:
					plane.previous_position = at + Vector2(x, 0)
					x = move_toward(x, way[1], plane.speed_kmh * Army.TICK / 12.0)
					plane.position = at + Vector2(x, 0)
					army.field.set_in_air([plane])
					army.air._air_defence()
			lost += (100.0 - plane.strength) / 20.0
		_check(lost > 12.0 and lost < 28.0, "%s takes %d%% off %s in one raid" % [kind, lost, rounds[kind]])
		site.alive = false
		combat._deaths = false
	army.remove_dead()
	var inside := army.field.km_inside(Vector2(1000, 1000), Vector2(1100, 1000), Vector2(1050, 1000), 10.0)
	_check(is_equal_approx(inside, 20.0), "a fast aircraft is fired at for as long as it is inside")
	_check(army.field.km_inside(Vector2(1000, 1000), Vector2(1100, 1000), Vector2(1050, 1015), 10.0) == 0.0, "and not when it passes by")
	politics.set_war(ME, foe, false)
	army.wars_changed()
	var friend := army.types.make("bomber_biplane", foe, "visitor", army.units[0].position)
	friend.previous_position = friend.position + Vector2(5, 0)
	army.field.set_in_air([friend])
	army.air._air_defence()
	_check(friend.strength == 100.0, "in peace nobody fires")


func _test_fort() -> void:
	var town: City = politics.countries[ME].cities[1]
	economy.of(ME).treasury = 1000.0
	var h := economy.hex_near(ME, "fort", town.position)
	_check(economy.build(ME, "fort", h) == "", "a fort can be built without research")
	for i in 24 * 50:
		economy._tick(ME)
	var forts := army.units.filter(func(u: Unit) -> bool: return u.kind == "fort" and u.side == ME)
	_check(forts.size() == 2 and forts[1].fights() and not forts[1].mobile, "it stands after about 45 days: %s" % forts[1].name)
	var gone: Unit = forts[1]
	gone.alive = false
	army.remove_dead()
	_check(economy.is_free(h), "when it is destroyed, its place is free again")


## Troops on an island without a town: a port gets them off.
func _test_port() -> void:
	var spot := -1
	var side := 0
	for h in HexGrid.COUNT:
		var owner: int = politics.owner[h]
		if owner <= 0 or not economy.can_build("port", h, owner) or economy._can_leave(h, owner):
			continue
		spot = h
		side = owner
		break
	_check(spot >= 0, "there is an island without a port (of %s)" % politics.countries[side].name)
	var at := HexGrid.center(spot)
	var home := politics.capital_of(side).position
	var u := army.add_unit("infantry", side, at)
	_check(not _route_there(u, home), "troops on it are trapped")
	economy.of(side).treasury = 1000.0
	economy.research.learn(side, "concrete")
	_check(economy.build(side, "port", spot) == "", "a port can be built there")
	for i in 24 * 31:
		economy._tick(side)
	army.take_new_ports(true)
	_check(economy._can_leave(spot, side), "now an army base may be built there too")
	_check(_route_there(u, home) and u.path_sea.has(1), "and the troops can sail home: %d hours" % army.hours_left(u))
	u.position = home
	u.previous_position = home
	army.halt(u)
	_check(_route_there(u, at) and u.path_sea.has(1), "and back")
	army.halt(u)


func _route_there(u: Unit, to: Vector2) -> bool:
	if army.order_move(u, to) != "":
		return false
	army.pathfinder.wait_all()
	army.collect_routes()
	return not u.path.is_empty()


func _test_rating() -> void:
	var rating := Rating.new(army)
	var foot := army.units.filter(func(u: Unit) -> bool: return u.kind == "infantry" and u.side == ME)[0] as Unit
	var horse := army.units.filter(func(u: Unit) -> bool: return u.kind == "cavalry" and u.side == ME)[0] as Unit
	var balloon := army.units.filter(func(u: Unit) -> bool: return u.kind == "balloon")[0] as Unit
	_check(rating.dots(foot) > rating.dots(horse) and rating.dots(balloon) == 0, "infantry of 1900 has %d dots, cavalry %d, a balloon none" % [rating.dots(foot), rating.dots(horse)])
	var full := rating.dots(foot)
	foot.strength = 30.0
	_check(rating.dots(foot) < full, "hurt, it has fewer: %d" % rating.dots(foot))
	foot.strength = 100.0
	_check(is_equal_approx(rating.compare([foot, foot] as Array[Unit], [foot] as Array[Unit]), 2.0), "two are twice as strong as one")
	var tank := army.add_unit("tank_modern", ME, foot.position)
	rating = Rating.new(army)
	_check(rating.dots(tank) == 4 and rating.dots(foot) == 1, "next to a tank of today, infantry of 1900 has one dot")
	tank.alive = false
	army.remove_dead()


func _test_computer() -> void:
	var side := 3
	var e := economy.of(side)
	e.treasury = 5000.0
	economy.production._guard_sky(side)
	_check(not economy.facilities.any(func(f: Facility) -> bool: return f.kind == "aa_site" and f.owner == side), "a computer country cannot build what it does not know")
	for id in ["machine_tools", "quick_firing", "def_2"]:
		economy.research.learn(side, id)
	economy.production._guard_sky(side)
	economy.production._guard_sky(side)
	var sites := economy.facilities.filter(func(f: Facility) -> bool: return f.kind == "aa_site" and f.owner == side)
	_check(sites.size() == 1 and Globe.distance(sites[0].position, politics.capital_of(side).position) < 25.0, "it guards its capital, with one site in peace")


func _test_save(world: WorldMap) -> void:
	var saver := SaveGame.new(_game.parts)
	var state := saver.pack()
	_check(saver.problems.is_empty(), "everything can be saved %s" % saver.problems)
	var other := Game.new(world)
	var loader := SaveGame.new(other.parts)
	loader.unpack(bytes_to_var(var_to_bytes(state)))
	var army2: Army = other.parts.army
	_check(army2.units.any(func(u: Unit) -> bool: return u.fixed and u.kind == "aa_gun" and not u.mobile), "a loaded site still stands still")
	_check(army2.sea_lanes.links.size() == army.sea_lanes.links.size() and army2.sea_lanes.lanes.size() == army.sea_lanes.lanes.size(),
			"the port that was built has its sea lanes again")
	_check(var_to_bytes(loader.pack()) == var_to_bytes(state), "saved and loaded, it is the same")
	other.finish()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
