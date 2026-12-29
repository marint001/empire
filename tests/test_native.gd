## Checks that the C++ searches give exactly the same routes as the GDScript
## ones, also when many run at the same time, and shows how much faster they are.
##   godot --headless --path . --script res://tests/test_native.gd
extends SceneTree

const ROUTES := 160
var _failed := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	_failed += int(not ok)


func _initialize() -> void:
	var native := MovementGrid.native
	_check(native != null, "the C++ library is loaded")
	if native == null:
		quit(1)
		return
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	politics.set_war(1, 2, true)
	army.wars_changed()
	# Routes between places all over the map, for every country.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var jobs: Array = []
	var walkers := army.units.filter(func(u: Unit) -> bool: return u.mobile)
	while jobs.size() < ROUTES:
		var u: Unit = walkers[rng.randi_range(0, walkers.size() - 1)]
		var goal := rng.randi_range(0, MovementGrid.COUNT - 1)
		if jobs.size() % 3 > 0:  # most of them to somewhere they may go
			var own := politics.cities.filter(func(c: City) -> bool: return c.owner == u.side)
			goal = MovementGrid.cell_at((own[rng.randi_range(0, own.size() - 1)] as City).position)
		jobs.append([MovementGrid.cell_at(u.position), goal, army._cost_table(u), army._lanes_for(u.side)])
	var native_routes: Array = []
	var t0 := Time.get_ticks_usec()
	for j: Array in jobs:
		native_routes.append(Pathfinder.find(j[0], j[1], j[2], j[3]))
	var fast := Time.get_ticks_usec() - t0
	# On all cores at once: each writes only its own place in the list.
	var at_once: Array = []
	at_once.resize(ROUTES * 20)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(func(i: int) -> void:
			var j: Array = jobs[i % ROUTES]
			at_once[i] = Pathfinder.find(j[0], j[1], j[2], j[3]), at_once.size()))
	var mixed_up := 0
	for i in at_once.size():
		mixed_up += int(at_once[i] != native_routes[i % ROUTES])
	_check(mixed_up == 0, "%d routes at the same time: none got mixed up" % at_once.size())
	var spreads := []
	var stars := []
	for i in 12:
		var j: Array = jobs[i]
		spreads.append(MovementGrid.spread({j[0]: 0.0, j[1]: 1.5}, j[2], 0, 0, false, j[3]))
		spreads.append(MovementGrid.spread({j[0]: 0.0}, j[2], j[0], 9))
		stars.append(MovementGrid.a_star(j[0], j[1], (j[2] as RouteCosts).table(), 0.01))

	MovementGrid.native = null
	var different := 0
	var found := 0
	t0 = Time.get_ticks_usec()
	for i in ROUTES:
		var j: Array = jobs[i]
		var slow_route := Pathfinder.find(j[0], j[1], j[2], j[3])
		different += int(slow_route != native_routes[i])
		found += int(not (slow_route[0] as PackedInt32Array).is_empty())
	var slow := Time.get_ticks_usec() - t0
	_check(different == 0, "%d routes are the same in C++ and GDScript" % ROUTES)
	_check(found > ROUTES / 2 and found < ROUTES, "%d of them reach their goal, the others cannot" % found)
	var same := true
	for i in 12:
		var j: Array = jobs[i]
		same = same and spreads[i * 2] == MovementGrid.spread({j[0]: 0.0, j[1]: 1.5}, j[2], 0, 0, false, j[3])
		same = same and spreads[i * 2 + 1] == MovementGrid.spread({j[0]: 0.0}, j[2], j[0], 9)
		same = same and stars[i] == MovementGrid.a_star(j[0], j[1], (j[2] as RouteCosts).table(), 0.01)
	_check(same, "so are searches from several places, limited ones, and A*")
	MovementGrid.native = native
	print("One route: %.3f ms in GDScript, %.3f ms in C++: %.0f times as fast" % [slow / 1000.0 / ROUTES,
			fast / 1000.0 / ROUTES, float(slow) / fast])
	print("%d checks failed" % _failed)
	quit(1 if _failed else 0)
