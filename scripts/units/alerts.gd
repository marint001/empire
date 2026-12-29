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

## Which parts of the world matter most to each country.
var theaters := Theaters.new()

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
	theaters.setup(politics, army.field)
	army.air.theaters = theaters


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
	for u in _army.of_side(side):
		if u.alive and u.mobile and _follows(u):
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
		elif domain == "sea":
			_assign_sea(side)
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
	for u in _army.of_side(side):
		if u.alive and u.mobile and u.domain == domain and u.fights() and _follows(u):
			(infantry if u.captures else guns).append(u)
	_fill_garrisons(side, infantry)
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
	var places := _border(side)
	var weights := PackedFloat32Array()
	var attack: Array[int] = []
	if theaters.in_use(side):
		places.append_array(theaters.inland(side))
		weights = theaters.weights(side, places)
		attack = theaters.to_attack(side)
	var posts := _spread(places, first if first > 0 else 1, _politics.countries[side].capital_position, weights)
	# Each post gets the nearest unit that is fit; hurt ones are taken last. The
	# guns stand with them.
	for pair: Array in [[infantry, first], [guns, mini(guards - first, guns.size())]]:
		var list: Array[Unit] = pair[0]
		var chosen := _army.sync().nearest_units(list, posts, pair[1], ArmyAI.FIT)
		var taken := {}
		for i in chosen.size():
			taken[chosen[i]] = true
			_station(list[chosen[i]], posts[i % posts.size()], level, attack)
		for i in list.size():
			if not taken.has(i):  # whoever is left
				var u := list[i]
				u.home = garrison_of(u)
				u.to_post = false
				if side == _army.player:
					u.stance = Unit.Stance.RESERVE


## The towns that must have a garrison get theirs first, from the nearest units
## (which are taken off the list), but never more than half of the army.
func _fill_garrisons(side: int, infantry: Array[Unit]) -> void:
	var towns := theaters.garrison_towns(side)
	if towns.is_empty() or infantry.is_empty():
		return
	var count := mini(towns.size() * Theaters.GARRISON_UNITS, ceili(infantry.size() / 2.0))
	var chosen := _army.sync().nearest_units(infantry, towns, count, ArmyAI.FIT)
	var gone := {}
	for i in chosen.size():
		var u := infantry[chosen[i]]
		gone[u] = true
		u.home = towns[i % towns.size()]
		u.to_post = false
		if side == _army.player:
			u.stance = Unit.Stance.DEFEND
	infantry.assign(infantry.filter(func(u: Unit) -> bool: return not gone.has(u)))


## Aircraft: none, a quarter, half or all of each line stand ready, the strongest first.
func _assign_air(side: int) -> void:
	if side != _army.player:
		return  # see AirForce._stance
	var level: Level = _politics.countries[side].alert.air
	var lines := {}
	for u in _army.of_side(side):
		if u.alive and u.domain == "air" and _follows(u):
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


## Ships: in reserve they lie in their harbour; the others guard the own ports, a
## few off each, the strongest first. (See Navy for computer countries.)
func _assign_sea(side: int) -> void:
	if side != _army.player:
		return
	var level: Level = _politics.countries[side].alert.sea
	var fleet := _army.ships_of(side).filter(func(u: Unit) -> bool: return u.alive and _follows(u))
	if fleet.is_empty():
		return
	fleet.sort_custom(func(a: Unit, b: Unit) -> bool:
			return a.strength > b.strength if a.strength != b.strength else a.id < b.id)
	var guards := ceili(fleet.size() * {Level.NONE: 0.0, Level.LOW: 0.25, Level.MEDIUM: 0.5}.get(level, 1.0))
	var ports := _army.navy.harbours(side).filter(func(h: Dictionary) -> bool: return h.own and not h.yard)
	for i in fleet.size():
		var u: Unit = fleet[i]
		if i >= guards or ports.is_empty():
			u.stance = Unit.Stance.RESERVE
			u.home = _army.navy.resting_place(u)
			continue
		var attack := level == Level.ATTACK and _politics.is_at_war(side)
		u.stance = Unit.Stance.ATTACK if attack else Unit.Stance.DEFEND
		u.home = _army.navy.resting_place(u) if level == Level.LOW \
				else _army.navy.place_off(ports[i % ports.size()].at, Navy.OFF_PORT_KM, i / ports.size())


