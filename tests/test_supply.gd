## Tests for combat supply, and for computer countries going to war. Run with:
##   godot --headless --path . --script res://tests/test_supply.gd
extends SceneTree

const DAY := 288.0

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	army.player = 1
	var combat := Combat.new()
	combat.setup(world, politics, army)
	var economy := Economy.new()
	economy.setup(world, politics, army)
	var supply := Supply.new()
	supply.setup(politics, army, economy)
	combat.economy = economy
	combat.supply = supply
	var said := []
	supply.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	var step := func(sim_seconds: float) -> void:
		for i in roundi(sim_seconds / 0.1):
			army.step(0.1)
			combat.step(0.1)
			supply.step(0.1)
			if i % 10 == 0:
				army.pathfinder.wait_all()
				army.collect_routes()

	# --- where supply is good
	var capital: Vector2 = politics.countries[1].capital_position
	_check(supply.quality(1, capital) == 1.0, "supply is full in the capital")
	_check(supply.quality(2, capital) == 0.0, "but not for another country")
	var sum := 0.0
	var field := army.units.filter(func(u: Unit) -> bool: return u.mobile)
	for u: Unit in field:
		sum += supply.quality(u.side, u.position)
	print("      average supply of the armies where they start: %d%%" % roundi(sum / field.size() * 100))
	_check(sum / field.size() > 0.3, "supply reaches the armies at the borders")
	# Far from any depot, a railway makes the difference.
	var worst := army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.captures)
	worst.sort_custom(func(a: Unit, b: Unit) -> bool:
			return supply.hours_to(1, a.position) > supply.hours_to(1, b.position))
	var inf: Unit = worst[0]
	_check(supply.quality(1, inf.position) < 0.5, "but not everywhere: %s is %.0f hours from a depot" % [
			inf.name, supply.hours_to(1, inf.position)])

	# --- empty and badly supplied: pull back, fill up, come back
	inf.ammo = 0.0
	var front := inf.position
	var stock: float = economy.of(1).stock.mil
	step.call(12.0 * 1.5)
	_check(inf.resupplying and (inf.is_moving() or inf.position != front), "with no ammunition it pulls back by itself")
	_check(said.any(func(t: String) -> bool: return "pulls back" in t), "and the player is told")
	step.call(DAY * 9.0)
	_check(inf.ammo > 90.0 and not inf.resupplying, "it fills up (%.0f%%)" % inf.ammo)
	_check(Globe.distance(inf.position, front) < 1.0, "and returns to its place")
	_check(economy.of(1).stock.mil < stock, "the ammunition comes out of the military goods")

	var before := supply.hours_to(1, inf.position)
	var works := RoadWorks.new()
	works.setup(politics, army, economy)
	_check(works.start(1, capital, MovementGrid.centre(MovementGrid.cell_at(inf.position)), true) == "", "a railway to the front")
	for h in 24 * 200:
		works.step(RoadWorks.HOUR)
	supply.update_now(1)
	print("      the front was %.0f hours from a depot, with a railway %.0f" % [before, supply.hours_to(1, inf.position)])
	_check(supply.quality(1, inf.position) > 0.7, "a railway brings good supply")

	# --- firing uses ammunition
	politics.set_war(1, 2, true)
	army.wars_changed()
	var foe: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == 2 and u.kind == "infantry")[0]
	for u: Unit in field:
		if u != inf and u != foe and (u.side == 1 or u.side == 2):
			u.alive = false
	army.remove_dead()
	foe.position = inf.position + Vector2(2, 0)
	foe.ammo = 0.0
	foe.ran_out = true  # keep it here for the test
	inf.ammo = 60.0
	for h in 24:  # without deliveries
		for i in 120:
			army.step(0.1)
			combat.step(0.1)
		foe.strength = 100.0
	print("      a day of firing: ammunition 60%% -> %.0f%%" % inf.ammo)
	_check(inf.ammo < 45.0 and inf.ammo > 25.0, "a day of battle uses about a quarter of the ammunition")
	_check(inf.strength == 100.0, "an enemy without ammunition does not fire")

	# --- empty but well supplied: wait for the wagons
	inf.ammo = 0.0
	step.call(12.0 * 4.0)
	_check(not inf.resupplying and inf.ammo > 0.0, "where supply is good it waits for the next wagons")
	foe.alive = false
	army.remove_dead()

	# --- a new order wins over pulling back
	inf.resupplying = true
	army.order_move(inf, capital)
	_check(not inf.resupplying, "an order from the player ends the resupply")
	army.halt(inf)

	# --- cut off: no supply through enemy land
	var cell := MovementGrid.cell_at(inf.position)
	var middle := MovementGrid.centre(cell)
	for h in HexGrid.COUNT:
		if politics.owner[h] == 1 and HexGrid.center(h).distance_to(middle) < 90.0:
			politics.set_owner(h, 2)
	politics.set_owner(HexGrid.hex_at(middle.x, middle.y), 1)
	supply.update_now(1)
	_check(supply.quality(1, inf.position) == 0.0, "a surrounded unit gets no supplies")
	inf.ammo = 10.0
	step.call(12.0 * 3.0)
	_check(inf.ammo <= 10.0, "so its ammunition does not grow")

	inf.ammo = 0.0
	inf.ran_out = false
	step.call(12.0)
	_check(inf.cut_off and not inf.is_moving(), "surrounded and empty, it can only wait")
	for h in HexGrid.COUNT:
		if politics.owner[h] == 2 and HexGrid.center(h).distance_to(middle) < 90.0:
			politics.set_owner(h, 1)
	supply.update_now(1)
	inf.ammo = 0.0
	var good := supply.quality(1, inf.position)
	step.call(12.0)
	_check(not inf.cut_off and (good >= 0.5 or inf.resupplying), "once there is a way, it is supplied or pulls back")

	# --- vehicles use fuel (none exist in 1900, so make one up)
	var tank := army.types.make("cavalry", 1, "Test tank", capital)
	tank.fuel_km = 200.0
	tank.fuel_goods = 1.0
	tank.set_route(PackedVector2Array([capital + Vector2(0, 100)]), PackedByteArray([0]), PackedFloat32Array([0.0]))
	for i in 20000:
		if tank.path.is_empty():
			break
		army._move(tank, 0.1)
	_check(absf(tank.fuel - 50.0) < 2.0, "a vehicle burns half its tank on half its range (%.0f%%)" % tank.fuel)
	_check(inf.fuel == 100.0, "men on foot need none")

	# --- wars the computer countries start: ten games of three years, with nobody fighting
	var starts := []
	var wars := 0
	var warned := 0
	var early := 0
	for game in 10:
		var p2 := PoliticalMap.new()
		p2.setup(world)
		var a2 := Army.new()
		a2._politics = p2
		a2.types = army.types
		a2.player = 1
		for u in _copies(army, p2):
			a2.units.append(u)
		var d2 := Diplomacy.new()
		var c2 := Combat.new()
		c2.setup(world, p2, a2)
		d2.setup(p2, a2, c2)
		var state := {"day": 0, "warning": -1}
		d2.message.connect(func(text: String, _tone: String) -> void:
				if "gathering troops" in text and state.warning < 0:
					state.warning = state.day)
		var count := [0]
		d2.wars_changed.connect(func() -> void: count[0] += 1)
		for day in 365 * 3:
			state.day = day
			d2._day += 1
			d2._carry_out_plans()
			if d2._day % 30 == 0:
				d2._ai_diplomacy()
			if not d2.enemies_of(1).is_empty():
				starts.append(day)
				if state.warning >= 0 and state.warning <= day - 10:
					warned += 1
				if day < 180:
					early += 1
				break
		wars += count[0]
	print("      in 10 games of up to 3 years the player was attacked in %d, on days %s; %d wars and peaces in all" % [
			starts.size(), str(starts), wars])
	_check(early == 0, "never in the first half year")
	_check(starts.size() >= 2, "computer countries do attack the player")
	_check(warned == starts.size(), "and there is always a warning first")

	# --- an attack is called off when it no longer looks worthwhile, and a
	# weary enemy offers peace, which it then keeps to
	var diplomacy := Diplomacy.new()
	diplomacy.setup(politics, army, combat)
	diplomacy._relations[Vector2i(1, 3)] = 80.0
	diplomacy._plans[3] = 0
	diplomacy._carry_out_plans()
	_check(not politics.at_war(1, 3), "a friendly country calls its attack off")
	diplomacy._relations[Vector2i(1, 3)] = -100.0
	diplomacy._plans[3] = 0
	diplomacy._carry_out_plans()
	_check(politics.at_war(1, 3), "a hostile one attacks")
	politics.countries[3].weariness = 7.0
	for i in 30:
		diplomacy._offer_peace()
	_check(diplomacy.peace_offers.has(3), "a weary enemy offers peace")
	_check(diplomacy.offer_peace(3) and not politics.at_war(1, 3), "and accepts it at once")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


## Every country's field army at full strength.
func _copies(army: Army, politics: PoliticalMap) -> Array[Unit]:
	var out: Array[Unit] = []
	for c in politics.country_list():
		for kind: String in ["infantry", "infantry", "cavalry", "artillery"]:
			out.append(army.types.make(kind, c.id, kind, c.capital_position))
	return out


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
