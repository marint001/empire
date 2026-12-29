## Measures how long each part of the game takes in a ready-made situation, as it
## runs in the real game (work on other threads is not waited for):
##   godot --headless --path . --script res://tests/bench_situation.gd -- late_game 0.5
## The last number: so many game days.
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var situation := Situations.find(args[0] if args.size() > 0 else "late_game")
	var days := args[1].to_float() if args.size() > 1 else 0.5
	MapPlan.use(situation.get("map", MapPlan.USUAL))
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var parts: Dictionary = game.parts
	parts.army.player = Situations.country_named(parts.politics, situation.country)
	Starts.apply(Starts.find(situation.start), parts)
	parts.army_ai.alerts.assign(parts.army.player)
	Situations.new(parts, Sandbox.new(parts)).make(situation)
	var names: Array[String] = ["routes", "army", "combat", "army_ai", "diplomacy", "economy", "supply", "works"]
	var total := {}
	var worst := {}
	var when := {}
	for part in names:
		total[part] = 0.0
		worst[part] = 0.0
	var steps := roundi(days * 288.0 / 0.02)
	var began := Time.get_ticks_usec()
	for i in steps:
		for part in names:
			var t0 := Time.get_ticks_usec()
			if part == "routes":
				if i % 25 == 0:
					parts.army.collect_routes()
			else:
				parts[part].step(0.02)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			total[part] += ms
			if ms > worst[part]:
				worst[part] = ms
				when[part] = i
		if Time.get_ticks_usec() - began > 50.0e6:
			steps = i + 1
			break
	print("%d units, %.2f days in %.1f s: %.0fx at most" % [parts.army.units.size(), steps * 0.02 / 288.0,
			(Time.get_ticks_usec() - began) / 1.0e6, steps * 0.02 / ((Time.get_ticks_usec() - began) / 1.0e6)])
	for part in names:
		print("  %-10s %8.3f ms per sim second, worst step %7.1f ms (step %d)" % [part, total[part] / (steps * 0.02), worst[part], when.get(part, 0)])
	game.finish()
	quit()
