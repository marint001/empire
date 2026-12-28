## Alerts: how ready a country's ground, air and sea forces are.
##
## A country has one level for each of the three (Country.alert):
## - NONE: nobody stands guard. Every unit rests in reserve at its garrison and
##   only defends itself.
## - LOW: a quarter of the units stand by at their garrisons, the rest are in
##   reserve there.
## - MEDIUM: half of the units guard the border, the rest are in reserve.
## - FULL: every unit guards the border.
## - ATTACK: in a war, every unit advances and attacks. In peace like FULL.
##
## This class turns a level into what each unit does by itself: its stance and
## its post (Unit.stance, Unit.home). ArmyAI then does the rest. In a war the
## border with the enemy is guarded, otherwise the borders with everyone; a
## country without a land border guards its towns.
##
## Aircraft stay at their airfields: the level says how many of each line are
## ready to take off by themselves (see AirForce).
##
## Units that the player gave an order or a stance (Unit.by_hand) are left
## alone until the player hands them back.
##
## Computer countries stay on LOW, which changes nothing for them, until they
## feel threatened (see Diplomacy): then their units go to the border too.
class_name Alerts
extends RefCounted

## NONE came later and is -1, so that LOW is still 0 in games saved before.
enum Level { NONE = -1, LOW, MEDIUM, FULL, ATTACK }

const DAY := 288.0
## In a war the front moves: guards this far (km) from the enemy's border get
## a new post. Looked at every few days.
const FRONT_KM := 50.0
const LOOK_EVERY := DAY * 3.0

var _army: Army
var _politics: PoliticalMap
# Country -> what its posts were last worked out for (see _situation), and
# for which units.
var _done := {}
var _done_units := {}
# Country -> when its posts may be worked out again because units came or went,
# and when to look at the front.
var _next := {}
var _next_look := {}


func setup(politics: PoliticalMap, army: Army) -> void:
	_politics = politics
	_army = army


## Change a level. It takes effect at once, also while the game is paused.
func set_level(side: int, domain: String, level: Level) -> void:
	_politics.countries[side].alert[domain] = level
	assign(side)


## The player gives units back to the alert level.
func hand_back(units: Array) -> void:
	for u: Unit in units:
		if u.side != _army.player or not u.mobile or not (u.by_hand or u.player_order):
			continue
		u.by_hand = false
		u.player_order = false
		if u.target == null and not u.at_sea():
			_army.halt(u)
	assign(_army.player)


## The player's units on their own orders, so not following the alert level.
func by_hand() -> Array[Unit]:
	return _army.units.filter(func(u: Unit) -> bool:
			return u.side == _army.player and u.alive and u.mobile and not _follows(u))


func _follows(u: Unit) -> bool:
	return not u.by_hand and not u.player_order


## Once a game hour for each country (called by ArmyAI).
func hour_passed(side: int) -> void:
	var c := _politics.countries[side]
	if side != _army.player and c.alert.values().max() <= Level.LOW and not _done.has(side):
		return  # a computer country at ease
	if _done.get(side, "") != _situation(side) \
			or (_army.time >= _next.get(side, 0.0) and _done_units.get(side) != _followers(side)):
		assign(side)
	elif _politics.is_at_war(side) and _army.time >= _next_look.get(side, 0.0):
		_next_look[side] = _army.time + LOOK_EVERY
		_follow_front(side)


## The levels and the borders to guard: new posts at once when they change.
func _situation(side: int) -> String:
	return "%s %s" % [_politics.countries[side].alert, _facing(side)]