## `zones`: the battle zones the country wants to attack.
func _station(u: Unit, post: Vector2, level: Level, zones: Array[int]) -> void:
	var into_zone := not zones.is_empty() and theaters.attacks_from(u.side, post, zones)
	var holds := theaters.zone_focus.has(u.side) \
			and theaters.focus_of(u.side, theaters.zone_at(post)) == Theaters.Focus.DEFENSIVE
	u.home = garrison_of(u) if level == Level.LOW and not into_zone and not holds else post
	var attack := (into_zone or (level == Level.ATTACK and not holds)) and _politics.is_at_war(u.side)
	u.to_post = attack
	if u.side == _army.player:
		u.stance = Unit.Stance.ATTACK if attack else Unit.Stance.DEFEND


## Where a unit lives in peace: where it was raised, or if that is lost the
## nearest own town.
func garrison_of(u: Unit) -> Vector2:
	if u.domain == "sea":
		return _army.navy.resting_place(u)
	if _politics.owner_of(HexGrid.hex_at(u.garrison.x, u.garrison.y)) != u.side:
		u.garrison = _army.own_place_near(u)
	if theaters.is_cleared(u.side, u.garrison):
		# (Not remembered: it goes back when the towns there may be used again.)
		var best := u.garrison
		var best_d := INF
		for city in _politics.cities:
			var d := Globe.distance_squared(city.position, u.garrison)
			if city.owner == u.side and d < best_d and not theaters.is_cleared(u.side, city.position):
				best = city.position
				best_d = d
		return best
	return u.garrison


## The places to guard: the country's own hexes along the border, or its towns
## if it has no land border with those countries.
func _border(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var facing := PackedByteArray()
	facing.resize(_politics.countries.size())
	for id in _facing(side):
		facing[id] = 1
	for h in _politics.border_of(side, facing):
		var at := HexGrid.center(h)
		var cell := MovementGrid.cell_at(at)
		if cell >= 0 and _army.grid.land[cell]:
			out.append(at)
	if out.is_empty():
		out = _politics.town_places(side)
	if out.is_empty():
		out.append(_politics.countries[side].capital_position)
	return out


## Pick places spread out evenly: first the one nearest to `from`, then each
## time the one furthest from those picked so far.
## With `weights` (one for each place), places with a higher one are picked
## closer together, and those with 0 not at all.
func _spread(places: PackedVector2Array, count: int, from: Vector2, weights := PackedFloat32Array()) -> PackedVector2Array:
	if not weights.is_empty() and Array(weights).max() <= 0.0:
		weights = PackedFloat32Array()  # nothing matters: then all of it does
	return _army.sync().spread(places, count, from, weights)


## In a war: guards that the front has left behind get a new post on it.
func _follow_front(side: int) -> void:
	var c := _politics.countries[side]
	var guards := _army.of_side(side).filter(func(u: Unit) -> bool:
			return u.alive and u.mobile and u.fights() and _follows(u) \
					and c.alert[u.domain] in [Level.MEDIUM, Level.FULL] \
					and (side != _army.player or u.stance == Unit.Stance.DEFEND))
	if guards.is_empty():
		return
	var border := _border(side)
	var weights := theaters.weights(side, border) if theaters.in_use(side) else PackedFloat32Array()
	var field := _army.sync()
	var homes := PackedVector2Array()
	for u: Unit in guards:
		homes.append(u.home)
	for i in guards.size():
		var u: Unit = guards[i]
		if field.nearest_point(border, u.home, FRONT_KM) >= 0:
			continue
		# The part of the front that the others leave most open, but not far away.
		u.home = border[field.open_place(border, weights, homes, i, u.position)]
		homes[i] = u.home
