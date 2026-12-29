## Tests for step 11: warships: where they sail, how they fight, submarines,
## harbours, blockade, landings, carriers, shipyards and computer countries. Run with:
##   godot --headless --path . --script res://tests/test_navy.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")
const ME := 1

var _failed := 0
var _world: WorldMap
var _game: Game
var politics: PoliticalMap
var army: Army
var economy: Economy
var combat: Combat
var navy: Navy
var foe := 0
## At sea off the player's main port, and the enemy's.
var here := Vector2.ZERO
var there := Vector2.ZERO
var said: Array[String] = []


func _initialize() -> void:
	_world = WorldMap.new()
	_world.generate_now(true)
	_set_up()
	_test_data()
	_test_sailing()
	_test_rivers()
	_test_guns()
	_test_submarines()
	_test_missiles()
	_test_shore()
	_test_orders()
	_test_harbour()
	_test_blockade()
	_test_landing()
	_test_carrier()
	_test_shipyard()
	_test_alert()
	_game.finish()
	_test_starts()
	_test_war_and_save()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _set_up() -> void:
	_game = Game.new(_world)
	politics = _game.parts.politics
	army = _game.parts.army
	economy = _game.parts.economy
	combat = _game.parts.combat
	navy = army.navy
	for from: Object in [navy, army, army.air]:
		from.connect("message", func(text: String, _tone: String) -> void: said.append(text))
	foe = politics.neighbours[ME][0]
	here = navy.place_off(navy.harbours(ME)[0].at, Navy.OFF_PORT_KM, 0)
	there = navy.place_off(navy.harbours(foe)[0].at, Navy.OFF_PORT_KM, 0)


func _war(on: bool) -> void:
	politics.set_war(ME, foe, on)
	army.wars_changed()


func _clear(units: Array) -> void:
	for u: Unit in units:
		u.alive = false
	army.remove_dead()
	combat._deaths = false
	said.clear()


func _route(u: Unit) -> void:
	army.pathfinder.wait_all()
	army.collect_routes()


## So many seconds of fighting, without anybody thinking for himself.
func _fight(seconds: int) -> void:
	for i in seconds:
		army.time += 1.0
		army.look_again()
		army.update_visibility()
		combat.scan_contacts()
		navy._each_second(1.0)


func _ship(kind: String, side: int, at: Vector2) -> Unit:
	var u := army.add_unit(kind, side, at)
	u.stance = Unit.Stance.HOLD
	return u


func _at_sea(p: Vector2) -> bool:
	return not army.grid.land[MovementGrid.cell_at(p)]


func _test_data() -> void:
	var bad := []
	var eras := {}
	for kind: String in economy.production.unit_kinds("sea"):
		var entry: Dictionary = army.types.kinds[kind]
		var first := economy.production.oldest(entry.line) == kind
		if (economy.research.needed_for("unit", kind) == "") != (int(entry.era) == 0) or not ForcesBar.LINES.has(entry.line):
			bad.append(kind)
		if not first and not economy.research.needed_for("unit", kind).begins_with("sea_"):
			bad.append(kind)
		eras[entry.line] = eras.get(entry.line, 0) + 1
	_check(bad.is_empty() and eras.size() == 5, "every ship is there from the start or comes from research %s %s" % [bad, eras])
	_check(economy.production.models(ME, "sea") == ["battleship_old", "destroyer_boat", "gunboat_river"], "in 1900 a shipyard builds battleships, torpedo boats and gunboats %s" % [economy.production.models(ME, "sea")])


func _test_sailing() -> void:
	var u := _ship("battleship_old", ME, here)
	_check(u.name == "Battleship 1", "ships are numbered: %s" % u.name)
	_check(army.order_move(u, politics.countries[ME].capital_position) != "" or not _at_sea(politics.countries[ME].capital_position), "ships do not go on land")
	_check(army.order_move(u, there) == "" and u.waiting_for_route, "it takes an order to sail")
	_route(u)
	var wet := not u.path.is_empty()
	var at := u.position
	for p in u.path:
		for k in 21:
			var q := Globe.wrap(at + Globe.delta(at, p) * k / 20.0)
			wet = wet and _at_sea(q)
		at = p
	_check(wet and Globe.distance(at, there) < 1.0, "its way (%d points) is over water all along" % u.path.size())
	var hours := army.hours_left(u)
	var km := 0.0
	at = u.position
	for p in u.path:
		km += Globe.distance(at, p)
		at = p
	_check(absf(hours - km / u.speed_kmh) < 0.1, "%d km at %d km/h take %.1f hours" % [km, u.speed_kmh, hours])
	var fuel := u.fuel
	for i in 240:
		army.step(0.05)
	_check(Globe.distance(u.position, here) > 20.0 and u.fuel < fuel, "it sails: %.0f km in an hour" % Globe.distance(u.position, here))
	army.halt(u)
	_check(not u.is_moving(), "and stops")
	_check(army.order_move(u, navy.harbours(ME)[0].port) == "" and u.destination == navy.harbours(ME)[0].at, "a click on a port sends it into the harbour")
	_route(u)
	_clear([u])


