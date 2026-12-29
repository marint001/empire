## Measures the stutter when the player orders everybody to attack in the late
## game (quick test with 10,000 units): the order itself, and the hour after it.
##   godot --headless --path . --script res://tests/bench_attack.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")


func _initialize() -> void:
	var situation := Situations.find("late_game")
	MapPlan.use(situation.get("map", MapPlan.USUAL))
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var parts: Dictionary = game.parts
	parts.army.player = Situations.country_named(parts.politics, situation.country)
	Starts.apply(Starts.find(situation.start), parts)
	parts.army_ai.alerts.assign(parts.army.player)
	Situations.new(parts, Sandbox.new(parts)).make(situation)
	_steps(parts, 24.0, "before the order")
	for level in [Alerts.Level.ATTACK, Alerts.Level.FULL, Alerts.Level.ATTACK]:
		var t0 := Time.get_ticks_usec()
		parts.army_ai.alerts.set_level(parts.army.player, "land", level)
		print("alert level %d: the order itself %.1f ms" % [level, (Time.get_ticks_usec() - t0) / 1000.0])
		_steps(parts, 24.0, "the two hours after it")
	# All ground units of the player at once: a right-click on the enemy's
	# capital, and one on an enemy unit.
	var army: Army = parts.army
	var own := army.of_side(army.player).filter(func(u: Unit) -> bool: return u.mobile and u.domain == "land")
	var foe := Situations.country_named(parts.politics, situation.foe)
	var t1 := Time.get_ticks_usec()
	var why := army.order_group(own, parts.politics.capital_of(foe).position)
	print("%d units to the enemy's capital: %.1f ms %s" % [own.size(), (Time.get_ticks_usec() - t1) / 1000.0, why])
	_steps(parts, 24.0, "the two hours after it")
	var enemy: Unit = army.of_side(foe).filter(func(u: Unit) -> bool: return u.mobile and u.domain == "land" and u.alive)[0]
	t1 = Time.get_ticks_usec()
	for u: Unit in own:
		if u.alive and u.fights():
			why = army.order_attack(u, enemy)
	print("all attack one unit: %.1f ms %s" % [(Time.get_ticks_usec() - t1) / 1000.0, why])
	_steps(parts, 24.0, "the two hours after it")
	game.finish()
	quit()


func _steps(parts: Dictionary, seconds: float, what: String) -> void:
	var worst := {}
	var longest := 0.0
	for i in roundi(seconds / 0.02):
		var step := 0.0
		for part: String in ["routes", "army", "combat", "army_ai", "diplomacy", "economy", "supply", "works"]:
			var t0 := Time.get_ticks_usec()
			if part == "routes":
				parts.army.collect_routes(3.0)
			else:
				parts[part].step(0.02)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			step += ms
			worst[part] = maxf(worst.get(part, 0.0), snappedf(ms, 0.1))
		longest = maxf(longest, step)
		OS.delay_usec(300)  # as in a real game, other threads get a moment
	print("  %s: longest step %.1f ms  %s" % [what, longest, worst])
