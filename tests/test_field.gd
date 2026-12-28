## Checks the C++ side of the war (WarField) against plain, slow versions of
## the same rules written here: who sees what, who is near whom, who fires at
## whom, which land is taken, and that marching on all cores at once gives the
## same as one unit after the other.
##   godot --headless --path . --script res://tests/test_field.gd
extends SceneTree

const COUNT := 1500  # more than one thread takes at a time (WarField.GRAIN)
const SIDES := 5
const KINDS := ["infantry", "cavalry", "artillery", "artillery_precision", "fort", "balloon"]

var world := WorldMap.new()
var politics := PoliticalMap.new()
var army := Army.new()
var combat := Combat.new()
var rng := RandomNumberGenerator.new()
var _failed := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	_failed += int(not ok)


func _initialize() -> void:
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	combat.setup(world, politics, army)
	rng.seed = 12
	for pair: Array in [[1, 2], [2, 3], [1, 4]]:
		politics.set_war(pair[0], pair[1], true)
	# A crowd, partly on both sides of the join of the map.
	for i in COUNT:
		var at := Globe.wrap(Vector2(rng.randf_range(-300, 300), rng.randf_range(900, 1300)))
		if i % 3 == 0:
			at = Vector2(rng.randf_range(1400, 1900), rng.randf_range(700, 1200))
		var kind: String = KINDS[i % KINDS.size()]
		var u := army.add_fixed(kind, 1 + i % SIDES, "Post %d" % i, at) if kind in ["fort", "balloon"] \
				else army.add_unit(kind, 1 + i % SIDES, at)
		u.strength = rng.randf_range(20, 100)
		if i % 47 == 0:
			u.alive = false
		if i % 70 == 0:
			u.flying = true
	army.look_again()
	combat.scan_contacts()
	_test_sight()
	_test_contacts()
	_test_capture()
	_test_march()
	_test_lists()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


func _sees(sensors: Array, p: Vector2) -> bool:
	for s: Array in sensors:
		if Globe.distance_squared(s[0], p) <= s[1] * s[1]:
			return true
	return false


func _test_sight() -> void:
	var wrong := 0
	var seen := 0
	for side in range(1, SIDES + 1):
		var sensors := army.sensors(side)
		for i in 250:
			var p := Globe.wrap(Vector2(rng.randf_range(-400, 400), rng.randf_range(800, 1400)))
			var expected := _sees(sensors, p)
			seen += int(expected)
			wrong += int(expected != combat.sees(side, p))
	_check(wrong == 0 and seen > 100 and seen < 1150, "sight: %d places, %d of them seen, %d wrong" % [SIDES * 250, seen, wrong])


func _test_contacts() -> void:
	var sensors := {}
	for side in range(1, SIDES + 1):
		sensors[side] = army.sensors(side)
	var wrong_foes := 0
	var wrong_threats := 0
	var wrong_targets := 0
	var foes := 0
	var targets := 0
	for u in army.units:
		if not u.alive or not (u.fights() or u.captures):
			continue
		var near := {}
		var threats := {}
		var nearest: Unit = null
		var best := u.range_km
		var reach := maxf(u.range_km, army.types.capture_blocked_km) + Combat.CONTACT_MARGIN_KM
		for q in army.units:
			if not q.alive or q.flying or not politics.at_war(u.side, q.side):
				continue
			var way := Globe.delta(u.position, q.position)
			var d := way.length()
			if maxf(absf(way.x), absf(way.y)) < reach:
				near[q] = true
			if d > maxf(best, Combat.THREAT_KM) or not _sees(sensors[u.side], q.position):
				continue
			if q.fights() and d < Combat.THREAT_KM:
				threats[q] = true
			if d <= best:
				best = d
				nearest = q
		foes += near.size()
		targets += int(nearest != null)
		wrong_foes += int(not _same(army.field.foes_near(u), near))
		wrong_threats += int(not _same(combat.threats(u), threats))
		wrong_targets += int(army.field.pick_target(u) != nearest)
	_check(wrong_foes == 0 and foes > 1000, "contacts: %d enemies near units, %d units wrong" % [foes, wrong_foes])
	_check(wrong_threats == 0, "threats: %d units wrong" % wrong_threats)
	_check(wrong_targets == 0 and targets > 100, "targets: %d units have one, %d wrong" % [targets, wrong_targets])


