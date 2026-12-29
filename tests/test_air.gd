## Tests for step 9: airfields and aircraft: flying with range and fuel,
## scouting, fights in the air, bombs, the Air alert level, losing an airfield,
## and the computer countries' aircraft. Run with:
##   godot --headless --path . --script res://tests/test_air.gd
extends SceneTree

const HOUR := 12.0
const DAY := 288.0
const ME := 1

var _failed := 0
var politics := PoliticalMap.new()
var army := Army.new()
var combat := Combat.new()
var diplomacy := Diplomacy.new()
var ai := ArmyAI.new()
var economy := Economy.new()
var supply := Supply.new()
var air: AirForce
var said: Array[String] = []


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = ME
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	ai.setup(politics, army, combat)
	economy.setup(world, politics, army)
	supply.setup(politics, army, economy)
	combat.supply = supply
	combat.economy = economy
	air = army.air
	air.setup(politics, army, combat, economy)
	for source: Object in [air, army, combat, economy.production]:
		source.connect("message", func(text: String, _tone: String) -> void: said.append(text))
	_test_data()
	var foe_side: int = politics.neighbours[ME][0]
	var field := _test_airfield()
	_test_flying(field, foe_side)
	_test_air_fight(field, foe_side)
	_test_bombs(field, foe_side)
	_test_by_themselves(field, foe_side)
	_test_airfield_lost(field, foe_side)
	_test_computer(foe_side)
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


# ---------------------------------------------------------------- the tests

func _test_data() -> void:
	var kinds := economy.production.unit_kinds("air")
	_check(kinds.size() == 19, "19 aircraft models: %d" % kinds.size())
	for line: String in ["recon", "fighter", "bomber"]:
		var before: Dictionary = {}
		var better := true
		for kind in kinds:
			var entry: Dictionary = army.types.kinds[kind]
			if entry.line != line:
				continue
			if not before.is_empty():
				better = better and entry.era == before.era + 1 and entry.cost > before.cost and entry.defence > before.defence \
						and entry.sight_km >= before.sight_km and entry.bomb >= before.bomb
			before = entry
		_check(better and before.era == 7, "every %s model is better than the one before, up to era 7" % line)
	for kind in kinds:
		if not economy.research.techs.values().any(func(t: Dictionary) -> bool: return kind in t.gives.get("unit", [])):
			_check(false, "%s comes with a technology" % kind)


func _test_airfield() -> Facility:
	var e := economy.of(ME)
	e.treasury = 100000.0
	e.stock.mil = 5000.0
	e.stock.oil = 5000.0
	var city := politics.capital_of(ME)
	var hex := -1
	for direction in 6:
		var n := HexGrid.neighbour(city.hex, direction)
		if n >= 0 and economy.can_build("airfield", n, ME):
			hex = n
	_check(hex >= 0, "an airfield can stand next to a town")
	_check(economy.build(ME, "airfield", hex).contains("research"), "it needs research first")
	for id in ["petrol_engine", "air_1", "air_2", "bomb_2"]:
		_learn(ME, id)
	_check(economy.build(ME, "airfield", hex) == "", "with First aeroplanes it can be built")
	var f: Facility = economy.production.places(ME, "air")[0]
	f.done = true
	f.progress = 40.0
	_check(economy.production.models(ME, "air") == (["scout_plane", "fighter_biplane", "bomber_biplane"] as Array[String]),
			"scouts, fighters and bombers can be trained: %s" % [economy.production.models(ME, "air")])
	_check(economy.production.order(f, "infantry") != "", "but no infantry")
	_check(economy.production.order(f, "scout_plane") == "" and f.paid, "a scout squadron is in training")
	for h in 24 * 31:
		economy.production.hour_passed(ME)
	var scout: Unit = army.units[-1]
	_check(scout.kind == "scout_plane" and scout.base == f and scout.position == f.position, "it lives at the airfield: %s" % scout.name)
	for i in 4:
		_plane("fighter_biplane", f)
	_check(economy.production.room(f) == 0, "an airfield is home to five units")
	economy.production.order(f, "scout_plane")
	_check("room" in economy.production.waiting_for(f), "the sixth waits for room")
	economy.production.cancel(f, 0)
	_clear_planes()
	return f


