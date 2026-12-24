## ArmyAI: orders for the computer countries' field units, ported from the
## prototype's ai() and push().
##
## Once a game hour, each computer unit:
## - pulls back home to recover if its strength is below 25;
## - keeps attacking its target while it is pressing an offensive, or while
##   the target is within 320 km of its home;
## - otherwise attacks the nearest enemy unit it can see within 230 km of
##   its home (one that has entered its own land, or within 90 km of home);
##   artillery holds its ground and fires at whatever comes into range;
## - with nothing to do, goes back home.
## Every few days, each computer country at war launches an offensive: up to
## two strong infantry or cavalry units march on the nearest enemy unit or
## city within 520 km (the prototype's push).
class_name ArmyAI
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
const DAY := 288.0

var _army: Army
var _politics: PoliticalMap
var _combat: Combat
var _timer := 0.0
# The country whose generals thought last.
var _turn := 0
var _next_push := {}
var _rng := RandomNumberGenerator.new()


func setup(politics: PoliticalMap, army: Army, combat: Combat) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_rng.randomize()
	for c in politics.country_list():
		_next_push[c.id] = DAY * (1.0 + c.id * 0.1)


func step(dt: float) -> void:
	# Every country's generals think once a game hour, each at their own moment
	# in it, so the work is spread out instead of coming in one lump.
	_timer += dt
	var turn := HOUR / (_politics.countries.size() - 1)
	while _timer >= turn:
		_timer -= turn
		_turn = _turn % (_politics.countries.size() - 1) + 1
		var c := _politics.countries[_turn]
		if c.id == _army.player or c.surrendered:
			continue
		_think(c.id)
		if _army.time >= _next_push[c.id]:
			_next_push[c.id] = _army.time + DAY * _rng.randf_range(2.5, 4.0)
			_push(c.id)


func _think(side: int) -> void:
	for u in _army.units:
		if u.side != side or not u.alive or not u.mobile or not u.fights():
			continue
		var home_d := Globe.distance(u.position, u.home)
		if u.resupplying:
			continue  # fetching ammunition (see Supply)
		if u.strength < 25.0:
			if u.target != null or not u.is_moving():
				if home_d > 6.0:
					_army.order_move(u, u.home)
				else:
					u.target = null
			continue
		var t := u.target
		if t != null and t.alive and _politics.at_war(u.side, t.side) \
				and (u.push_until > _army.time or Globe.distance(t.position, u.home) < 320.0):
			continue
		u.target = null
		var best: Unit = null
		var best_d := 230.0
		for q in _army.units:
			if not q.alive or not q.mobile or not _politics.at_war(q.side, u.side):
				continue
			var d := Globe.distance(q.position, u.home)
			if d >= best_d:
				continue
			var on_our_land := _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) == u.side
			if (d < 90.0 or on_our_land) and _combat.sees(u.side, q.position):
				best_d = d
				best = q
		if best != null and u.kind != "artillery":
			_army.order_attack(u, best)
		elif best == null and not u.is_moving() and home_d > 6.0:
			_army.order_move(u, u.home)


func _push(side: int) -> void:
	# Enemy field units and cities.
	var foe_units: Array[Unit] = []
	for q in _army.units:
		if q.alive and q.mobile and _politics.at_war(q.side, side):
			foe_units.append(q)
	var foe_cities: Array[City] = []
	for city in _politics.cities:
		if _politics.at_war(city.owner, side):
			foe_cities.append(city)
	if foe_units.is_empty() and foe_cities.is_empty():
		return
	var mine := _army.units.filter(func(q: Unit) -> bool:
			return q.side == side and q.alive and q.captures and q.strength > 70.0 and q.ammo > 60.0 \
					and not q.resupplying and not q.at_sea())
	mine.shuffle()
	var sent := 0
	var against_player := false
	for u: Unit in mine:
		if sent >= 2:
			break
		var best_unit: Unit = null
		var best_city: City = null
		var best_d := 520.0
		for q in foe_units:
			var d := Globe.distance(u.position, q.position)
			if d < best_d:
				best_d = d
				best_unit = q
				best_city = null
		for city in foe_cities:
			var d := Globe.distance(u.position, city.position)
			if d < best_d:
				best_d = d
				best_city = city
				best_unit = null
		var ok := false
		if best_unit != null:
			ok = _army.order_attack(u, best_unit) == ""
			against_player = against_player or best_unit.side == _army.player
		elif best_city != null:
			ok = _army.order_move(u, best_city.position) == ""
			against_player = against_player or best_city.owner == _army.player
		if ok:
			u.push_until = _army.time + DAY * 1.5
			sent += 1
	if sent > 0 and against_player:
		message.emit("Intelligence: %s forces are advancing on your lines." % _politics.countries[side].name, "bad")
