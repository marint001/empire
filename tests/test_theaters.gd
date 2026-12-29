## Tests for theaters and battle zones: how the land is divided, what
## priorities do to the posts of the army, and attacks on a zone.
##   godot --headless --path . --script res://tests/test_theaters.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	_failed += int(not ok)


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var army: Army = game.parts.army
	var politics: PoliticalMap = game.parts.politics
	var ai: ArmyAI = game.parts.army_ai
	var alerts: Alerts = ai.alerts
	var theaters: Theaters = alerts.theaters
	var sandbox := Sandbox.new(game.parts)

	# --- the division
	var names := {}
	for t in theaters.theaters:
		names[t.name] = true
	print("      %s" % ", ".join(names.keys()))
	_check(names.size() == theaters.theaters.size() and names.size() >= 8, "%d theaters, each with its own name" % names.size())
	var zone_names := {}
	var smallest := 1 << 30
	var biggest := 0
	for z in theaters.zones:
		zone_names[z.name] = true
		smallest = mini(smallest, z.hexes.size())
		biggest = maxi(biggest, z.hexes.size())
	_check(zone_names.size() == theaters.zones.size(), "%d battle zones of %d to %d hexes, each with its own name" % [zone_names.size(), smallest, biggest])
	var missing := 0
	for h in HexGrid.COUNT:
		missing += int((politics.owner[h] > 0) != (theaters.zone_of_hex[h] >= 0))
	_check(missing == 0, "all land is in a zone, and no sea")
	var capital := politics.countries[1].capital_position
	_check(theaters.zones[theaters.zone_at(capital)].name == politics.capital_of(1).name, "a zone is named after its biggest town: %s" % politics.capital_of(1).name)

	# --- priorities
	sandbox.set_rule("still", 0, true)
	for id: int in range(2, 9):
		sandbox.set_rule("still", id, true)
	sandbox.set_rule("still", 1, false)
	for i in 60:
		army.add_unit("infantry", 1, capital)
	alerts.set_level(1, "land", Alerts.Level.FULL)
	var foes: PackedInt32Array = politics.neighbours[1]
	# The theater of ours that has most guards now gets none, another one most.
	var guards := func() -> Dictionary:
		var out := {}
		for u in army.of_side(1):
			if u.mobile:
				var zone := theaters.zone_at(u.home)
				var t: int = theaters.zones[zone].theater if zone >= 0 else -1
				out[t] = out.get(t, 0) + 1
		return out
	var before: Dictionary = guards.call()
	print("      guards by theater: %s" % [before])
	var most := -1
	var other := -1
	for t: int in before:
		if most < 0 or before[t] > before[most]:
			most = t
	for t: int in before:
		if t != most and t >= 0 and (other < 0 or before[t] > before[other]):
			other = t
	if other >= 0:
		theaters.set_theater(1, most, Theaters.Priority.NONE)
		alerts.assign(1)
		_check(guards.call().get(most, 0) == 0, "a theater with priority None has no guards any more")
		theaters.set_theater(1, most, Theaters.Priority.MEDIUM)
		theaters.set_theater(1, other, Theaters.Priority.HIGH)
		alerts.assign(1)
		var now: Dictionary = guards.call()
		_check(now[other] > before[other] * 1.4, "one with top priority has more: %d, it was %d" % [now[other], before[other]])
		theaters.clear(1)
	else:
		_check(false, "the player guards two theaters")
	alerts.assign(1)
	_check(guards.call() == before and not theaters.in_use(1), "cleared, all is as it was")

	# A zone with a high priority on the border has more of them; the capital too.
	var home_zone := theaters.zone_at(capital)
	var at_home := func(zone: int) -> int:
		return army.of_side(1).filter(func(u: Unit) -> bool: return u.mobile and theaters.zone_at(u.home) == zone).size()
	theaters.set_zone(1, home_zone, Theaters.Priority.HIGH, Theaters.Focus.BALANCED)
	alerts.assign(1)
	_check(at_home.call(home_zone) >= 1, "a zone inside the country with high priority is guarded too")
	theaters.clear(1)

	# Garrisons, on any alert level.
	var own_zones: Array = []
	for t in theaters.theaters:
		if t.country == 1:
			own_zones.append_array(t.zones)
	var towns: Array = politics.cities.filter(func(c: City) -> bool: return c.owner == 1)
	alerts.set_level(1, "land", Alerts.Level.NONE)
	var in_towns := func() -> int:
		return towns.filter(func(c: City) -> bool:
				return army.of_side(1).filter(func(u: Unit) -> bool: return u.captures and u.home == c.position \
						and u.stance == Unit.Stance.DEFEND).size() == Theaters.GARRISON_UNITS).size()
	_check(in_towns.call() == 0, "no alert: nobody stands guard")
	theaters.set_garrison(1, own_zones, Theaters.Garrison.MOST)
	alerts.assign(1)
	_check(in_towns.call() == towns.size(), "with the most garrisons, two units guard each of the %d towns" % in_towns.call())
	theaters.set_garrison(1, own_zones, Theaters.Garrison.USUAL)
	theaters.set_garrison(1, [home_zone], Theaters.Garrison.CLEARED)
	alerts.assign(1)
	_check(at_home.call(home_zone) == 0, "a zone with all garrisons cleared is empty")
	theaters.clear(1)
	alerts.set_level(1, "land", Alerts.Level.FULL)
	theaters.set_focus(1, own_zones, Theaters.Focus.DEFENSIVE)
	alerts.assign(1)
	var inside := army.of_side(1).filter(func(u: Unit) -> bool: return u.mobile and towns.any(func(c: City) -> bool: return c.position == u.home)).size()
	_check(inside >= towns.size() / 2, "a defensive focus guards towns too: %d units" % inside)
	theaters.clear(1)

	# --- repairs
	var economy: Economy = game.parts.economy
	var bombed: Facility = economy.facilities.filter(func(f: Facility) -> bool: return f.owner == 1 and f.done)[0]
	bombed.strength = 50.0
	theaters.set_repairs(1, [theaters.zone_of_hex[bombed.hex]], false)
	army.air._repair_buildings(1)
	_check(bombed.strength == 50.0, "without repairs a bombed building stays as it is")
	theaters.clear(1)
	var had := economy.of(1).treasury
	army.air._repair_buildings(1)
	_check(bombed.strength > 50.0 and economy.of(1).treasury < had, "with repairs it recovers, and that costs money")

	# --- envoys and spies
	var diplomacy: Diplomacy = game.parts.diplomacy
	var affairs := diplomacy.affairs
	affairs._rng.seed = 4
	var abroad: int = theaters.zones[theaters.zone_at(politics.countries[2].capital_position)].theater
	_check(affairs.countries_in(1, abroad) == ([2] as Array[int]) and affairs.cost(1) == 0.0, "a theater of country 2")
	diplomacy.change_relations(1, 2, -diplomacy.relations(1, 2))
	theaters.set_envoys(1, abroad, 3)
	theaters.set_spies(1, abroad, 3)
	_check(affairs.cost(1) > 0.0 and economy.of(1).gdp > 0.0, "envoys and spies cost $%.2fM a day" % affairs.cost(1))
	affairs._envoys(1)
	_check(diplomacy.relations(1, 2) > 0.3, "envoys make friends")
	var known := economy.of(1).known.size()
	for id: String in economy.research.techs:
		if economy.of(2).known.size() < 60:
			economy.research.learn(2, id)
	var seen := 0
	var caught := false
	for i in 60:
		affairs.day_passed()
		seen += army.eyes_at.size()
		caught = caught or army.eyes_at.is_empty()
	_check(economy.of(1).known.size() > known, "spies brought home %d technologies in 60 days" % (economy.of(1).known.size() - known))
	_check(seen > 50 and caught, "they watched %d places, and were caught at times" % seen)
	affairs._hiding.clear()
	while army.eyes_at.is_empty():
		affairs.day_passed()
	army.look_again()
	_check(army.can_see(1, army.eyes_at[0]), "what they watch can be seen")
	theaters.clear(1)
	affairs.day_passed()
	army.look_again()
	_check(army.eyes_at.is_empty(), "without spies nothing is watched")

	# --- releasing land
	var lost := politics.neighbours[1][0]
	for c: int in politics.neighbours[1]:
		if c != foes[0]:
			lost = c
	var size := politics.countries[lost].land
	sandbox.give_country(lost, 1)
	_check(politics.countries[lost].surrendered and politics.countries[lost].land == 0, "%s is ours" % politics.countries[lost].name)
	var theirs: Array = []
	for t in theaters.theaters:
		if t.country == lost:
			theirs.append_array(t.zones)
	_check(theaters.foreign_land(1, theirs).size() == size and theaters.foreign_land(1, own_zones).is_empty(), "all its land is disloyal, ours is not")
	var one_zone := affairs.release(1, [theaters.zone_at(politics.countries[lost].capital_position)])
	_check(one_zone.hexes > 100 and one_zone.to == ([lost] as Array[int]) and not politics.countries[lost].surrendered, "one battle zone released: %s lives again with %d hexes" % [politics.countries[lost].name, one_zone.hexes])
	affairs.release(1, theirs)
	game.play(1.1)
	_check(politics.countries[lost].land == size and not politics.countries[lost].surrendered, "and then the rest")

	# --- an attack
	var foe := foes[0]
	var goal := -1
	for i in theaters.zones.size():
		var z := theaters.zones[i]
		if politics.owner_of(HexGrid.hex_at(z.middle.x, z.middle.y)) == foe:
			if goal < 0 or Globe.distance(z.middle, capital) < Globe.distance(theaters.zones[goal].middle, capital):
				goal = i
	sandbox.war(1, foe)
	alerts.set_level(1, "land", Alerts.Level.MEDIUM)
	var held := theaters.enemy_land(1, goal)
	_check(held > 100, "the enemy holds %d of %d hexes of the zone \"%s\"" % [held, theaters.zones[goal].hexes.size(), theaters.zones[goal].name])
	_check(theaters.to_attack(1).is_empty(), "nothing is attacked without a word from the player")
	theaters.set_zone(1, goal, Theaters.Priority.HIGH, Theaters.Focus.OFFENSIVE)
	alerts.assign(1)
	var sent := army.of_side(1).filter(func(u: Unit) -> bool: return u.mobile and u.stance == Unit.Stance.ATTACK).size()
	_check(theaters.to_attack(1) == ([goal] as Array[int]) and sent >= 3, "%d units go to the border near it to attack" % sent)
	sandbox.set_rule("supplied", 1, true)
	sandbox.set_rule("unhurt", 1, true)
	for i in 16:
		game.play(1.0)
		if theaters.enemy_land(1, goal) < held / 2:
			break
	_check(theaters.enemy_land(1, goal) < held / 2, "and take it: %d hexes left to the enemy" % theaters.enemy_land(1, goal))
	var untouched := 0
	for u in army.of_side(1):
		untouched += int(u.mobile and u.stance != Unit.Stance.ATTACK)
	_check(untouched > 5, "while %d others stay on guard" % untouched)
	game.finish()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)