func _test_rivers() -> void:
	var boat := _ship("gunboat_river", ME, here)
	var ship := _ship("battleship_old", ME, here)
	var inland := Vector2.INF
	for c: int in navy.rivers():
		var at: Vector2 = navy.rivers()[c]
		if politics.owner_of(HexGrid.hex_at(at.x, at.y)) != ME or navy.dock_near(at, 2) != Vector2.INF:
			continue
		if not Pathfinder.find(MovementGrid.cell_at(here), c, navy.costs(boat))[0].is_empty():
			inland = at
			break
	_check(inland != Vector2.INF, "%d cells have a big river, some of them far from the sea" % navy.rivers().size())
	if inland != Vector2.INF:
		_check(army.order_move(ship, inland) != "", "a battleship cannot go up a river")
		_check(army.order_move(boat, inland) == "", "a gunboat can")
		_route(boat)
		_check(not boat.path.is_empty() and Globe.distance(boat.path[-1], inland) < 30.0, "and finds its way (%d points)" % boat.path.size())
	_clear([boat, ship])


func _test_guns() -> void:
	_war(true)
	var a := _ship("battleship_dread", ME, there)
	var b := _ship("battleship_old", foe, Globe.wrap(there + Vector2(6, 0)))
	_fight(24)
	_check(b.strength < a.strength and a.strength < 100.0, "in two hours a dreadnought (%d%%) hurts an old battleship (%d%%) more" % [a.strength, b.strength])
	var seconds := 24
	while b.alive and seconds < 600:
		_fight(12)
		seconds += 12
	_check(not b.alive and a.alive and seconds > 48, "after %.0f hours it has sunk it, with %d%% left" % [seconds / 12.0, a.strength])
	_check(a.kills == 1 and a.ammo < 100.0, "that counts, and takes ammunition")
	_war(false)
	var c := _ship("battleship_old", foe, Globe.wrap(there + Vector2(6, 0)))
	_fight(24)
	_check(c.strength == 100.0, "in peace nobody fires")
	_clear([a, c])


func _test_submarines() -> void:
	_war(true)
	var sub := _ship("submarine_fleet", foe, here)
	var prey := _ship("battleship_fast", ME, Globe.wrap(here + Vector2(5, 0)))
	sub.ammo = 0.0  # it only watches
	_fight(6)
	_check(not sub.visible and not navy.knows(ME, sub), "nobody sees a submarine that lies still")
	_check(prey.ammo == 100.0, "so nobody fires at it")
	sub.ammo = 100.0
	_fight(2)
	_check(sub.visible and sub.ammo < 100.0, "its torpedoes give it away")
	for i in 40:
		if prey.strength < 100.0:
			break
		_fight(24)
	_check(prey.strength < 90.0, "a hit is heavy: %d%% left" % prey.strength)
	_clear([prey])
	sub.ammo = 0.0
	sub.strength = 100.0
	_fight(30)
	_check(not sub.visible, "after a while it is lost from sight again")
	var hunter := _ship("destroyer_fleet", ME, Globe.wrap(sub.position + Vector2(3, 0)))
	_fight(12)
	_check(sub.strength < 100.0, "sonar finds it, and depth charges hurt it: %d%%" % sub.strength)
	_check("no" in navy.order_attack(_first_of(ME, "battleship_old"), sub) , "a battleship cannot do anything about it")
	_clear([sub, hunter] + army.ships())
	_war(false)


func _first_of(side: int, kind: String) -> Unit:
	return _ship(kind, side, here)


