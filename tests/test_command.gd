## Tests for units acting by themselves: stances, falling back, and calling
## for backup. Run with:
##   godot --headless --path . --script res://tests/test_command.gd
extends SceneTree

const DAY := 288.0

var _failed := 0
var army := Army.new()
var politics := PoliticalMap.new()
var combat := Combat.new()
var ai := ArmyAI.new()
var supply := Supply.new()
var said := []


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	combat.setup(world, politics, army)
	ai.setup(politics, army, combat)
	var economy := Economy.new()
	economy.setup(world, politics, army)
	supply.setup(politics, army, economy)
	combat.economy = economy
	combat.supply = supply
	for source: Object in [army, ai, supply, combat]:
		source.connect("message", func(text: String, _tone: String) -> void: said.append(text))
	var mine := army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.captures)
	var a: Unit = mine[0]
	var b: Unit = mine[1]
	var c: Unit = mine[2]
	var foes := army.units.filter(func(u: Unit) -> bool: return u.side == 2 and u.captures)
	var foe: Unit = foes[0]
	# Only these four fight; the rest would make the test depend on luck.
	for u in army.units:
		if u.mobile and u not in [a, b, c, foe]:
			u.alive = false
	army.remove_dead()

	for u: Unit in [a, b, c]:
		u.by_hand = true  # these tests set the stances themselves (test_alerts tests the alert levels)

	# --- in peace nothing moves, and a player's order sets the new post
	_run(DAY)
	_check(not a.is_moving() and a.position == a.home, "in peace units stay at their posts")
	var there := _own_spot(a.position, 40.0)
	_check(army.order_move(a, there) == "" and a.player_order, "a player's order is remembered as one")
	_run(DAY * 2.0)
	_check(Globe.distance(a.position, there) < 1.0, "it is carried out")
	_run(DAY)
	_check(not a.player_order and a.home.distance_to(there) < 1.0, "and that place is its post now")

	# --- defending: an invader is attacked, but not by units that hold
	politics.set_war(1, 2, true)
	army.wars_changed()
	b.position = _own_spot(a.position, 60.0)
	b.home = b.position
	c.position = _own_spot(a.position, 200.0)
	c.home = c.position
	b.stance = Unit.Stance.HOLD
	a.sight_km = 60.0
	foe.position = _own_spot(a.position, 15.0)
	foe.home = foe.position
	foe.stance = Unit.Stance.HOLD
	_place(foe)
	c.stance = Unit.Stance.RESERVE
	ai._think(1)
	_check(a.target == foe, "a defending unit attacks an invader it sees")
	_check(not a.player_order, "by itself, not as a player's order")
	_check(b.target == null and c.target == null, "units on Hold and in reserve stay where they are")

	# --- a player's order is not overruled
	army.order_move(a, _own_spot(a.position, 30.0))
	ai._think(1)
	_check(a.target == null and a.is_moving(), "the player's order comes first")

	# --- in trouble: call for backup, the reserve goes first
	army.halt(a)
	a.player_order = false
	a.home = a.position
	foe.position = a.position + Vector2(2.5, 0)
	_place(foe)
	b.stance = Unit.Stance.DEFEND
	b.position = _own_spot(a.position, 100.0)
	b.home = b.position
	c.position = _own_spot(a.position, 200.0)
	c.home = c.position
	for u: Unit in [a, b, c]:
		_place(u)
	a.strength = 59.0
	combat._scan_contacts()
	said.clear()
	ai._think(1)
	_check(c.helping == a and b.helping == null, "the reserve comes first, although it is further away")
	_check(_heard("calls for backup"), "and the player is told: %s" % [said])
	_check(not a.recovering, "it still stands its ground")

	# --- badly hurt: fall back, while the other one covers it
	for h in 24 * 6:
		_run(12.0)
		if a.recovering or not a.alive:
			break
	print("      it fell back after %.1f days at strength %d%%; help was %.0f km away" % [
			army.time / DAY, a.strength, Globe.distance(c.position, a.position)])
	_check(a.recovering and _heard("falls back"), "badly hurt it falls back")
	var post := a.home
	var safest := a.destination
	_check(politics.owner_of(HexGrid.hex_at(safest.x, safest.y)) == 1 and Globe.distance(safest, foe.position) > 40.0,
			"to its own land, away from the enemy")
	var fought := army.time - c.last_fired < 24.0
	for h in 24 * 12:
		_run(12.0)
		fought = fought or army.time - c.last_fired < 24.0
		if not a.recovering and Globe.distance(a.position, post) < 1.0 and c.helping == null \
				and Globe.distance(c.position, c.home) < 7.0:
			break
	print("      after %.1f days: hurt unit %d%%, helper %d%%, enemy %d%%" % [army.time / DAY, a.strength, c.strength, foe.strength])
	_check(fought, "the helper fights the enemy")
	_check(a.alive and a.strength >= 60.0, "the hurt unit gets away and recovers")
	_check(not a.recovering and Globe.distance(a.position, post) < 25.0, "and goes back to its post")
	_check(c.helping == null and Globe.distance(c.position, c.home) < 25.0, "the helper goes home too")

	# --- nobody to help
	if not foe.alive:
		foe = army.types.make("infantry", 2, "New enemy", a.position)
		foe.id = 9999
		army.units.append(foe)
	b.stance = Unit.Stance.HOLD
	c.stance = Unit.Stance.HOLD
	a.strength = 45.0
	a.next_call = 0.0
	foe.position = a.position + Vector2(2.5, 0)
	_place(foe)
	combat._sensors = {}
	combat._scan_contacts()
	said.clear()
	ai._think(1)
	_check(_heard("no unit is free"), "with everyone on Hold nobody comes, and the player is told")

	# --- attack: it goes for the enemy by itself, but only at war
	foe.alive = false
	army.remove_dead()
	a.stance = Unit.Stance.ATTACK
	a.strength = 100.0
	a.ammo = 100.0
	army.halt(a)
	var enemy_city: City = null
	var other := politics.neighbours[1][0]
	politics.set_war(1, other, true)
	army.wars_changed()
	var border := Vector2.ZERO
	for h in HexGrid.COUNT:
		if politics.owner[h] != 1:
			continue
		for city in politics.cities:
			if city.owner == other and (enemy_city == null
					or Globe.distance(city.position, HexGrid.center(h)) < Globe.distance(enemy_city.position, border)):
				enemy_city = city
				border = HexGrid.center(h)
	a.position = border
	_place(a)
	ai._think(1)
	print("      the nearest enemy city is %s, %.0f km away" % [enemy_city.name, Globe.distance(a.position, enemy_city.position)])
	_check(a.is_moving() and Globe.distance(a.destination, enemy_city.position) < 1.0, "a unit on Attack marches on the enemy city")
	politics.set_war(1, 2, false)
	politics.set_war(1, other, false)
	army.wars_changed()
	army.halt(a)
	a.home = a.position
	a.push_until = 0.0
	ai._think(1)
	_check(not a.is_moving(), "but not in peace")

	army.pathfinder.wait_all()
	supply.finish()
	combat.finish()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _run(sim_seconds: float) -> void:
	for i in roundi(sim_seconds / 0.1):
		army.step(0.1)
		combat.step(0.1)
		ai.step(0.1)
		supply.step(0.1)
		if i % 5 == 0:
			army.pathfinder.wait_all()
			army.collect_routes()


## The unit was put somewhere: what it knew about its place is out of date.
func _place(u: Unit) -> void:
	u.previous_position = u.position
	u.speed_cell = -1
	army._stop(u)
	u.target = null
	combat._sensors = {}
	army.update_visibility()


## A place on the player's mainland about this far from a point.
func _own_spot(p: Vector2, km: float) -> Vector2:
	var best := p
	var best_off := INF
	for h in HexGrid.COUNT:
		if politics.owner[h] == 1 and politics.island_of(h) == politics.island_of(politics.countries[1].capital_hex):
			var off := absf(Globe.distance(HexGrid.center(h), p) - km)
			if off < best_off:
				best_off = off
				best = HexGrid.center(h)
	return best


func _heard(what: String) -> bool:
	return said.any(func(t: String) -> bool: return what in t)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