func _same(list: Array, expected: Dictionary) -> bool:
	return list.size() == expected.size() and list.all(func(u: Unit) -> bool: return expected.has(u))


func _test_capture() -> void:
	var taken := army.field.captures(politics.owner, army.types.capture_km, army.types.capture_blocked_km)
	var got := {}
	for i in range(0, taken.size(), 2):
		got[taken[i]] = taken[i + 1]
	var wrong := 0
	var hexes := 0
	for u in army.units:
		var expected := PackedInt32Array()
		if u.alive and u.captures and politics.is_at_war(u.side) and not army.units.any(func(q: Unit) -> bool:
				return q.alive and not q.flying and q.mobile and q.fights() and politics.at_war(q.side, u.side) \
						and Globe.distance(q.position, u.position) < army.types.capture_blocked_km):
			var here := HexGrid.hex_at(u.position.x, u.position.y)
			for row in range(HexGrid.row_of(here) - 3, HexGrid.row_of(here) + 4):
				for col in range(HexGrid.col_of(here) - 3, HexGrid.col_of(here) + 4):
					var h := row * HexGrid.COLS + posmod(col, HexGrid.COLS)
					if Globe.distance(HexGrid.center(h), u.position) < army.types.capture_km \
							and politics.owner[h] > 0 and politics.at_war(politics.owner[h], u.side):
						expected.append(h)
		expected.sort()
		hexes += expected.size()
		var mine: PackedInt32Array = got.get(u, PackedInt32Array())
		mine.sort()
		wrong += int(mine != expected)
	_check(wrong == 0 and hexes > 0, "capture: %d hexes, %d units wrong" % [hexes, wrong])


func _test_march() -> void:
	var walkers := army.units.filter(func(u: Unit) -> bool: return u.mobile and u.alive)
	var before := {}
	for u: Unit in walkers:
		before[u] = u.position
		u.fuel_km = 300.0
	var results: Array = []
	for at_once: bool in [true, false]:
		var dice := RandomNumberGenerator.new()
		dice.seed = 4
		for u: Unit in walkers:
			u.position = before[u]
			u.fuel = 50.0
			u.facing = 1
			u.faced_at = -1.0e9
			u.wait_hours = 0.0
			var points := PackedVector2Array()
			var at := u.position
			for k in 6:
				at = Globe.wrap(at + Vector2(dice.randf_range(-4, 4), dice.randf_range(-4, 4)))
				points.append(at)
			u.set_route(points, PackedByteArray([0, 0, 0, 1, 1, 0]), PackedFloat32Array([0, 30, 0, 0, 0, 0]))
		var events := 0
		for k in 40:
			if at_once:
				events += army.field.march(0.25, 1000.0 + k).size() / 2
			else:
				for u: Unit in walkers:
					events += int(army.field.march_one(u, 0.25, 1000.0 + k) != WarField.NOTHING)
		var state := [events]
		for u: Unit in walkers:
			state.append([u.position, u.fuel, u.path, u.facing, u.wait_hours])
		results.append(state)
	_check(results[0] == results[1] and results[0][0] > walkers.size(), "marching together or one by one ends the same (%d units, %d came to a port or their goal)" % [
			walkers.size(), results[0][0]])


func _test_lists() -> void:
	var dead := army.units.filter(func(u: Unit) -> bool: return not u.alive)
	var left := army.units.filter(func(u: Unit) -> bool: return u.alive)
	var told: Array[Unit] = []
	army.unit_removed.connect(func(u: Unit) -> void: told.append(u))
	var before := army.of_side(2).size()  # (the lists are made now, and then kept up)
	army.remove_dead()
	_check(army.units == left and told == dead and not dead.is_empty(), "%d destroyed units are off the map, the others keep their order" % dead.size())
	var right := army.of_side(2).size() < before
	for side in range(1, politics.countries.size()):
		right = right and army.of_side(side) == left.filter(func(u: Unit) -> bool: return u.side == side)
	_check(right, "each country's own list is right too")
	_check(left.all(func(u: Unit) -> bool: return army.unit_by_id(u.id) == u) and army.unit_by_id(-5) == null, "units are found by their number")
