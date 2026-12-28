## Late game check: a big war with many units. How long does each part of the
## simulation take, and does it still play exactly the same?
##   godot --headless --path . --script res://tests/bench_late.gd -- [army size factor] [game days] [profile] [air]
##   ... -- 95 1     about 4,000 units     ... -- 700 0.2 profile     about 30,000 units
## A factor of 20 gives about 840 units. All chance is seeded and work on other
## threads is waited for, so the same code always prints the same fingerprints.
## After a change that should only make things faster, they must not change.
## "air" gives the six countries at war 40 aircraft units and 6 air-defence units each.
## "profile" also times the inner parts of combat and the generals at the end.
extends SceneTree

var world := WorldMap.new()
var politics := PoliticalMap.new()
var army := Army.new()
var combat := Combat.new()
var diplomacy := Diplomacy.new()
var ai := ArmyAI.new()
var economy := Economy.new()
var supply := Supply.new()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var factor := args[0].to_int() if args.size() > 0 else 20
	var days := args[1].to_float() if args.size() > 1 else 2.0
	seed(1)
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for u: Unit in army.units.filter(func(q: Unit) -> bool: return q.mobile):
		for k in factor - 1:
			army._add(rng, u.kind, u.side, "%s (%d)" % [u.name, k + 2],
					u.position + Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150)))
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	ai.setup(politics, army, combat)
	economy.setup(world, politics, army)
	combat.economy = economy
	supply.setup(politics, army, economy)
	combat.supply = supply
	army.player = 1
	army.air.setup(politics, army, combat, economy)
	for part: Object in [diplomacy, ai, ai.alerts, economy, economy.production, economy.research, economy.people, army.air]:
		if "_rng" in part:
			part._rng.seed = 11
	for pair: Array in [[2, 3], [5, 6], [4, 6], [1, 2]]:
		diplomacy.declare_war(pair[0], pair[1])
	if args.has("air"):
		_add_aircraft()
	var names := ["army", "combat", "generals", "diplomacy", "economy", "supply"]
	var parts: Array[Callable] = [army.step, combat.step, ai.step, diplomacy.step, economy.step, supply.step]
	var total := PackedInt64Array([0, 0, 0, 0, 0, 0])
	var worst := PackedInt64Array([0, 0, 0, 0, 0, 0])
	print("%d units, %.1f game days, 4 wars" % [army.units.size(), days])
	var steps := roundi(days * 14400)
	for i in steps:
		for k in 6:
			var t0 := Time.get_ticks_usec()
			parts[k].call(0.02)
			var us := Time.get_ticks_usec() - t0
			total[k] += us
			worst[k] = maxi(worst[k], us)
		supply.finish()
		combat.finish()
		if i % 25 == 0:
			army.pathfinder.wait_all()
			army.collect_routes()
		if i % 14400 == 14399:
			print("  day %d: %d units, fingerprint %x" % [(i + 1) / 14400, army.units.size(), fingerprint()])
	if steps % 14400:
		print("  end: %d units, fingerprint %x" % [army.units.size(), fingerprint()])
	var sum := 0
	print("Per sim second, and the worst single step:")
	for k in names.size():
		sum += total[k]
		print("  %-10s %7.3f ms   worst %6.1f ms" % [names[k], total[k] / 1000.0 / (days * 288.0), worst[k] / 1000.0])
	var per := sum / 1000.0 / (days * 288.0)
	print("  %-10s %7.3f ms   at 100x: %.0f%% of one core; fastest possible: %.0fx" % ["all", per, per * 10.0, 1000.0 / per])
	if args.has("profile"):
		profile()
	army.pathfinder.wait_all()
	for u in army.units:  # units that point at each other would never be freed
		u.target = null
		u.firing_at = null
		u.helping = null
		u.old_target = null
	quit()


func _add_aircraft() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	for side in range(1, 7):
		var fields := army.air.airfields(side)
		if fields.is_empty():
			var f := Facility.new()
			f.kind = "airfield"
			f.name = "Airfield %d" % side
			f.owner = side
			f.hex = politics.countries[side].capital_hex
			f.position = HexGrid.center(f.hex)
			f.done = true
			economy.facilities.append(f)
			fields = [f]
		for i in 46:
			var kind: String = "fighter_prop" if i < 20 else "bomber_prop" if i < 35 else "scout_plane" if i < 40 else "aa_gun"
			var base: Facility = fields[i % fields.size()]
			var u := army.add_unit(kind, side, base.position)
			if u.domain == "air":
				u.base = base
			else:
				u.position += Vector2(rng.randf_range(-60, 60), rng.randf_range(-60, 60))


## One number for the state of the whole war.
func fingerprint() -> int:
	var out := PackedStringArray()
	for u in army.units:
		out.append("%d %d %.5f %.5f %.4f %.3f %d %d %s" % [u.id, u.side, u.position.x, u.position.y, u.strength,
				u.ammo, u.target.id if u.target else 0, u.path.size(), u.recovering])
	for c in politics.country_list():
		out.append("%d %.4f %.4f" % [c.land, economy.of(c.id).treasury, economy.of(c.id).approval])
	out.append(str(hash(politics.owner)))
	return "\n".join(out).hash()


func profile() -> void:
	print("Inner parts, one call each:")
	_time("scan contacts (1 a sim s)", combat.scan_contacts)
	_time("repair (1 a sim s)", combat._repair.bind(0.0001))
	_time("capture (1 a sim s)", combat._capture)
	_time("sight, all sides (2 a sim s)", func() -> void:
			army.look_again()
			for c in politics.country_list():
				combat.sees(c.id, Vector2(1000, 1000)))
	_time("player's sight (2 a sim s)", army.update_visibility)
	_time("aircraft (2 a sim s)", army.air.tick.bind(0.5))
	_time("  of it: air defence, scramble", func() -> void:
			army.air._air_defence(army.air._in_air)
			army.air._scramble())
	print("    %d in the air" % army.air._in_air.size())
	var chasers := army.field.chasers(1, army.time, Army.STRAIGHT_KM)
	_time("chase, %d of %d (2 a sim s)" % [chasers.size(), army.units.filter(func(u: Unit) -> bool: return u.target != null).size()],
			func() -> void:
			for u: Unit in chasers:
				army._chase(u))
	_time("march (2 a sim s)", army.field.march.bind(0.04, army.time))
	combat.effects.clear()
	_time("fire (10 a sim s)", func() -> void:
			army.field.fire(0.1, army.time, 1, combat._rng, combat.effects))
	print("    %d things to draw" % combat.effects.size())
	_time("  losses after it", combat._count_losses)
	_time("take pockets", combat.take_pockets)
	var close := army.field.in_contact()
	_time("find targets, %d in contact" % close.size(), func() -> void:
			for u: Unit in close:
				army.field.pick_target(u))
	_time("threats, all units (1 an hour)", func() -> void:
			for u in army.units:
				combat.threats(u))
	_time("economy: a whole day's decisions", economy._daily)
	_time("  of it: recruiting", economy.production.day_passed.bind(7))
	_time("  of it: research", economy.research.day_passed.bind(7))
	for c in politics.country_list():
		_time("economy hour of country %d" % c.id, economy._tick.bind(c.id))
		_time("  research, production", func() -> void:
				economy.production.hour_passed(c.id)
				economy.research.hour_passed(c.id))
	_time("people, one hour", economy.people.hour_passed)
	for c in politics.country_list():
		_time("generals of country %d" % c.id, ai._think.bind(c.id))


func _time(what: String, work: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	work.call()
	print("  %-34s %7.2f ms" % [what, (Time.get_ticks_usec() - t0) / 1000.0])
