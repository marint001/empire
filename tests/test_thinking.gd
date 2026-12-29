## Two things are written twice, once in C++ and once in a script, and must stay
## the same (step 4):
## - WarField.has_to_think picks the units ArmyAI._think_unit has something to
##   decide for. So for all units it leaves out, _think_unit must change nothing.
## - WarField.fly does the same as AirForce._fly for an aircraft that just flies on.
## Both are compared here, again and again in the middle of wars in which units
## have every kind of order. Run with:
##   godot --headless --path . --script res://tests/test_thinking.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")
const WARS := {"border_war": 1.6, "invasion": 1.2, "air_war": 1.2, "late_game": 0.12}

var _failed := 0
var _rng := RandomNumberGenerator.new()
var _properties: Array[String] = []
# What was compared, so that the test cannot pass because nothing happened.
var _left_out := 0
var _handed_over := 0
var _flown := 0
var _wrong: Array[String] = []


func _initialize() -> void:
	_rng.seed = 7
	for p in ClassDB.class_get_property_list("UnitData", true):
		if p.usage & PROPERTY_USAGE_STORAGE:
			_properties.append(p.name)
	_check(_properties.size() > 40, "%d properties of a unit are compared" % _properties.size())
	var world := WorldMap.new()
	world.generate_now(true)
	for id: String in WARS:
		_war(world, id, WARS[id])
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _war(world: WorldMap, id: String, days: float) -> void:
	var game := Game.new(world)
	var parts := game.parts
	var situation := Situations.find(id)
	parts.army.player = Situations.country_named(parts.politics, situation.country)
	Starts.apply(Starts.find(situation.start), parts)
	parts.army_ai.alerts.assign(parts.army.player)
	Situations.new(parts, Sandbox.new(parts)).make(situation)
	_left_out = 0
	_handed_over = 0
	_flown = 0
	_wrong.clear()
	var hours := roundi(days * 24.0)
	for hour in hours:
		_mix_orders(parts)
		# (Not a whole hour, so every country's turn comes at another moment.)
		game.play(1.0 / 24.0)
		for c: Country in parts.politics.country_list():
			_compare_thinking(parts, c.id)
		_compare_flying(parts)
	_check(_left_out > 500 and _handed_over > 0 and not _wrong.any(func(w: String) -> bool: return w.begins_with("think")),
			"%s: %d times a unit was left out and had nothing to decide (%d had)%s" % [id, _left_out, _handed_over, _first("think")])
	if id in ["air_war", "late_game"]:
		_check(_flown > 100 and not _wrong.any(func(w: String) -> bool: return w.begins_with("fly")),
				"%s: %d times an aircraft flew on in the same way%s" % [id, _flown, _first("fly")])
	game.finish()


func _first(what: String) -> String:
	for w in _wrong:
		if w.begins_with(what):
			return " - %d differ: %s" % [_wrong.size(), w]
	return ""


## The player's units get every stance and all kinds of orders, and some units
## of everybody are hurt or out of ammunition.
func _mix_orders(parts: Dictionary) -> void:
	var army: Army = parts.army
	for u in army.units:
		if not u.mobile or not u.alive or u.domain == "sea":
			continue
		match _rng.randi_range(0, 60):
			0, 1, 2:
				if u.side == army.player:
					parts.army_ai.set_stance([u], _rng.randi_range(0, 3) as Unit.Stance)
			3:
				if u.side == army.player and u.domain == "land":
					army.order_move(u, Globe.wrap(u.position + Vector2(_rng.randf_range(-80, 80), _rng.randf_range(-80, 80))))
			4:
				u.strength = _rng.randf_range(5.0, 100.0)
			5:
				if u.ammo_days > 0.0:
					u.ammo = _rng.randf_range(0.0, 100.0)
			6:
				if u.domain == "land" and u.fights():
					u.home = Globe.wrap(u.home + Vector2(_rng.randf_range(-30, 30), _rng.randf_range(-30, 30)))


func _picture(u: Unit) -> Dictionary:
	var out := {"base": u.base, "target_building": u.target_building}
	for p in _properties:
		out[p] = u.get(p)
	return out


func _difference(a: Dictionary, b: Dictionary) -> String:
	for p: String in a:
		if not is_same(a[p], b[p]) and a[p] != b[p]:
			return "%s: %s, not %s" % [p, b[p], a[p]]
	return ""


func _compare_thinking(parts: Dictionary, side: int) -> void:
	var army: Army = parts.army
	var ai: ArmyAI = parts.army_ai
	var field := army.sync()
	field.gather(side, parts.politics.owner)
	var due := {}
	for u: Unit in field.thinkers(side, army.player, army.time):
		due[u] = true
	_handed_over += due.size()
	ai._goals_known = false
	var said := [0]
	var count := func(_text: String, _kind: String) -> void: said[0] += 1
	ai.message.connect(count)
	for u in army.units:
		if u.side != side or due.has(u) or not u.alive or not u.mobile or not u.fights() or u.at_sea():
			continue
		var before := _picture(u)
		var chance: int = ai._rng.state
		ai._think_unit(u)
		var changed := _difference(before, _picture(u))
		if ai._rng.state != chance or said[0] > 0 or not ai._sent.is_empty():
			changed += " (chance, messages or backup)"
			said[0] = 0
			ai._sent.clear()
		if changed != "":
			_wrong.append("think, %s of %d: %s" % [u.name, side, changed])
		_left_out += 1
	ai.message.disconnect(count)


func _compare_flying(parts: Dictionary) -> void:
	var army: Army = parts.army
	var air: AirForce = army.air
	var hours := Army.TICK / AirForce.HOUR
	var field := army.sync()
	var flying := army.units.filter(func(u: Unit) -> bool: return u.domain == "air" and u.alive and u.flying)
	if flying.is_empty():
		return
	var before := {}
	for u: Unit in flying:
		if _rng.randf() < 0.5 and u.base != null:
			# About as much fuel as it needs to get back: will it turn round?
			u.fuel = clampf(100.0 * Globe.distance(u.position, u.base.position) / u.fuel_km + _rng.randf_range(0.0, 40.0), 1.0, 100.0)
		before[u] = _picture(u)
	var left := {}
	var u: Unit = field.fly_on(true, hours, army.player, parts.politics.owner)
	while u != null:
		left[u] = true
		u = field.fly_on(false, hours, army.player, parts.politics.owner)
	var after := {}
	for q: Unit in flying:
		after[q] = _picture(q)
		for p in _properties:
			if not is_same(q.get(p), before[q][p]) and p not in ["path", "path_sea", "path_speed"]:
				q.set(p, before[q][p])
		q.set_route(before[q].path, before[q].path_sea, before[q].path_speed)
	for q: Unit in flying:
		if left.has(q):
			continue  # the script does these in the game too
		q.previous_position = q.position
		air._fly(q, hours)
		var changed := _difference(after[q], _picture(q))
		if changed != "":
			_wrong.append("fly, %s (%s): %s" % [q.name, q.mission, changed])
		_flown += 1


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failed += 1