func _test_flying(field: Facility, foe_side: int) -> void:
	var u := _plane("scout_biplane", field)
	var km := air.radius_km(u)
	_check(is_equal_approx(km, u.fuel_km * 0.4), "it can work %d km from home and get back" % km)
	_check(army.order_move(u, Globe.wrap(field.position + Vector2(km + 30, 0))) != "", "further away is refused")
	var abroad := politics.countries[foe_side].capital_position
	var far := u.fuel_km
	u.fuel_km = 100000.0
	_check("airspace" in army.order_move(u, abroad), "in peace it may not fly over another country")
	u.fuel_km = far
	var spot := _own_spot(field.position, km * 0.7)
	_check(army.order_move(u, spot) == "", "a place in range is accepted")
	_check(not u.flying, "it has not taken off yet")
	_run(0.5 / 12.0)
	_check(u.flying and u.is_moving(), "it takes off at once")
	var hours := 0.0
	while Globe.distance(u.position, spot) > 12.0 and hours < 10.0:
		_run(0.25)
		hours += 0.25
	var expected := Globe.distance(field.position, spot) / u.speed_kmh
	_check(absf(hours - expected) < 0.5, "it arrives after %.1f hours, at its real speed (%.1f)" % [hours, expected])
	_check(army.can_see(ME, Globe.wrap(spot + Vector2(0, u.sight_km * 0.4))), "and sees the land below")
	_run(0.5)
	_check(Globe.distance(u.position, spot) < 12.0 and u.fuel < 100.0, "it circles there, burning fuel (%d%% left)" % u.fuel)
	var lowest := u.fuel
	hours = 0.0
	while u.flying and hours < 12.0:
		_run(0.25)
		lowest = minf(lowest, u.fuel)
		hours += 0.25
	_check(not u.flying and u.position == field.position, "it comes home by itself")
	_check(lowest > 2.0 and lowest < 25.0, "with a little fuel left (%d%%)" % lowest)
	var oil: float = economy.of(ME).stock.oil
	hours = 0.0
	while not u.flying and hours < 12.0:
		_run(0.5)
		hours += 0.5
	_check(u.flying and hours >= 5.0 and hours <= 10.0, "it is refuelled in %.1f hours and flies again" % hours)
	_check(economy.of(ME).stock.oil < oil, "the petroleum comes from the country's store")
	army.halt(u)
	_run(3.0)
	_check(not u.flying and u.mission == "", "called home, it stays there")
	_check(army.sensors(ME).any(func(s: Array) -> bool: return s[0] == u.position and is_equal_approx(s[1], AirForce.PARKED_SIGHT_KM)),
			"on the ground it does not see further than the airfield")
	# Moving to another airfield.
	var second := _airfield(ME, politics.countries[ME].cities[1].position)
	u.fuel = 100.0
	u.fuel_km = 3000.0
	_check(army.order_move(u, second.position) == "", "it can move to another airfield")
	_run(Globe.distance(field.position, second.position) / u.speed_kmh + 0.5)
	_check(u.base == second and not u.flying and u.position == second.position, "and lives there now")
	economy.facilities.erase(second)
	_clear_planes()


func _test_air_fight(field: Facility, foe_side: int) -> void:
	diplomacy.declare_war(ME, foe_side)
	_freeze_ground()
	var fighter := _plane("fighter_biplane", field)
	var scout := _plane("scout_biplane", _airfield(foe_side, politics.countries[foe_side].capital_position))
	# The enemy scout circles over our airfield.
	scout.flying = true
	scout.fuel_km = 100000.0
	scout.position = Globe.wrap(field.position + Vector2(9, 0))
	scout.mission = "patrol"
	scout.aim = field.position
	var ground := army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.kind == "infantry")[0] as Unit
	_check("fighters" in army.order_attack(ground, scout), "infantry cannot attack an aircraft in the air")
	var bomber := _plane("bomber_biplane", field)
	_check("fighters" in army.order_attack(bomber, scout), "nor can a bomber")
	fighter.stance = Unit.Stance.RESERVE
	_run(2.0)
	_check(not fighter.flying, "a fighter in reserve stays on the ground")
	fighter.stance = Unit.Stance.DEFEND
	var hours := 0.0
	while scout.alive and not scout.going_home and hours < 6.0:
		_run(0.25)
		hours += 0.25
	_check(scout.strength < 60.0, "on Defend it rises and shoots at the scout (%d%% left after %.1f h)" % [scout.strength, hours])
	_check(fighter.strength > scout.strength, "and comes off better (%d%%)" % fighter.strength)
	_run(4.0)
	_check(not fighter.flying, "then it lands again")
	_clear_planes()
	# Generations apart.
	var old := _plane("fighter_biplane", field)
	var new := army.add_unit("fighter_jet", foe_side, field.position)
	for u: Unit in [old, new]:
		u.flying = true
		u.position = field.position
	for i in 4:
		army.field.set_in_air([old, new])
		air._fight(6.0)
	_check(old.strength < 25.0 and new.strength > 90.0, "a jet hardly notices a biplane (%d%% against %d%%)" % [new.strength, old.strength])
	_clear_planes()
	_test_dogfight(field, foe_side)
	_test_missiles(field, foe_side)


