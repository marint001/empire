## Fight check: do units march back and forth or keep turning round, and how
## long do battles last? Four wars at once, with the computer generals.
##   godot --headless --path . --script res://tests/bench_fights.gd -- [game days] [seed]
## It prints, for the whole run: how often a marching unit turned back (and what
## it was doing before and after), how often pictures flipped left to right,
## how long units that met the enemy lasted, and what the wars led to.
extends SceneTree

const DAY := 288.0
const STEP := 0.1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var days := args[0].to_int() if args.size() > 0 else 40
	seed(args[1].to_int() if args.size() > 1 else 1)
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
	ai._rng.seed = randi()
	var economy := Economy.new()
	economy.setup(world, politics, army)
	combat.economy = economy
	var supply := Supply.new()
	supply.setup(politics, army, economy)
	combat.supply = supply
	army.player = 1
	for pair: Array in [[2, 3], [5, 6], [4, 6], [1, 2]]:
		diplomacy.declare_war(pair[0], pair[1])
	var land := {}
	for c in politics.country_list():
		land[c.id] = c.land
	var start_units := army.units.filter(func(u: Unit) -> bool: return u.mobile).size()
	var lost := [0]
	var beaten := {}       # units falling back now
	var fell_back := [0]   # how often a unit fell back, and how many died doing it
	var caught := [0]
	army.unit_removed.connect(func(u: Unit) -> void:
			lost[0] += 1
			if beaten.has(u):
				caught[0] += 1)

	var heading := {}      # unit -> the way it last marched
	var doing := {}        # unit -> what it did then
	var facing := {}
	var last_turn := {}    # unit -> when it last turned back
	var fight_began := {}  # unit -> [sim time its fight began, strength]
	var lengths := []      # days until a fighting unit was below 35 or gone
	var turned := {}
	var turns := 0
	var quick := 0
	var flips := 0
	var unit_days := 0.0
	for i in roundi(days * DAY / STEP):
		army.step(STEP)
		combat.step(STEP)
		ai.step(STEP)
		diplomacy.step(STEP)
		economy.step(STEP)
		supply.step(STEP)
		if i % 5 == 0:
			army.collect_routes()
		if i % 5 != 4:
			continue
		for u in army.units:
			if not u.mobile or not politics.wars.keys().any(func(p: Vector2i) -> bool: return u.side in [p.x, p.y]):
				continue
			unit_days += 0.5 / DAY
			if u.recovering and not beaten.has(u):
				beaten[u] = true
				fell_back[0] += 1
			elif not u.recovering:
				beaten.erase(u)
			if facing.get(u, u.facing) != u.facing:
				flips += 1
			facing[u] = u.facing
			if army.time - u.last_hit < 1.0 and u.strength > 60.0 and not fight_began.has(u):
				fight_began[u] = army.time
			elif fight_began.has(u) and (u.strength < 35.0 or not u.alive):
				lengths.append((army.time - fight_began[u]) / DAY)
				fight_began.erase(u)
			elif fight_began.has(u) and army.time - u.last_hit > DAY:
				fight_began.erase(u)
			var way := Globe.delta(u.previous_position, u.position)
			if way.length() < 0.05:
				continue
			var now := _doing(u)
			if heading.has(u) and (heading[u] as Vector2).dot(way.normalized()) < -0.5:
				turns += 1
				var what := "%s -> %s" % [doing[u], now]
				turned[what] = turned.get(what, 0) + 1
				if army.time - last_turn.get(u, -1.0e9) < DAY:
					quick += 1
				last_turn[u] = army.time
			heading[u] = way.normalized()
			doing[u] = now
	var mean := 0.0
	for x: float in lengths:
		mean += x / lengths.size()
	print("%d days, %d field units, %d lost" % [days, start_units, lost[0]])
	print("  turned back %.2f times per unit and week; %d of %d within a day of the last time" % [
			turns / unit_days * 7.0, quick, turns])
	print("  pictures flipped %.2f times per unit and week" % (flips / unit_days * 7.0))
	print("  fights until a side was beaten: %d, on average %.1f days" % [lengths.size(), mean])
	print("  beaten units that fell back: %d, destroyed before they got away: %d" % [fell_back[0], caught[0]])
	var moved := 0.0
	for c in politics.country_list():
		moved = maxf(moved, absf(c.land - land[c.id]) / land[c.id])
	print("  biggest change of land: %.0f%%" % (moved * 100.0))
	for c in politics.country_list():
		var e := economy.of(c.id)
		print("  %-16s reserve %6d, wounded %6d, killed %6d, treasury %s%s" % [c.name, e.reserve, e.wounded, e.killed,
				CountryEconomy.money(e.treasury), "  (surrendered)" if c.surrendered else ""])
	var reasons := turned.keys()
	reasons.sort_custom(func(a: String, b: String) -> bool: return turned[a] > turned[b])
	for what: String in reasons.slice(0, 9):
		print("    %4d  %s" % [turned[what], what])
	army.pathfinder.wait_all()
	supply.finish()
	combat.finish()
	quit()


static func _doing(u: Unit) -> String:
	if u.recovering:
		return "falling back"
	if u.resupplying:
		return "resupplying"
	if u.target != null:
		return "helping" if u.helping != null else "attacking"
	if u.helping != null:
		return "helping"
	return "home" if Globe.distance(u.destination, u.home) < 1.0 else "marching"
