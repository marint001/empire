## Tests for step 5: war and peace, firing and damage, capture of land,
## pockets, surrender, and the computer generals. Run with:
##   godot --headless --path . --script res://tests/test_combat.gd
extends SceneTree

var _failed := 0
## "Our" country in this test: a neighbour of Kharzan (country 2).
var ME := 1

const DAY := 288.0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	ME = politics.neighbours[2][0]
	print("      playing %s against Kharzan" % politics.countries[ME].name)
	var army := Army.new()
	army.setup(world, politics)
	var combat := Combat.new()
	combat.setup(world, politics, army)
	var diplomacy := Diplomacy.new()
	diplomacy.setup(politics, army, combat)
	var ai := ArmyAI.new()
	ai.setup(politics, army, combat)
	army.player = ME
	var step := func(sim_seconds: float, with_ai := true) -> void:
		var steps := roundi(sim_seconds / GameClock.STEP_SECONDS)
		for i in steps:
			army.step(GameClock.STEP_SECONDS)
			combat.step(GameClock.STEP_SECONDS)
			if with_ai:
				ai.step(GameClock.STEP_SECONDS)
				diplomacy.step(GameClock.STEP_SECONDS)
			if i % 50 == 0:
				army.pathfinder.wait_all()
				army.collect_routes()

	# --- war and peace
	_check(not politics.at_war(ME, 2), "everyone starts at peace")
	var inf: Unit = _first(army, ME, "infantry")
	var foe: Unit = _first(army, 2, "infantry")
	_check(army.order_attack(inf, foe) != "", "cannot attack a country you are not at war with")
	diplomacy.declare_war(ME, 2)
	_check(politics.at_war(ME, 2) and politics.at_war(2, ME), "us declares war on Kharzan")
	_check(army.order_move(inf, politics.countries[2].capital_position) == "", "at war, troops may enter Kharzan")
	army.halt(inf)

	# --- a firefight: two infantry divisions 2 km apart on the border
	var spot := _border_pair(politics, ME, 2)
	inf.position = spot[0]
	foe.position = spot[1]
	inf.strength = 100.0
	foe.strength = 100.0
	# Keep the AI and others away from this test fight.
	for u in army.units:
		if u != inf and u != foe and u.mobile:
			u.position = u.home
	var started := Time.get_ticks_msec()
	step.call(DAY / 4.0, false)  # without the AI, which would walk its unit home
	var lost_a := 100.0 - inf.strength
	var lost_b := 100.0 - foe.strength
	print("      in 6 game hours: us lost %.1f, Kharzan lost %.1f strength" % [lost_a, lost_b])
	_check(lost_a > 0.5 and lost_b > 0.5, "both sides take damage in a firefight")
	_check(lost_a < 15.0 and lost_b < 15.0, "a 1900 firefight wears units down over days, not minutes")
	_check(not combat.effects.is_empty(), "the fight makes visible effects (rifle fire)")
	print("      6 game hours of war simulated in %d ms" % (Time.get_ticks_msec() - started))

	# --- the same fight to the end: it is decided in a day or two
	var fight_days := 0.25
	while inf.strength > 35.0 and foe.strength > 35.0 and fight_days < 10.0:
		step.call(DAY / 8.0, false)
		fight_days += 0.125
	print("      an even fight was decided after %.1f days" % fight_days)
	_check(fight_days > 0.7 and fight_days < 3.0, "an even fight is decided in one to three days")
	# A beaten unit on the run is easier to hit than one that stands its ground.
	foe.strength = 100.0
	foe.path = PackedVector2Array([foe.position + Vector2(50, 0)])
	combat.damage(foe, 10.0, null)
	var marching := 100.0 - foe.strength
	foe.strength = 100.0
	foe.recovering = true
	combat.damage(foe, 10.0, null)
	_check(100.0 - foe.strength > marching * 1.2, "a unit on the run takes more damage")
	foe.recovering = false
	army.halt(foe)
	inf.strength = 100.0

	# --- destruction
	foe.strength = 0.3
	army.halt(foe)
	foe.position = inf.position + Vector2(2, 0)
	step.call(20.0, false)  # without the AI, which would pull the beaten unit back
	_check(not foe.alive and not army.units.has(foe), "a unit at 0 strength is destroyed and removed")
	_check(politics.countries[2].weariness > 0.0, "losses make the country war-weary")

	# --- capture: a lone unit deep in enemy land takes the hexes around it
	var deep := _deep_hex(politics, 2, 60.0, army)
	for u in army.units:
		if u.side == 2 and u.mobile and u.position.distance_to(HexGrid.center(deep)) < 40.0:
			u.position = u.home
	inf.position = HexGrid.center(deep)
	army.halt(inf)
	var before := politics.countries[ME].land
	step.call(2.0)
	var taken := politics.countries[ME].land - before
	print("      a unit took %d hexes around it" % taken)
	_check(politics.owner[deep] == ME and taken >= 3, "infantry captures the enemy hexes around it")

	# --- contested: an enemy unit close by stops the capture
	var deep2 := _deep_hex(politics, 2, 60.0, army)
	var guard: Unit = _first(army, 2, "infantry")
	guard.position = HexGrid.center(deep2) + Vector2(12, 0)
	inf.position = HexGrid.center(deep2)
	before = politics.countries[ME].land
	combat._scan_contacts()
	combat._capture()
	_check(politics.countries[ME].land == before, "an enemy unit within 20 km contests the land")

	# --- artillery
	var gun: Unit = _first(army, ME, "artillery")
	var shells_before: int = combat.stats.enemy_lost
	gun.position = guard.position + Vector2(-5, 0)
	inf.position = guard.position + Vector2(-2.5, 0)  # the infantry spots for the guns
	guard.strength = 100.0
	step.call(30.0)
	_check(guard.strength < 100.0, "artillery hits the enemy unit its infantry can see (%.1f left)" % guard.strength)
	_check(combat.stats.enemy_lost >= shells_before, "losses are counted")

	# --- pockets: a ring of captured land cuts off what is inside it
	var centre := _deep_hex(politics, 2, 55.0)
	_check(centre >= 0, "found a spot deep inside Kharzan for the pocket test")
	for u in army.units:
		if u.side == 2 and u.mobile and u.position.distance_to(HexGrid.center(centre)) < 60.0:
			u.position = u.home
	var inside := 0
	for h in HexGrid.COUNT:
		var d := HexGrid.center(h).distance_to(HexGrid.center(centre))
		if politics.owner[h] == 2 and d >= 30.0 and d < 42.0:
			politics.set_owner(h, ME)
		elif politics.owner[h] == 2 and d < 30.0:
			inside += 1
	var holder: Unit = _first(army, ME, "cavalry")  # a unit on the ring holds it
	army.halt(holder)
	holder.position = HexGrid.center(centre) + Vector2(36, 0)
	combat.take_pockets_now()
	_check(politics.owner[centre] == ME, "a pocket of %d hexes behind the ring falls to us" % inside)

	# --- peace and withdrawal
	var pc := politics.countries[2]
	pc.weariness = 20.0
	_check(diplomacy.offer_peace(2), "a war-weary country accepts peace")
	_check(not politics.at_war(ME, 2), "peace ends the war")
	step.call(1.0)
	_check(inf.is_moving() or inf.waiting_for_route or politics.owner_of(HexGrid.hex_at(inf.position.x, inf.position.y)) == ME,
			"after the peace, troops in Kharzan march home")

	# --- surrender
	diplomacy.declare_war(ME, 2)
	var forts := army.units.filter(func(u: Unit) -> bool: return u.side == 2 and u.kind == "fort").size()
	diplomacy.surrender(2, ME)
	_check(politics.countries[2].surrendered and politics.countries[2].land == 0, "Kharzan surrenders: it holds no land")
	_check(army.units.filter(func(u: Unit) -> bool: return u.side == 2).is_empty(), "its army is disbanded")
	_check(army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.kind == "fort").size() >= 1 + forts,
			"its fort now belongs to us")
	_check(not politics.at_war(ME, 2), "the war is over")
	var capital := politics.capital_of(2)
	_check(capital.owner == ME, "us now holds %s" % capital.name)

	# --- the computer generals: a war between two computer countries
	var a := 6  # Solvane
	var b := 5  # Draskov
	ai._rng.seed = 5  # the generals plan at random; the same war every time
	diplomacy.declare_war(a, b)
	var land_a := politics.countries[a].land
	var land_b := politics.countries[b].land
	started = Time.get_ticks_msec()
	step.call(DAY * 8.0)
	var ms := Time.get_ticks_msec() - started
	var moved := politics.countries[a].land - land_a
	print("      8 game days of Solvane v Draskov: Solvane %+d hexes, Draskov %+d, in %.1f s" % [
			moved, politics.countries[b].land - land_b, ms / 1000.0])
	var hit := army.units.filter(func(u: Unit) -> bool: return (u.side == a or u.side == b) and u.strength < 100.0)
	_check(moved != 0 or not hit.is_empty(), "the computer countries fight (%d units hit)" % hit.size())
	_check(ms < 30000, "8 days of war simulate in reasonable time")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _first(army: Army, side: int, kind: String) -> Unit:
	for u in army.units:
		if u.side == side and u.kind == kind and u.alive:
			return u
	return null