func _followers(side: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for u in _army.units:
		if u.side == side and u.alive and u.mobile and _follows(u):
			ids.append(u.id)
	return ids


## The countries whose border is guarded.
func _facing(side: int) -> Array[int]:
	var out: Array[int] = []
	for c in _politics.country_list():
		if _politics.at_war(side, c.id):
			out.append(c.id)
	if not out.is_empty():
		return out
	var threat := _politics.countries[side].alert_facing
	for c in _politics.country_list():
		if c.id != side and not c.surrendered and (threat == 0 or threat == c.id):
			out.append(c.id)
	return out


# ---------------------------------------------------------------- posts

## Give every unit that follows the alert level its stance and its post.
func assign(side: int) -> void:
	_next[side] = _army.time + DAY
	_done_units[side] = _followers(side)
	for domain: String in _politics.countries[side].alert:
		if domain == "air":
			_assign_air(side)
		else:
			_assign(side, domain)
	if side != _army.player and _politics.countries[side].alert.values().max() <= Level.LOW:
		_done.erase(side)  # at ease again
	else:
		_done[side] = _situation(side)


func _assign(side: int, domain: String) -> void:
	var level: Level = _politics.countries[side].alert[domain]
	var infantry: Array[Unit] = []  # and cavalry
	var guns: Array[Unit] = []
	for u in _army.units:
		if u.side == side and u.alive and u.mobile and u.domain == domain and u.fights() and _follows(u):
			(infantry if u.captures else guns).append(u)
	var count := infantry.size() + guns.size()
	if count == 0:
		return
	var guards := count
	if level == Level.NONE:
		guards = 0
	elif level == Level.LOW:
		guards = ceili(count / 4.0)
	elif level == Level.MEDIUM:
		guards = ceili(count / 2.0)
	var first := mini(infantry.size(), roundi(float(guards) * infantry.size() / count))
	var posts := _spread(_border(side), first if first > 0 else 1, _politics.countries[side].capital_position)
	# Each post gets the nearest unit that is fit; hurt ones are taken last.
	for i in first:
		_station(_nearest(infantry, posts[i % posts.size()]), posts[i % posts.size()], level)
	# The guns stand with them.
	for i in mini(guards - first, guns.size()):
		var post := posts[i % posts.size()]
		_station(_nearest(guns, post), post, level)
	for u in infantry + guns:  # whoever is left
		u.home = _garrison(u)
		u.to_post = false
		if side == _army.player:
			u.stance = Unit.Stance.RESERVE


## Aircraft: none, a quarter, half or all of each line stand ready, the strongest first.
func _assign_air(side: int) -> void:
	if side != _army.player:
		return  # see AirForce._stance
	var level: Level = _politics.countries[side].alert.air
	var lines := {}
	for u in _army.units:
		if u.side == side and u.alive and u.domain == "air" and _follows(u):
			if not lines.has(u.line):
				lines[u.line] = []
			lines[u.line].append(u)
	for list: Array in lines.values():
		list.sort_custom(func(a: Unit, b: Unit) -> bool:
				return a.strength > b.strength if a.strength != b.strength else a.id < b.id)
		var share: float = {Level.NONE: 0.0, Level.LOW: 0.25, Level.MEDIUM: 0.5}.get(level, 1.0)
		for i in list.size():
			var u: Unit = list[i]
			if i >= ceili(list.size() * share):
				u.stance = Unit.Stance.RESERVE
			else:
				u.stance = Unit.Stance.ATTACK if level == Level.ATTACK and _politics.is_at_war(side) else Unit.Stance.DEFEND


## The best unit for a post. It is taken out of the list.
func _nearest(list: Array[Unit], post: Vector2) -> Unit:
	var best: Unit = null
	var best_d := INF
	for u in list:
		var d := Globe.distance(u.position, post) + (0.0 if u.strength >= ArmyAI.FIT else 1000.0)
		if d < best_d:
			best_d = d
			best = u
	list.erase(best)
	return best


func _station(u: Unit, post: Vector2, level: Level) -> void:
	u.home = _garrison(u) if level == Level.LOW else post
	var attack := level == Level.ATTACK and _politics.is_at_war(u.side)
	u.to_post = attack
	if u.side == _army.player:
		u.stance = Unit.Stance.ATTACK if attack else Unit.Stance.DEFEND


## Where a unit lives in peace: where it was raised, or if that is lost the
## nearest own town.
func _garrison(u: Unit) -> Vector2:
	if _politics.owner_of(HexGrid.hex_at(u.garrison.x, u.garrison.y)) != u.side:
		u.garrison = _army.own_place_near(u)
	return u.garrison


## The places to guard: the country's own hexes along the border, or its towns
## if it has no land border with those countries.
func _border(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var facing := PackedByteArray()
	facing.resize(_politics.countries.size())
	for id in _facing(side):
		facing[id] = 1
	var owner := _politics.owner
	for h in HexGrid.COUNT:
		if owner[h] != side:
			continue
		for direction in 6:
			var n := HexGrid.neighbour(h, direction)
			if n >= 0 and facing[owner[n]]:
				var at := HexGrid.center(h)
				var cell := MovementGrid.cell_at(at)
				if cell >= 0 and _army.grid.land[cell]:
					out.append(at)
				break
	if out.is_empty():
		for city in _politics.cities:
			if city.owner == side:
				out.append(city.position)
	if out.is_empty():
		out.append(_politics.countries[side].capital_position)
	return out


## Pick places spread out evenly: first the one nearest to `from`, then each
## time the one furthest from those picked so far.
func _spread(places: PackedVector2Array, count: int, from: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var gaps := PackedFloat32Array()
	var next := 0
	for i in places.size():
		gaps.append(INF)
		if Globe.distance_squared(places[i], from) < Globe.distance_squared(places[next], from):
			next = i
	while out.size() < mini(count, places.size()):
		var at := places[next]
		out.append(at)
		next = 0
		for i in places.size():
			gaps[i] = minf(gaps[i], Globe.distance_squared(places[i], at))
			if gaps[i] > gaps[next]:
				next = i
	return out


## In a war: guards that the front has left behind get a new post on it.
func _follow_front(side: int) -> void:
	var c := _politics.countries[side]
	var guards := _army.units.filter(func(u: Unit) -> bool:
			return u.side == side and u.alive and u.mobile and u.fights() and _follows(u) \
					and c.alert[u.domain] in [Level.MEDIUM, Level.FULL] \
					and (side != _army.player or u.stance == Unit.Stance.DEFEND))
	if guards.is_empty():
		return
	var border := _border(side)
	for u: Unit in guards:
		var nearest := INF
		for p in border:
			nearest = minf(nearest, Globe.distance_squared(p, u.home))
		if nearest < FRONT_KM * FRONT_KM:
			continue
		# The part of the front that the others leave most open, but not far away.
		var best := u.home
		var best_score := -INF
		for p in border:
			var gap := 300.0
			for q: Unit in guards:
				if q != u:
					gap = minf(gap, Globe.distance(q.home, p))
			var score := gap - Globe.distance(p, u.position)
			if score > best_score:
				best_score = score
				best = p
		u.home = best
