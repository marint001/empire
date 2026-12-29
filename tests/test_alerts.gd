## Tests for the alert levels: who guards what, units on the player's own
## orders, the cost, and how neighbours react. Run with:
##   godot --headless --path . --script res://tests/test_alerts.gd
extends SceneTree

const DAY := 288.0

var _failed := 0
var politics := PoliticalMap.new()
var army := Army.new()
var combat := Combat.new()
var diplomacy := Diplomacy.new()
var ai := ArmyAI.new()
var economy := Economy.new()


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	ai.setup(politics, army, combat)
	economy.setup(world, politics, army)
	var said: Array[String] = []
	diplomacy.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	var alerts := ai.alerts
	var mine: Array[Unit] = army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.mobile)
	var count := mine.size()
	print("      Valdoria has %d field units, neighbours %s" % [count, politics.neighbours[1]])

	# --- low
	alerts.assign(1)
	_check(_with(mine, Unit.Stance.DEFEND) == ceili(count / 4.0) and _with(mine, Unit.Stance.RESERVE) == count - ceili(count / 4.0),
			"low: %d of %d stand by, the rest are in reserve" % [_with(mine, Unit.Stance.DEFEND), count])
	_check(mine.all(func(u: Unit) -> bool: return u.home == u.garrison), "all at their garrisons")
	economy.work_out_budget(1)
	var cheap: float = economy.of(1).costs.military

	# --- none
	alerts.set_level(1, "land", Alerts.Level.NONE)
	_check(_with(mine, Unit.Stance.RESERVE) == count, "none: all %d are in reserve" % count)
	_check(mine.all(func(u: Unit) -> bool: return u.home == u.garrison), "and rest at their garrisons")
	economy.work_out_budget(1)
	_check(economy.of(1).costs.military < cheap, "which is cheaper still")
	alerts.set_level(1, "land", Alerts.Level.LOW)

	# --- medium
	alerts.set_level(1, "land", Alerts.Level.MEDIUM)
	var guards := mine.filter(func(u: Unit) -> bool: return u.stance == Unit.Stance.DEFEND)
	_check(guards.size() == ceili(count / 2.0), "medium: half of them (%d) guard" % guards.size())
	_check(guards.all(func(u: Unit) -> bool: return _border_km(u.home, 1, 0) < 12.0), "at the border")
	_check(guards.all(func(u: Unit) -> bool: return politics.owner_of(HexGrid.hex_at(u.home.x, u.home.y)) == 1), "on their own land")
	_check(_with(mine, Unit.Stance.RESERVE) == count - guards.size(), "the others are in reserve")

	# --- full
	alerts.set_level(1, "land", Alerts.Level.FULL)
	_check(_with(mine, Unit.Stance.DEFEND) == count, "full: everyone guards")
	economy.work_out_budget(1)
	_check(economy.of(1).costs.military > cheap * 1.15, "which costs more: $%.1fM instead of $%.1fM a day" % [
			economy.of(1).costs.military, cheap])
	var fighters := mine.filter(func(u: Unit) -> bool: return u.captures)
	var closest := INF
	for a: Unit in fighters:
		for b: Unit in fighters:
			if a != b:
				closest = minf(closest, Globe.distance(a.home, b.home))
	_check(closest > 60.0, "spread out along it (at least %.0f km apart)" % closest)
	var homes := mine.map(func(u: Unit) -> Vector2: return u.home)
	alerts.assign(1)
	_check(homes == mine.map(func(u: Unit) -> Vector2: return u.home), "asked again, nobody gets another post")

	# --- they march there, and stay
	for i in 25:
		_run(DAY)
	var there := mine.filter(func(u: Unit) -> bool: return Globe.distance(u.position, u.home) < 7.0).size()
	_check(there == count, "after 25 days %d of %d are at their posts" % [there, count])

	# --- the neighbours
	var alarmed: Array = politics.neighbours[1]
	_check(alarmed.all(func(id: int) -> bool: return politics.countries[id].alert.land == Alerts.Level.FULL),
			"the neighbours go to full alert too")
	_check(said.any(func(t: String) -> bool: return "alarms" in t), "the player is told: %s" % [said.filter(func(t: String) -> bool: return "alarms" in t)])
	_check(politics.country_list().all(func(c: Country) -> bool:
			return c.id == 1 or c.id in alarmed or c.alert.land == Alerts.Level.LOW), "countries further away do not mind")
	var other: int = alarmed[0]
	var theirs := army.units.filter(func(u: Unit) -> bool: return u.side == other and u.mobile)
	_check(theirs.all(func(u: Unit) -> bool: return _border_km(u.home, other, 1) < 12.0), "their units guard the border with the player")
	var before := diplomacy.relations(1, other)
	diplomacy._alarmed.clear()
	diplomacy._react_to_alert()
	_check(diplomacy.relations(1, other) < before - 5.0, "relations drop (%.0f to %.0f)" % [before, diplomacy.relations(1, other)])

	# --- the player's own orders
	var own: Unit = mine[0]
	var spot := politics.countries[1].capital_position
	_check(army.order_move(own, spot) == "", "one unit gets an order")
	_check(alerts.by_hand() == ([own] as Array[Unit]), "it is on the player's own orders now")
	alerts.set_level(1, "land", Alerts.Level.LOW)
	_check(own.is_moving() and own.destination.distance_to(spot) < 1.0, "a new level does not change its march")
	for i in 15:
		_run(DAY)
	_check(Globe.distance(own.position, spot) < 5.0, "it arrives, and stays there")
	_check(mine.all(func(u: Unit) -> bool: return u == own or Globe.distance(u.position, u.garrison) < 7.0), "the others went back to their garrisons")
	_check(politics.countries[other].alert.land == Alerts.Level.LOW, "the neighbours calm down")
	_check(theirs.all(func(u: Unit) -> bool: return u.home == u.garrison), "and call their units home")
	# --- in reserve by the player's own wish, also when nobody is on alert
	alerts.set_level(1, "land", Alerts.Level.NONE)
	var barracks := own.garrison
	_check(Globe.distance(own.position, barracks) > 20.0, "it stands %.0f km from its garrison" % Globe.distance(own.position, barracks))
	ai.set_stance([own], Unit.Stance.RESERVE)
	_check(own.is_moving() and own.home == barracks and not own.player_order, "set to Reserve it goes back to its garrison")
	for i in 15:
		_run(DAY)
	_check(Globe.distance(own.position, barracks) < 7.0 and own.stance == Unit.Stance.RESERVE, "and waits there")
	army.order_move(own, spot)
	ai.set_stance([own], Unit.Stance.RESERVE)
	_check(not own.player_order and Globe.distance(own.position, barracks) < 7.0 and not own.is_moving(), "Reserve also calls off a march it was ordered to make")
	ai.set_stance([own], Unit.Stance.ATTACK)
	alerts.set_level(1, "land", Alerts.Level.MEDIUM)
	_check(own.stance == Unit.Stance.ATTACK, "a stance from the player stays too")
	alerts.hand_back([own])
	_check(alerts.by_hand().is_empty() and own.stance != Unit.Stance.ATTACK, "handed back, it follows the alert level again")

	# --- attack
	alerts.set_level(1, "land", Alerts.Level.ATTACK)
	_check(_with(mine, Unit.Stance.ATTACK) == 0 and _with(mine, Unit.Stance.DEFEND) == count, "in peace nobody attacks: it is like full alert")
	diplomacy.declare_war(1, other)
	_run(DAY / 12.0)
	_check(_with(mine, Unit.Stance.ATTACK) == count, "in a war everyone does")
	_check(mine.filter(func(u: Unit) -> bool: return u.captures).any(func(u: Unit) -> bool: return u.is_moving()), "they are on their way")
	alerts.set_level(1, "land", Alerts.Level.FULL)
	_check(mine.all(func(u: Unit) -> bool: return _border_km(u.home, 1, other) < 12.0), "at full alert in a war they guard the border with the enemy")
	mine[1].home = politics.countries[1].capital_position
	alerts._follow_front(1)
	_check(_border_km(mine[1].home, 1, other) < 50.0, "a guard far behind the front gets a new post")

	# --- an island nation has no land border: it guards its towns
	for c in politics.country_list():
		if politics.neighbours[c.id].is_empty():
			c.alert.land = Alerts.Level.FULL
			alerts.assign(c.id)
			_check(army.units.filter(func(u: Unit) -> bool: return u.side == c.id and u.mobile).all(func(u: Unit) -> bool:
					return politics.cities.any(func(city: City) -> bool: return city.owner == c.id and city.position == u.home)),
					"%s has no land border and guards its towns" % c.name)

	army.pathfinder.wait_all()
	combat.finish()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _with(units: Array, stance: Unit.Stance) -> int:
	return units.filter(func(u: Unit) -> bool: return u.stance == stance).size()


## How far (km) a place is from a country's border with another one (0: any).
func _border_km(p: Vector2, side: int, other: int) -> float:
	var best := INF
	for h in HexGrid.COUNT:
		if politics.owner[h] != side or Globe.distance_squared(HexGrid.center(h), p) >= best * best:
			continue
		for direction in 6:
			var n := HexGrid.neighbour(h, direction)
			if n >= 0 and politics.owner[n] != side and politics.owner[n] > 0 and (other == 0 or politics.owner[n] == other):
				best = Globe.distance(HexGrid.center(h), p)
	return best


func _run(sim_seconds: float) -> void:
	for i in roundi(sim_seconds / 0.5):
		army.step(0.5)
		combat.step(0.5)
		ai.step(0.5)
		diplomacy.step(0.5)
		army.pathfinder.wait_all()
		army.collect_routes()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