## Two fighters on patrol, so far apart. Returns the nearest they come to each
## other in so many hours, and whether they fired in that time.
func _duel(field: Facility, foe_side: int, kind: String, km: float, hours: float) -> Dictionary:
	var a := _plane(kind, field)
	var b := _plane(kind, _airfield(foe_side, politics.countries[foe_side].capital_position))
	for u: Unit in [a, b]:
		u.fuel_km = 100000.0
		u.flying = true
		u.mission = "patrol"
		u.aim = field.position
		u.position = field.position
	b.position = Globe.wrap(field.position + Vector2(km, 0))
	b.aim = b.position
	for u: Unit in [a, b]:
		u.previous_position = u.position
	var out := {"a": a, "b": b, "nearest": km, "circling": 0, "first_shot": 0.0}
	for i in roundi(hours * HOUR / Army.TICK):
		army.look_again()
		air.tick(Army.TICK)
		var apart := Globe.distance(a.position, b.position)
		if a.alive and b.alive and not a.going_home and not b.going_home:
			out.nearest = minf(out.nearest, apart)
			out.circling = maxi(out.circling, a.circling)
		if out.first_shot == 0.0 and (a.last_fired > 0.0 or b.last_fired > 0.0):
			out.first_shot = apart
	return out


func _test_dogfight(field: Facility, foe_side: int) -> void:
	var fight := _duel(field, foe_side, "fighter_prop", 40.0, 1.0)
	_check(fight.first_shot > 0.0 and fight.circling == AirForce.DOGFIGHT, "fighters with guns get close and circle each other")
	_check(fight.nearest > 1.0, "but never stand in the same place (%.1f km at the nearest)" % fight.nearest)
	_clear_planes()


func _test_missiles(field: Facility, foe_side: int) -> void:
	var fight := _duel(field, foe_side, "fighter_wire", 70.0, 3.0)
	var a: Unit = fight.a
	var b: Unit = fight.b
	_check(fight.first_shot > 40.0 and fight.first_shot <= a.missile_km, "modern fighters fire missiles from far away (%d km)" % fight.first_shot)
	_check(fight.nearest > 30.0, "and keep their distance (%d km at the nearest)" % fight.nearest)
	_check(minf(a.strength, b.strength) < 80.0, "the missiles hit (%d%% and %d%% left)" % [a.strength, b.strength])
	_clear_planes()
	# All missiles fired: it goes home, and fights with its gun only if caught.
	a = _plane("fighter_wire", field)
	a.fuel_km = 100000.0
	a.flying = true
	a.mission = "patrol"
	a.aim = _own_spot(field.position, 150.0)
	a.position = a.aim
	a.previous_position = a.position
	a.ammo = 0.0
	air.tick(Army.TICK)
	_check(a.going_home, "without missiles it turns for home")
	b = _plane("bomber_prop", field)
	b.side = foe_side
	b.flying = true
	b.position = Globe.wrap(a.position + Vector2(30, 0))
	army.field.set_in_air([a, b])
	air._fight(Army.TICK)
	_check(b.strength == 100.0, "it does not go after an enemy 30 km away")
	b.position = Globe.wrap(a.position + Vector2(3, 0))
	army.field.set_in_air([a, b])
	air._fight(Army.TICK)
	_check(b.strength < 100.0 and a.strength > 0.0, "but fires its gun at one right beside it (%.1f%%)" % b.strength)
	_clear_planes()
	# On patrol with nobody about: it holds.
	a = _plane("fighter_wire", field)
	a.flying = true
	a.mission = "patrol"
	a.aim = _own_spot(field.position, 30.0)
	for i in 3:
		air.tick(Army.TICK)
	_check(a.circling == AirForce.HOLDING and a.position == a.aim, "on patrol it holds over its place")
	_clear_planes()


