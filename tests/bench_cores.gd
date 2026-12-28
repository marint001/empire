## Does work get faster on more cores? Route searches in C++, on today's map and
## on one as big as Earth (32 km cells), on 1 to all threads of this computer.
##   godot --headless --path . --script res://tests/bench_cores.gd
extends SceneTree

const EARTH := Vector2i(1252, 488)


func _initialize() -> void:
	var native := MovementGrid.native
	if native == null:
		print("The C++ library is missing (bash native/build.sh).")
		quit(1)
		return
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	var jobs: Array = []
	for u: Unit in army.units.filter(func(q: Unit) -> bool: return q.mobile):
		for city in politics.cities:
			if city.owner == u.side:
				jobs.append([MovementGrid.cell_at(u.position), MovementGrid.cell_at(city.position), army._cost_table(u), army._lanes_for(u.side)])
	_run("routes, today's map", 6000, func(i: int) -> void:
			var j: Array = jobs[i % jobs.size()]
			Pathfinder.find(j[0], j[1], j[2], j[3]))
	var supplies: Array = []
	for c in politics.country_list():
		var depots := {}
		for city in politics.cities:
			if city.owner == c.id:
				depots[MovementGrid.cell_at(city.position)] = 0.0
		supplies.append([depots, army.supply_costs(c.id, depots.keys())])
	_run("supply of a country, today's map", 1200, func(i: int) -> void:
			MovementGrid.spread(supplies[i % 8][0], supplies[i % 8][1], 0, 0))
	# An Earth of nothing but land: worse than the real one.
	var open := PackedFloat32Array()
	open.resize(EARTH.x * EARTH.y)
	open.fill(0.2)
	var none := PackedFloat32Array()
	var ways := PackedInt32Array()
	_run("whole Earth (610,976 cells)", 48, func(i: int) -> void:
			native.spread({i * 5003: 0.0}, open, none, none, ways, EARTH, 32.0, 0, 0, false, {}))
	_run("80 cells around, on Earth", 480, func(i: int) -> void:
			var at := EARTH.x * 200 + i
			native.find(at, at + 5, open, none, none, ways, EARTH, 32.0, 40, {}))
	quit()


func _run(what: String, count: int, work: Callable) -> void:
	var line := "%-34s" % what
	var one := 0.0
	var threads := PackedInt32Array([1, 2, 4, 8, 16, OS.get_processor_count()])
	for n in threads:
		var best := INF
		for k in 3:
			var t0 := Time.get_ticks_usec()
			WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, count, n, true))
			best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
		if n == 1:
			one = best
			line += "%.3f ms each;" % (one / count)
		line += "  %d: %.1fx" % [n, one / best]
	print(line)