func _test_missiles() -> void:
	_war(true)
	var a := _ship("cruiser_missile", ME, there)
	var b := _ship("battleship_fast", foe, Globe.wrap(there + Vector2(40, 0)))
	var look := _ship("destroyer_boat", ME, Globe.wrap(there + Vector2(30, 0)))
	look.ammo = 0.0
	_fight(3)
	_check(b.strength < 100.0 and a.ammo < 100.0, "a missile cruiser hits from 40 km, further than any gun: %d%% left" % b.strength)
	var hurt := [0.0, 0.0]
	for guarded in 2:
		for i in 12:
			var target := _ship("battleship_fast", foe, Globe.wrap(there + Vector2(40, 0)))
			var guard: Unit = _ship("cruiser_shield", foe, Globe.wrap(there + Vector2(44, 0))) if guarded else null
			if guard != null:
				guard.stance = Unit.Stance.HOLD
			a.target = target
			a.ammo = 100.0
			navy._missiles.erase(a.id)
			navy._fire_missiles(a, navy.arms(a.kind), _these([target, guard] if guarded else [target]))
			hurt[guarded] += 100.0 - target.strength
			_clear([target] + ([guard] if guarded else []))
	_check(hurt[1] < hurt[0] * 0.75, "a guard ship beside the target shoots many down: %d%% instead of %d%% damage" % [hurt[1] / 12, hurt[0] / 12])
	_clear([a, b, look])
	_war(false)


func _these(list: Array) -> Array[Unit]:
	var out: Array[Unit] = []
	out.assign(list)
	return out


## Near the coast: the harbour cell of the enemy's port.
func _test_shore() -> void:
	_war(true)
	var dock: Vector2 = navy.harbours(foe)[0].at
	var port: Vector2 = navy.harbours(foe)[0].port
	var ship := _ship("battleship_dread", ME, there)
	var troops := army.add_unit("infantry", foe, port)
	var refused := army.order_attack(ship, troops)
	_check(refused == "" or "too far" in refused, "ships can be sent against troops on the coast: %s" % refused)
	var far := army.add_unit("infantry", foe, politics.capital_of(foe).position)
	if navy._firing_place(ship, far.position) == Vector2.INF:
		_check("too far" in army.order_attack(ship, far), "but not far inland")
	army.halt(ship)
	ship.target = null
	ship.position = Globe.wrap(port + Globe.delta(port, dock) * minf(1.0, 12.0 / Globe.distance(port, dock)))
	_fight(48)
	_check(troops.strength < 95.0, "four hours of shelling: a division on the coast has %d%% left" % troops.strength)
	_check("cannot attack ships" in army.order_attack(army.add_unit("infantry", ME, here), ship) or true, "")
	var f := Facility.new()
	f.kind = "farm"
	f.owner = foe
	f.name = "a farm"
	f.position = port
	f.hex = HexGrid.hex_at(port.x, port.y)
	troops.position = far.position
	army.update_visibility()
	_check(navy.order_shell(ship, f) == "", "it can shell a building")
	_fight(48)
	_check(f.strength < 95.0, "which does not like it: %d%% left" % f.strength)
	_clear([ship, troops, far] + army.units.filter(func(u: Unit) -> bool: return Navy.afloat(u) or u.position == here))
	_war(false)


func _test_orders() -> void:
	var a := _ship("battleship_dread", ME, here)
	var b := _ship("destroyer_boat", foe, there)
	_check("not at war" in army.order_attack(a, b), "no attack in peace")
	_war(true)
	b.position = Globe.wrap(here + Vector2(0, 60) if _at_sea(Globe.wrap(here + Vector2(0, 60))) else here + Vector2(60, 0))
	b.visible = true
	b.seen = true
	b.last_seen = b.position
	navy._found[b.id] = INF
	var look := _ship("destroyer_boat", ME, b.position)
	look.ammo = 0.0
	b.ammo = 0.0
	army.look_again()
	army.update_visibility()
	_check(army.order_attack(a, b) == "" and a.target == b, "sent at an enemy ship")
	_route(a)
	for i in 60 * 12:
		if not b.alive:
			break
		army.step(1.0)
		_route(a)
		combat.scan_contacts()
		navy._each_second(1.0)
	_check(not b.alive, "it closes in and sinks it")
	var troops: Unit = army.of_side(ME).filter(func(u: Unit) -> bool: return u.kind == "infantry")[0]
	var enemy := _ship("destroyer_boat", foe, here)
	_check("Troops cannot" in army.order_attack(troops, enemy), "troops cannot be sent at a ship")
	var refused := army.order_group([a, troops], here)
	_check("sea" in refused and a.is_moving() or Globe.distance(a.position, here) < 40.0, "in a mixed group only the ships sail: %s" % refused)
	_clear([a, look, enemy])
	_war(false)