func _test_bombs(field: Facility, foe_side: int) -> void:
	var bomber := _plane("bomber_biplane", field)
	var foe: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == foe_side and u.kind == "infantry")[0]
	var home := foe.position
	foe.position = _own_spot(field.position, 120.0)
	foe.strength = 100.0
	_see(foe)
	var goods: float = economy.of(ME).stock.mil
	_check(army.order_attack(bomber, foe) == "", "a bomber is sent at an enemy division")
	_run(2.5)
	_check(foe.strength < 97.0 and foe.strength > 80.0, "one load of bombs takes off a little: %d%% left" % foe.strength)
	_check(bomber.strength < 100.0 and bomber.strength > 90.0, "the troops shoot back (%d%%)" % bomber.strength)
	var after_one := foe.strength
	_see(foe)
	_run(10.0)
	_check(foe.strength < after_one, "it is loaded again and goes back (%d%%)" % foe.strength)
	_check(economy.of(ME).stock.mil < goods, "bombs are military goods")
	army.halt(bomber)
	_run(3.0)
	economy.of(ME).stock.mil = 15.0
	bomber.ammo = 0.0
	_run(3.0)
	_check(bomber.ammo == 0.0 and "military goods" in air.status(bomber), "the last military goods are for the troops: %s" % air.status(bomber))
	economy.of(ME).stock.mil = 5000.0
	foe.position = home
	# A building.
	bomber.fuel_km = 100000.0
	var works: Facility = null
	for f in economy.facilities:
		if f.owner == foe_side and not economy.kinds[f.kind].out.is_empty():
			works = f
			break
	bomber.speed_kmh = 2000.0
	bomber.fuel = 100.0
	bomber.ammo = 100.0
	_check(air.order_bomb(bomber, works) == "", "it is sent at %s" % works.name)
	_run(3.0)
	_check(works.strength < 95.0, "bombs damage it: %d%% left" % works.strength)
	army.halt(bomber)
	works.strength = 40.0
	for i in 24:
		air._repair_buildings(foe_side)
	_check(works.strength > 42.0 and works.strength < 44.0, "it is repaired slowly: %.1f%% after a day" % works.strength)
	works.strength = 0.0
	economy.step(HOUR)
	economy.step(HOUR)
	_check(works.rate * works.strength == 0.0, "a building with 0%% makes nothing")
	works.strength = 100.0
	# An airfield, with aircraft on the ground.
	var theirs: Facility = economy.production.places(foe_side, "air")[0]
	var parked := army.add_unit("fighter_biplane", foe_side, theirs.position)
	parked.base = theirs
	_run(1.0)
	while bomber.flying:
		_run(0.5)
	bomber.fuel = 100.0
	bomber.ammo = 100.0
	air.order_bomb(bomber, theirs)
	_run(3.0)
	_check(theirs.strength < 100.0 and parked.strength < 100.0, "a raid on an airfield also hurts the aircraft there (%d%%)" % parked.strength)
	theirs.strength = 10.0
	parked.fuel = 100.0
	parked.ammo = 100.0
	_check(not air.ready(parked), "nobody takes off from a bombed-out airfield")
	theirs.strength = 100.0
	# Without fuel.
	bomber.flying = true
	bomber.position = Globe.wrap(field.position + Vector2(400, 0))
	bomber.going_home = true
	bomber.fuel_km = 1000.0
	bomber.speed_kmh = 120.0
	bomber.fuel = 5.0
	_run(1.0)
	_check(bomber not in army.units, "an aircraft without fuel is lost")
	_clear_planes()


func _test_by_themselves(field: Facility, foe_side: int) -> void:
	for i in 4:
		_plane("fighter_biplane", field)
	var expected := {Alerts.Level.NONE: 0, Alerts.Level.LOW: 1, Alerts.Level.MEDIUM: 2, Alerts.Level.FULL: 4, Alerts.Level.ATTACK: 4}
	for level: Alerts.Level in expected:
		ai.alerts.set_level(ME, "air", level)
		var list := army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.domain == "air")
		var stance := Unit.Stance.ATTACK if level == Alerts.Level.ATTACK else Unit.Stance.DEFEND
		_check(list.filter(func(u: Unit) -> bool: return u.stance == stance).size() == expected[level],
				"air alert %s: %d of 4 ready" % [["None", "Low", "Medium", "Full", "Attack"][level + 1], expected[level]])
	_clear_planes()
	# A bomber on Defend hits invaders only, on Attack also what is over the border.
	var bomber := _plane("bomber_prop", field)
	bomber.fuel_km = 20000.0
	bomber.stance = Unit.Stance.DEFEND
	air._think(ME)
	_check(bomber.mission == "", "on Defend a bomber waits while no enemy is on our land")
	var foe: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == foe_side and u.kind == "infantry")[0]
	var home := foe.position
	foe.position = _own_spot(field.position, 100.0)
	var guard: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.kind == "infantry")[0]
	guard.position = foe.position + Vector2(5, 0)  # it sees the invader
	_see(foe)
	air._think(ME)
	_check(bomber.mission == "strike" and bomber.target == foe, "it goes for an invader")
	army.halt(bomber)
	foe.position = home
	_see(foe)
	bomber.stance = Unit.Stance.ATTACK
	air._think(ME)
	_check(bomber.mission == "strike" and bomber.target_building != null and bomber.target_building.owner == foe_side,
			"on Attack it bombs %s" % (bomber.target_building.name if bomber.target_building != null else "nothing"))
	bomber.stance = Unit.Stance.HOLD
	army.halt(bomber)
	air._think(ME)
	_check(bomber.mission == "", "on Hold it does nothing by itself")
	var scout := _plane("scout_biplane", field)
	scout.stance = Unit.Stance.DEFEND
	air._think(ME)
	_check(scout.mission == "patrol", "a scout looks for the enemy in a war")
	_clear_planes()


