## Speed check: how long each part of the simulation takes, and its worst
## single step (a long step is a visible stutter). Four wars at once.
##   godot --headless --path . --script res://tests/bench_war.gd -- [army size factor] [game days] [era of aircraft]
## A factor of 5 stands for a late game with five times the units.
extends SceneTree


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var factor := args[0].to_int() if args.size() > 0 else 1
	var days := args[1].to_int() if args.size() > 1 else 10
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	# More units: copies of the field army, spread out over the country.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for u: Unit in army.units.filter(func(q: Unit) -> bool: return q.mobile):
		for k in factor - 1:
			army._add(rng, u.kind, u.side, "%s (%d)" % [u.name, k + 2],
					u.position + Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150)))
	var combat := Combat.new()
	combat.setup(world, politics, army)
	var diplomacy := Diplomacy.new()
	diplomacy.setup(politics, army, combat)
	var ai := ArmyAI.new()
	ai.setup(politics, army, combat)
	var economy := Economy.new()
	economy.setup(world, politics, army)
	combat.economy = economy
	var supply := Supply.new()
	supply.setup(politics, army, economy)
	combat.supply = supply
	army.player = 1
	army.air.setup(politics, army, combat, economy)
	var era := args[2].to_int() if args.size() > 2 else 0
	if era > 0:
		# Each country gets three units of each sort of aircraft of that era.
		for c in politics.country_list():
			economy.of(c.id).stock.oil = 5000.0
			economy.of(c.id).stock.mil = 5000.0
			for i in 2:
				var field := economy._add(c.id, "airfield", c.cities[i].hex, true)
				for kind in economy.production.unit_kinds("air"):
					if economy.production.era_of(kind) == era:
						for k in 1 + i:
							army.add_unit(kind, c.id, field.position).base = field
	for pair: Array in [[2, 3], [5, 6], [4, 6], [1, 2]]:
		diplomacy.declare_war(pair[0], pair[1])
	var names := ["army", "combat", "generals", "diplomacy", "economy", "supply", "routes"]
	var total := PackedInt64Array([0, 0, 0, 0, 0, 0, 0])
	var worst := PackedInt64Array([0, 0, 0, 0, 0, 0, 0])
	var parts: Array[Callable] = [army.step, combat.step, ai.step, diplomacy.step, economy.step, supply.step]
	for i in days * 14400:
		for k in 6:
			var t0 := Time.get_ticks_usec()
			parts[k].call(0.02)
			var us := Time.get_ticks_usec() - t0
			total[k] += us
			worst[k] = maxi(worst[k], us)
		if i % 25 == 0:
			var t0 := Time.get_ticks_usec()
			army.collect_routes()
			var us := Time.get_ticks_usec() - t0
			total[6] += us
			worst[6] = maxi(worst[6], us)
	var sum := 0
	print("%d units, %d game days, 4 wars. Per sim second, and the worst single step:" % [army.units.size(), days])
	for k in names.size():
		sum += total[k]
		print("  %-10s %6.3f ms   worst %6.1f ms" % [names[k], total[k] / 1000.0 / (days * 288.0), worst[k] / 1000.0])
	var per := sum / 1000.0 / (days * 288.0)
	print("  all        %6.3f ms   (at 100x speed: %.0f%% of one core)" % [per, per * 100.0 / 10.0])
	quit()