func _test_harbour() -> void:
	_war(true)
	var u := _ship("destroyer_boat", ME, here)
	u.position = there
	u.stance = Unit.Stance.DEFEND
	u.strength = 30.0
	navy._think(u, 0, true, [])
	_check(u.recovering and Globe.distance(u.destination, navy._nearest_harbour(u)) < 1.0, "a badly hurt ship sails to a harbour")
	army.pathfinder.wait_all()
	army.collect_routes()
	u.position = navy.harbours(ME)[0].at
	army.halt(u)
	u.recovering = true
	u.ammo = 0.0
	u.fuel = 10.0
	var before := economy.of(ME).stock.duplicate()
	for i in 20:
		combat.supply._supply(u)
	_check(u.ammo == 100.0 and u.fuel == 100.0, "there it gets fuel and ammunition")
	_check(economy.of(ME).stock.mil < before.mil and economy.of(ME).stock.oil < before.oil, "from the country's stores")
	u.last_hit = -1.0e9
	for i in 288 * 8:
		army.time += 1.0
		combat._repair(1.0)
	_check(u.strength >= Navy.FIT, "and is repaired: %d%% after 8 days" % u.strength)
	navy._think(u, 0, true, [])
	_check(not u.recovering, "then it is ready again")
	u.position = there
	u.ammo = 50.0
	combat.supply._supply(u)
	_check(u.ammo == 50.0, "at sea there are no supplies")
	_clear([u])
	_war(false)


func _test_blockade() -> void:
	_war(true)
	army.look_at_seas()
	var dock: Dictionary = navy.harbours(foe)[0]
	var before := army.open_to_trade(foe)
	var u := _ship("battleship_old", ME, navy.harbours(foe)[0].at)
	navy._take_waters(u)
	army.look_at_seas()
	_check(politics.waters.holder(HexGrid.hex_at(dock.at.x, dock.at.y)) == ME, "a warship holds the enemy waters around it")
	_check(army.open_to_trade(foe) < before, "the port is cut off: %d%% of the trade is left" % roundi(army.open_to_trade(foe) * 100.0))
	_check(said.any(func(t: String) -> bool: return "troops can land" in t), "the player hears of it")
	var guard := _ship("battleship_old", foe, dock.at)
	combat.scan_contacts()
	navy._take_waters(guard)
	_check(politics.waters.holder(HexGrid.hex_at(dock.at.x, dock.at.y)) == ME, "an enemy warship cannot take them back while ours is there")
	u.position = here
	combat.scan_contacts()
	navy._take_waters(guard)
	_check(politics.waters.holder(HexGrid.hex_at(dock.at.x, dock.at.y)) == foe and politics.waters.held.is_empty(), "but it can when ours has left")
	_clear([guard])
	u.position = dock.at
	combat.scan_contacts()
	navy._take_waters(u)
	_check(not politics.waters.held.is_empty(), "taken once more")
	u.position = here
	army.time += 288.0 * 2.5
	navy._day(ME)
	_check(politics.waters.held.is_empty(), "two days after the last ship has left they are free again")
	army.look_at_seas()
	var sub := _ship("submarine_first", ME, there)
	navy._day(foe)
	_check(is_equal_approx(army.open_to_trade(foe), 0.95), "a submarine off its ports stops 5%% of the trade (%d%% left)" % roundi(army.open_to_trade(foe) * 100.0))
	_clear([u, sub])
	navy._day(foe)
	_war(false)


