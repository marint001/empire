## Speed check: several wars at once for 20 game days.
##   godot --headless --path . --script res://tests/bench_war.gd
extends SceneTree
func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	var combat := Combat.new()
	combat.setup(world, politics, army)
	var diplomacy := Diplomacy.new()
	diplomacy.setup(politics, army, combat)
	var ai := ArmyAI.new()
	ai.setup(politics, army, combat)
	army.player = 1
	diplomacy.declare_war(2, 3)
	diplomacy.declare_war(5, 6)
	diplomacy.declare_war(4, 6)
	diplomacy.declare_war(1, 2)
	var started := Time.get_ticks_msec()
	var worst := 0
	for day in 20:
		var t0 := Time.get_ticks_msec()
		for i in 14400:  # one game day of fixed steps
			army.step(0.02); combat.step(0.02); ai.step(0.02); diplomacy.step(0.02)
			if i % 25 == 0:
				army.collect_routes()
		worst = maxi(worst, Time.get_ticks_msec() - t0)
	var ms := Time.get_ticks_msec() - started
	print("20 game days with 4 wars: %.1f s, %.1f ms per sim second (10x speed uses %.0f%% of one core), slowest day %d ms" % [
			ms / 1000.0, ms / (20.0 * 288.0), ms / (20.0 * 288.0) * 10.0 / 10.0, worst])
	for c in politics.country_list():
		print("  %-16s %3d%% land  %s  weariness %.1f" % [c.name, roundi(c.land_share() * 100), "SURRENDERED" if c.surrendered else "", c.weariness])
	print("  units left: %d" % army.units.size())
	quit()