func _test_airfield_lost(field: Facility, foe_side: int) -> void:
	var second := _airfield(ME, politics.countries[ME].cities[1].position)
	var parked := _plane("fighter_prop", field)
	parked.fuel_km = 10000.0
	var empty := _plane("fighter_prop", field)
	empty.fuel = 0.0
	combat.take_hex(field.hex, foe_side)
	_check(field.owner == foe_side, "the enemy takes the airfield")
	_check(parked.alive and parked.flying and parked.base == second, "aircraft with fuel escape to the other one")
	_check(not empty.alive, "those without fuel are lost")
	combat.take_hex(field.hex, ME)
	_clear_planes()
	# Peace: nobody stays over the other country.
	var u := _plane("scout_photo", field)
	u.fuel_km = 100000.0
	army.order_move(u, politics.countries[foe_side].capital_position)
	_run(1.0)
	_check(u.flying, "at war it flies over the enemy")
	diplomacy.make_peace(ME, foe_side)
	_run(0.5)
	_check(u.going_home or not u.flying, "after the peace it turns back")
	_clear_planes()


func _test_computer(side: int) -> void:
	for f in economy.production.places(side, "air"):
		economy.facilities.erase(f)
	for id in ["petrol_engine", "air_1", "air_2", "bomb_2"]:
		_learn(side, id)
	var e := economy.of(side)
	e.treasury = 20000.0
	e.stock.mil = 5000.0
	e.stock.oil = 5000.0
	economy.production._recruit_aircraft(side)
	var fields := economy.production.places(side, "air")
	_check(fields.size() == 1, "a computer country builds an airfield")
	fields[0].done = true
	for d in 400:
		if d % 3 == 0:
			economy.production._recruit_aircraft(side)
		for h in 24:
			economy.production.hour_passed(side)
	var lines := {}
	for u in army.units:
		if u.side == side and u.domain == "air":
			lines[u.line] = lines.get(u.line, 0) + 1
	_check(lines == {"recon": 1, "fighter": 1, "bomber": 1}, "in peace it keeps one unit of each sort: %s" % lines)
	diplomacy.declare_war(side, ME)
	air._think(side)
	_check(army.units.any(func(u: Unit) -> bool: return u.side == side and u.domain == "air" and u.mission != ""),
			"in a war it sends them out")
	diplomacy.make_peace(side, ME)


# ---------------------------------------------------------------- helpers

## The simulation without the generals.
func _run(hours: float) -> void:
	for i in roundi(hours * HOUR / 0.1):
		army.step(0.1)
		combat.step(0.1)
		supply.step(0.1)


func _learn(side: int, id: String) -> void:
	economy.research.learn(side, id)


func _plane(kind: String, f: Facility) -> Unit:
	var u := army.add_unit(kind, f.owner, f.position)
	u.base = f
	u.stance = Unit.Stance.RESERVE
	return u


func _airfield(side: int, near: Vector2) -> Facility:
	return economy._add(side, "airfield", HexGrid.hex_at(near.x, near.y), true)


func _clear_planes() -> void:
	for u in army.units:
		if u.domain == "air":
			u.alive = false
	army.units = army.units.filter(func(u: Unit) -> bool: return u.domain != "air")


## No ground unit fires at another: this is about aircraft.
func _freeze_ground() -> void:
	for u in army.units:
		u.target = null


## A place on our own land so far from another.
func _own_spot(from: Vector2, km: float) -> Vector2:
	for i in 72:
		var p := Globe.wrap(from + Vector2.from_angle(i * TAU / 72.0) * km)
		if politics.owner_of(HexGrid.hex_at(p.x, p.y)) == ME:
			return p
	return from


func _see(u: Unit) -> void:
	army.update_visibility()
	u.seen = true
	u.last_seen = u.position
	army.look_again()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