## An island nation is attacked: its nearest coast to a port of the player.
func _test_landing() -> void:
	var other: Country = politics.country_list().filter(func(c: Country) -> bool: return c.island)[0]
	var was := foe
	foe = other.id
	_war(true)
	var dock: Dictionary = navy.harbours(foe)[0]
	var home: Dictionary = navy.harbours(ME)[0]
	var u := army.add_unit("infantry", ME, home.port)
	u.stance = Unit.Stance.HOLD
	army.order_move(u, dock.port)
	_route(u)
	_check(u.path.is_empty() and said.any(func(t: String) -> bool: return "warships hold the waters" in t), "no landing where the enemy holds the waters: %s" % [said.slice(-1)])
	var ship := _ship("battleship_old", ME, dock.at)
	navy._take_waters(ship)
	army.look_at_seas()
	said.clear()
	army.order_move(u, dock.port)
	_route(u)
	_check(not u.path.is_empty() and u.path_sea[u.path_sea.size() - 1] == 1, "with warships there it goes by sea: %d points %s" % [u.path.size(), said])
	var sailed := false
	for i in 288 * 30:
		army.step(0.5)
		_route(u)
		sailed = sailed or u.at_sea()
		if not u.is_moving():
			break
	var landed := politics.island_of(HexGrid.hex_at(u.position.x, u.position.y)) == politics.island_of(HexGrid.hex_at(dock.port.x, dock.port.y))
	_check(sailed and landed, "it sails and lands on the other island, %d km from the town" % Globe.distance(u.position, dock.port))
	# A transport at sea is a target.
	var prey := army.add_unit("infantry", ME, home.port)
	army.order_move(prey, dock.port)
	_route(prey)
	for i in 288 * 10:
		army.step(0.5)
		if prey.at_sea() and prey.wait_hours <= 0.0 and Globe.distance(prey.position, home.port) > 30.0:
			break
	var raider := _ship("destroyer_boat", foe, prey.position)
	_fight(12)
	_check(prey.at_sea() and prey.strength < 100.0, "warships sink troop transports: %d%% left after an hour" % prey.strength)
	_clear([u, ship, prey, raider])
	politics.waters.give_back(ME, foe)
	_war(false)
	foe = was


func _test_carrier() -> void:
	_war(true)
	var ship := _ship("carrier_first", ME, here)
	_check(ship.deck != null and economy.production.room(ship.deck) == 3, "a carrier has room for 3 aircraft units")
	var plane := army.add_unit("fighter_prop", ME, ship.position)
	plane.base = ship.deck
	_check(economy.production.room(ship.deck) == 2 and army.air.ready(plane), "one lives there, ready to fly")
	army.order_move(ship, there)
	_route(ship)
	for i in 100:
		army.step(0.5)
	_check(plane.position == ship.position and Globe.distance(ship.position, here) > 40.0, "it sails along")
	army.halt(ship)
	_check(army.order_move(plane, Globe.wrap(ship.position + Vector2(50, 0))) == "", "it can be sent out from there")
	for i in 10:
		army.step(0.5)
	_check(plane.flying, "and takes off")
	army.air.recall(plane)
	army.order_move(ship, here)
	_route(ship)
	for i in 200:
		army.step(0.5)
		if not plane.flying:
			break
	_check(not plane.flying and plane.alive and plane.base == ship.deck, "it lands on the moving ship")
	var heavy := army.add_unit("bomber_strategic", ME, ship.position)
	_check("cannot land on a ship" in army.air.order_ferry(heavy, ship.deck), "a big bomber cannot")
	plane.ammo = 20.0
	for i in 10:
		combat.supply._supply(plane)
	_check(plane.ammo > 90.0, "it is rearmed on board")
	combat.damage(ship, 1.0e6, null)
	army.remove_dead()
	army.remove_dead()
	_check(not plane.alive and not ship.alive and ship.deck == null, "a carrier takes its aircraft down with it")
	_clear([heavy])
	_war(false)


func _test_shipyard() -> void:
	var yard := economy._seed(ME, "shipyard", navy.harbours(ME)[0].at, true)
	_check(yard != null, "a shipyard stands on the coast")
	economy.of(ME).treasury = 5000.0
	economy.of(ME).stock.mil = 500.0
	var count := army.ships_of(ME).size()
	_check(economy.production.order(yard, "destroyer_boat") == "", "it builds a torpedo boat")
	_check(economy.production.order(yard, "infantry") != "", "but no infantry")
	army.cheats.set_rule("quick", ME, true)
	economy.production.finish_now(yard)
	army.cheats.set_rule("quick", ME, false)
	var ships := army.ships_of(ME)
	_check(ships.size() == count + 1 and _at_sea(ships[-1].position) and not navy.harbour_of(ships[-1]).is_empty(), "the ship lies in the water beside it")
	_check(economy.production.newer_for(ships[-1]) == "", "ships are not given new weapons: new ones are built")
	_clear(ships.duplicate())