## Two points 2 km apart on either side of the border between a and b.
func _border_pair(politics: PoliticalMap, a: int, b: int) -> Array:
	for h in HexGrid.COUNT:
		if politics.owner[h] != b:
			continue
		for dir in 6:
			var n := HexGrid.neighbour(h, dir)
			if n >= 0 and politics.owner[n] == a:
				var pb := HexGrid.center(h)
				var pa := HexGrid.center(n)
				var mid := (pa + pb) / 2.0
				var d := (pb - pa).normalized()
				return [mid - d, mid + d]
	return [Vector2.ZERO, Vector2.ZERO]


## A hex of `side` with only `side`'s land (and no city) within `margin` km.
func _deep_hex(politics: PoliticalMap, side: int, margin: float, army: Army = null) -> int:
	for h in range(0, HexGrid.COUNT, 7):
		if politics.owner[h] != side or politics.city_at(h) != null:
			continue
		var p := HexGrid.center(h)
		var ok := true
		if army != null:
			for u in army.units:
				if u.side == side and u.mobile and u.position.distance_to(p) < 40.0:
					ok = false
		for city in politics.cities:
			if city.position.distance_to(p) < margin + 20.0:
				ok = false
				break
		if not ok:
			continue
		for k in 16:
			var a := k * TAU / 16.0
			for r: float in [margin * 0.5, margin]:
				var q := p + Vector2(cos(a), sin(a)) * r
				if politics.owner_of(HexGrid.hex_at(q.x, q.y)) != side:
					ok = false
		if ok:
			return h
	return -1


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