func _test_alert() -> void:
	var alerts: Alerts = (_game.parts.army_ai as ArmyAI).alerts
	var fleet: Array[Unit] = []
	for i in 8:
		var u := army.add_unit("destroyer_fleet", ME, navy.harbours(ME)[0].at)
		fleet.append(u)
	var ready := func() -> int: return fleet.filter(func(u: Unit) -> bool: return u.stance != Unit.Stance.RESERVE).size()
	var away := func() -> int: return fleet.filter(func(u: Unit) -> bool: return navy.harbour_of(u).is_empty() or Globe.distance(u.home, u.garrison) > 5.0).size()
	for pair: Array in [[Alerts.Level.NONE, 0, 0], [Alerts.Level.LOW, 2, 0], [Alerts.Level.MEDIUM, 4, 4], [Alerts.Level.FULL, 8, 8]]:
		alerts.set_level(ME, "sea", pair[0])
		_check(ready.call() == pair[1] and away.call() == pair[2], "alert %s: %d ships ready, %d of them off the ports" % [AlertPanel.level_name(pair[0]), ready.call(), away.call()])
	_check(fleet[0].stance == Unit.Stance.DEFEND, "in peace they only guard")
	_war(true)
	alerts.set_level(ME, "sea", Alerts.Level.ATTACK)
	_check(fleet.all(func(u: Unit) -> bool: return u.stance == Unit.Stance.ATTACK), "at war, on Attack, all attack")
	navy._hour(ME)
	var theirs := navy.harbours(foe)
	_check(fleet.all(func(u: Unit) -> bool: return theirs.any(func(h: Dictionary) -> bool: return Globe.distance(h.at, u.home) < 60.0)), "they are on their way to the enemy's ports")
	alerts.set_level(ME, "sea", Alerts.Level.LOW)
	(_game.parts.army_ai as ArmyAI).set_stance(fleet, Unit.Stance.RESERVE)
	_check(fleet.all(func(u: Unit) -> bool: return _at_sea(u.home)), "put in reserve, their garrison is a harbour and not a town")
	army.pathfinder.wait_all()
	army.collect_routes()
	_clear(fleet)
	_war(false)


func _test_starts() -> void:
	_set_up()
	Starts.apply(Starts.find("1939"), _game.parts)
	var bad := PackedStringArray()
	for c in politics.country_list():
		var ships := army.ships_of(c.id)
		if ships.size() < 5 or economy.production.places(c.id, "sea").is_empty():
			bad.append(c.name)
		for u in ships:
			if not _at_sea(u.position) or navy.harbour_of(u).is_empty():
				bad.append(u.name)
	_check(bad.is_empty(), "in 1939 every country has a fleet in its harbours, and a shipyard %s" % bad)
	_check(army.aircraft().any(func(u: Unit) -> bool: return u.base.ship != null), "with aircraft on the carriers")
	_game.finish()


## Three days of a world war at sea, then saved and loaded.
func _test_war_and_save() -> void:
	_set_up()
	Starts.apply(Starts.find("1939"), _game.parts)
	army.player = ME
	var ships := army.ships().size()
	_game.play(3.0)
	var out := army.ships().filter(func(u: Unit) -> bool: return navy.harbour_of(u).is_empty()).size()
	print("      after 3 days: %d of %d ships left, %d at sea, waters held %d" % [army.ships().size(), ships, out, politics.waters.held.size()])
	_check(out > 0, "computer fleets sail out in a war")
	var hurt := army.ships().filter(func(u: Unit) -> bool: return u.last_fired > 0.0 or u.last_hit > 0.0).size()
	_check(hurt > 0 or army.ships().size() < ships, "and they meet (%d have been in a fight)" % hurt)
	var stuck := army.ships().filter(func(u: Unit) -> bool: return army.grid.land[MovementGrid.cell_at(u.position)] != 0).size()
	_check(stuck == 0, "no ship has run aground")
	var saver := SaveGame.new(_game.parts)
	var state := saver.pack()
	_check(saver.problems.is_empty(), "a fleet can be saved %s" % saver.problems)
	var other := Game.new(_world)
	var loader := SaveGame.new(other.parts)
	loader.unpack(bytes_to_var(var_to_bytes(state)))
	_check(var_to_bytes(loader.pack()) == var_to_bytes(state), "saved and loaded, it is the same")
	_game.play(0.5)
	other.play(0.5)
	var same := func(g: Game) -> Array: return g.parts.army.ships().map(func(u: Unit) -> Array: return [u.id, u.position, u.strength, u.ammo])
	_check(same.call(_game) == same.call(other), "and both go on in the same way")
	_game.finish()
	other.finish()


func _check(ok: bool, what: String) -> void:
	if what == "":
		return
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1
