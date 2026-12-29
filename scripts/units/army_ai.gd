## ArmyAI: the generals. They give orders to the computer countries' field
## units, and they help the player with theirs. Grown from the prototype's
## ai() and push().
##
## Once a game hour, each field unit:
## - badly hurt (strength below 25) falls back to the nearest safe city or fort,
##   recovers there, and returns to its post;
## - in trouble near the enemy (strength below 60 or little ammunition), it
##   calls for backup: the nearest units that are not fighting come and hold
##   the enemy off, so it can get away; then they return to their own posts;
## - keeps attacking its target while it is pressing an offensive, or while
##   the target is within 320 km of its post;
## - otherwise attacks the nearest enemy unit it can see within 230 km of
##   its post (one that has entered its own land, or within 90 km of the post);
##   artillery holds its ground and fires at whatever comes into range;
## - with nothing to do, goes back to its post.
## Every few days, each computer country at war launches an offensive: up to
## three strong infantry or cavalry units march together on the nearest enemy
## unit or city within 520 km (the prototype's push, but on one target).
##
## The player's units do as much of this as their stance says (Unit.Stance).
## A direct order from the player always comes first; where it ends is the
## unit's new post. They know only what the player can see.
class_name ArmyAI
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
const DAY := 288.0

## From this strength a unit that fell back returns. (Below which strength it
## falls back is in data/units.json: fall_back_below.)
const FIT := 70.0
## In sight of the enemy, a unit with less strength or ammunition calls for backup.
const CALL_STRENGTH := 60.0
const CALL_AMMO := 30.0
## Units this near (km) answer a call; reserves come from further away.
const BACKUP_KM := 400.0
const RESERVE_KM := 800.0
## A place to recover has no enemy in sight within this many km.
const SAFE_KM := 40.0
## How far a unit looks for something to attack.
const PUSH_KM := 520.0
## After losing sight of an enemy, a unit waits this long before it goes back
## to its post: the enemy is often still near.
const WAIT_AFTER := DAY * 0.5
## A unit sticks to its target for this long, unless another enemy is upon it.
const STICK_TO := DAY * 0.5
## A beaten enemy that has got this far ahead is not chased any more.
const PURSUE_KM := 100.0
## A computer country's offensive: this many units on one target.
const PUSH_UNITS := 3

## The alert levels: they set the stances and posts of units.
var alerts := Alerts.new()

var _army: Army
var _politics: PoliticalMap
var _combat: Combat
var _timer := 0.0
# The country whose generals thought last.
var _turn := 0
var _next_push := {}
var _rng := RandomNumberGenerator.new()
# Units that were sent somewhere while their country's generals think, and so
# may have something to decide this hour after all.
var _sent: Array[Unit] = []
# The units with something to decide this hour, and which is next. Up to
# MOST_AT_ONCE are done in a step of the game: when a whole army is told to
# attack, all of them have.
var _due: Array = []
var _due_next := 0
# For units that attack by themselves, gathered when the first one asks: the
# enemies and enemy cities to march on, the battle zones to take, and where its
# own attacking troops are (the guns go along with them).
var _goals_known := false
var _goal_units: Array[Unit] = []
var _goal_units_at := PackedVector2Array()
var _goal_cities: Array[City] = []
var _goal_zones: Array[int] = []
var _zone_units: Array[Unit] = []  # those of them in the battle zones to take
var _zone_units_at := PackedVector2Array()
var _zone_cities: Array[City] = []
var _spearheads := PackedVector2Array()
const MOST_AT_ONCE := 120
## An enemy this near to a unit's post is attacked wherever it stands, and one
## on the country's own land from further away.
const NEAR_POST_KM := 90.0
const NEAR_HOME_KM := 230.0
## An enemy further than this from the unit's post is not followed.
const CHASE_KM := 320.0
## A unit this near to its post is there.
const AT_POST_KM := 6.0


func setup(politics: PoliticalMap, army: Army, combat: Combat) -> void:
	_politics = politics
	_army = army
	_combat = combat
	alerts.setup(politics, army)
	army.field.set_thinking({"fit": FIT, "fall_back_below": army.types.fall_back_below, "call_strength": CALL_STRENGTH,
			"call_ammo": CALL_AMMO, "threat_km": Combat.THREAT_KM, "near_post_km": NEAR_POST_KM, "near_home_km": NEAR_HOME_KM,
			"chase_km": CHASE_KM, "pursue_km": PURSUE_KM, "wait_after": WAIT_AFTER, "backup_km": BACKUP_KM,
			"reserve_km": RESERVE_KM, "day": DAY})
	_rng.randomize()
	for c in politics.country_list():
		_next_push[c.id] = DAY * (1.0 + c.id * 0.1)


## A country is born (see NewCountries).
func add_country(id: int, hexes: PackedInt32Array) -> void:
	_next_push[id] = _army.time + DAY
	alerts.theaters.add_country(id, hexes)


func step(dt: float) -> void:
	# Every country's generals think once a game hour, each at their own moment
	# in it, so the work is spread out instead of coming in one lump.
	_think_on(MOST_AT_ONCE)
	_timer += dt
	var turn := HOUR / _politics.turns()
	while _timer >= turn:
		_timer -= turn
		finish_thinking()
		_turn = _turn % _politics.turns() + 1
		var c := _politics.countries[_politics.on_turn(_turn)]
		if c.surrendered or _army.cheats.has("still", c.id):
			continue
		alerts.hour_passed(c.id)
		_think(c.id)
		if c.id != _army.player and _army.time >= _next_push[c.id]:
			_next_push[c.id] = _army.time + DAY * _rng.randf_range(2.5, 4.0)
			finish_thinking()
			_push(c.id)


## The player changed what units do by themselves.
func set_stance(units: Array, stance: Unit.Stance) -> void:
	for u: Unit in units:
		if u.side != _army.player or not u.mobile:
			continue
		u.stance = stance
		u.by_hand = true
		if stance == Unit.Stance.RESERVE:
			_into_reserve(u)
			continue
		if u.domain == "air":
			if stance == Unit.Stance.HOLD and not u.player_order:
				_army.halt(u)
			continue
		if not u.player_order and not u.resupplying and not u.recovering:
			# Its post is where it stands (or where it is marching to).
			if u.helping != null or u.target != null:
				u.helping = null
				u.target = null
				_army.halt(u)
			u.home = u.destination if u.is_moving() else u.position


## Into reserve by the player's wish: back to its garrison (aircraft: to their
## airfield), whatever it was doing. Sent somewhere after that, it waits there.
func _into_reserve(u: Unit) -> void:
	u.player_order = false
	if u.domain == "air":
		_army.halt(u)
		return
	u.home = alerts.garrison_of(u)
	u.helping = null
	u.target = null
	u.push_until = 0.0
	u.to_post = false
	if u.resupplying or u.recovering or u.at_sea():
		return  # it goes there afterwards (see _think_unit)
	_army.halt(u)
	if Globe.distance(u.position, u.home) > AT_POST_KM and not _go(u, u.home):
		u.home = u.position  # no way there


# ---------------------------------------------------------------- one hour

func _think(side: int) -> void:
	_goals_known = false
	var field := _army.sync()
	field.gather(side, _politics.owner)
	# Most units have nothing to decide: WarField goes through all of them on
	# every core and hands over the others, in the order of all units.
	_due = field.thinkers(side, _army.player, _army.time)
	_due_next = 0
	_think_on(MOST_AT_ONCE)


## Decide for the next units that are due, so many at most.
func _think_on(most: int) -> void:
	while _due_next < _due.size() and most > 0:
		var u: Unit = _due[_due_next]
		_due_next += 1
		most -= 1
		if not u.alive:
			continue  # it fell while others were being decided for
		_think_unit(u)
		for q in _sent:
			# Its turn is still to come (the numbers of units go up).
			if q.id > u.id and q not in _due:
				var at := _due_next
				while at < _due.size() and (_due[at] as Unit).id < q.id:
					at += 1
				_due.insert(at, q)
		_sent.clear()
	if _due_next >= _due.size() and not _due.is_empty():
		_due = []
		_due_next = 0


## Decide for all that are still due at once (before the next country's turn,
## and before the game is saved).
func finish_thinking() -> void:
	_think_on(1 << 30)


## Something may have to be decided for this unit. CHANGE IT TOGETHER WITH
## WarField.has_to_think (native/src/war_field_thinking.cpp), which picks them.
func _think_unit(u: Unit) -> void:
	var idle := u.target == null and not u.is_moving()
	var threats := _combat.threats(u)
	if not threats.is_empty() and (u.strength < CALL_STRENGTH or (u.ammo < CALL_AMMO and u.ammo_days > 0.0)):
		_call_backup(u, threats)
	if u.resupplying:
		return  # fetching ammunition (see Supply)
	if u.recovering:
		if u.strength >= FIT:
			u.recovering = false
			if u.side == _army.player:
				message.emit("%s has recovered and returns to its post." % u.name, "good")
			_go(u, u.home)
		elif idle and not threats.is_empty():
			_fall_back(u)  # the enemy followed it here
		return
	var hold := u.side == _army.player and u.stance == Unit.Stance.HOLD
	if u.strength < _army.types.fall_back_below and not hold:
		# An order to march somewhere is carried out; an attack is broken off.
		if u.player_order and u.target == null and not idle:
			return
		if u.target != null or not threats.is_empty() or _army.time - u.last_hit < DAY:
			if _fall_back(u):
				return
		if not u.player_order:
			u.target = null
			return  # too weak to do anything but rest
	if u.player_order:
		u.by_hand = true  # from now on it ignores the alert level
		if not idle:
			return
		u.player_order = false
		u.home = u.position  # where the player sent it is its post now
	if hold:
		return
	if u.helping != null:
		_cover(u)
		return
	var t := u.target
	var close := u.firing_at
	if t != null and close != null and close != t and close in threats and u.line != "artillery" \
			and Globe.distance(t.position, u.position) > u.range_km:
		_attack(u, close)  # finish the fight it is in before going after another
		return
	if t != null and not threats.is_empty() and t not in threats and u.line != "artillery":
		# Another enemy stands in its way (one covering a retreat, say). Turn on
		# it if it is close, but do not run back and forth between two enemies.
		var near := _nearest_of(u, threats)
		if _army.time - u.target_since > STICK_TO or Globe.distance(near.position, u.position) < u.range_km * 1.5:
			_attack(u, near)
			return
	if t != null and t.recovering and Globe.distance(t.position, u.position) > PURSUE_KM:
		t = null  # beaten and out of reach: let it go
		u.target = null
		u.target_lost = _army.time
		_army.halt(u)
	if t != null and t.alive and _politics.at_war(u.side, t.side) \
			and (u.push_until > _army.time or Globe.distance(t.position, u.home) < CHASE_KM):
		return
	if t != null:
		u.target = null
		u.target_lost = _army.time
	var stance := u.stance if u.side == _army.player else Unit.Stance.DEFEND
	var best: Unit = _on_land(_army.field.invader_near(u), u, u.home, NEAR_POST_KM)
	if stance == Unit.Stance.RESERVE and (threats.is_empty()
			or (u.is_moving() and Globe.distance(u.destination, u.home) < AT_POST_KM)):
		best = null  # it keeps its strength for a call for backup, and does not turn round on its way home
	if best != null:
		if u.line != "artillery":
			_attack(u, best)
		return
	if u.is_moving() and u.push_until > _army.time:
		return
	if stance == Unit.Stance.ATTACK and u.strike_km <= 0.0:  # (launchers fire from where they are: see Missiles)
		if _advance(u):
			u.to_post = false
		elif not u.is_moving():
			if not (u.to_post and Globe.distance(u.position, u.home) > 6.0 and _go(u, u.home)):
				u.home = u.position  # nothing to attack: stay at the new front
			u.to_post = false
		return
	if not u.is_moving() and Globe.distance(u.position, u.home) > 6.0 \
			and threats.is_empty() and _army.time - u.target_lost > WAIT_AFTER:
		_go(u, u.home)


## Troops cannot do anything about ships. If the nearest enemy the field found is at
## sea: the nearest one on land within `km` of the place that is in sight.
func _on_land(found: Unit, u: Unit, at: Vector2, km: float) -> Unit:
	if found == null or not Navy.afloat(found):
		return found
	var best: Unit = null
	for q: Unit in _army.field.enemies_below(u.side, at, km):
		var d := Globe.distance(q.position, at)
		if d < km and q.alive and q.mobile and q.domain == "land" and not q.at_sea() and _combat.sees(u.side, q.position):
			km = d
			best = q
	return best


static func _nearest_of(u: Unit, list: Array[Unit]) -> Unit:
	var best := list[0]
	for q in list:
		if Globe.distance_squared(q.position, u.position) < Globe.distance_squared(best.position, u.position):
			best = q
	return best


# Orders the generals give do not count as orders of the player.
func _go(u: Unit, to: Vector2) -> bool:
	if Globe.distance(u.position, to) < 1.0:
		return true
	var ok := _army.order_move(u, to) == ""
	if ok:
		u.player_order = false
	return ok


func _attack(u: Unit, enemy: Unit) -> bool:
	var ok := _army.order_attack(u, enemy) == ""
	if ok:
		u.player_order = false
	return ok


# ---------------------------------------------------------------- falling back

## Send a badly hurt unit to the nearest own city or fort away from the enemy.
## Returns false if there is none: then it can only fight on where it is.
func _fall_back(u: Unit) -> bool:
	var island := _politics.island_of(HexGrid.hex_at(u.position.x, u.position.y))
	var places: Array[Vector2] = []
	for city in _politics.cities:
		if city.owner == u.side and _politics.island_of(city.hex) == island:
			places.append(city.position)
	for p in _army.field.fort_positions(u.side):
		places.append(p)
	var best := Vector2.INF
	var best_d := 900.0
	for p in places:
		var d := Globe.distance(p, u.position)
		if d < best_d and _army.field.is_safe(p, SAFE_KM):
			best_d = d
			best = p
	if best == Vector2.INF:
		return false
	# Not all on the same spot: a few km towards where it comes from.
	if best_d > 12.0:
		var spot := Globe.wrap(best + Globe.delta(best, u.position).normalized() * _rng.randf_range(4.0, 9.0))
		if _politics.owner_of(HexGrid.hex_at(spot.x, spot.y)) == u.side:
			best = spot
	var was_recovering := u.recovering
	var post := u.position if u.player_order else u.home
	if not _go(u, best):
		return false
	u.home = post
	u.recovering = true
	u.player_order = false
	if u.side == _army.player and not was_recovering:
		message.emit("%s is badly hurt (%d%%) and falls back to recover." % [u.name, u.strength], "warn")
	return true


# ---------------------------------------------------------------- backup

## A unit in trouble asks for help. The nearest suitable units come: one for
## each enemy that is not already matched by a healthy unit nearby, two at most.
func _call_backup(u: Unit, threats: Array[Unit]) -> void:
	if _army.time < u.next_call:
		return
	var able := _army.field.helpers(u, threats.size(), _army.player)
	var needed := mini(able.pop_front(), 2)
	if needed <= 0:
		return
	var coming := PackedStringArray()
	var spot := u.position
	for q: Unit in able:
		if coming.size() >= needed:
			break
		var foe := threats[coming.size() % threats.size()]
		if not (_attack(q, foe) or _go(q, spot)):
			continue
		_sent.append(q)
		q.helping = u
		q.help_at = spot
		q.help_until = _army.time + DAY * 8.0
		coming.append(q.name)
	u.next_call = _army.time + (DAY if not coming.is_empty() else HOUR * 6.0)
	if u.side != _army.player:
		return
	if not coming.is_empty():
		message.emit("%s calls for backup: %s %s on the way." % [u.name, " and ".join(coming),
				"is" if coming.size() == 1 else "are"], "warn")
	elif _army.time >= u.next_complaint:
		u.next_complaint = _army.time + DAY * 3.0
		message.emit("%s calls for backup, but no unit is free to help." % u.name, "bad")


## A unit that answered a call: hold off every enemy near the place it was
## called to, until the other unit is back and the enemy gone.
func _cover(u: Unit) -> void:
	var t := u.target
	if t != null and t.alive and Globe.distance(t.position, u.help_at) < 90.0:
		return
	var nearest: Unit = _on_land(_army.field.foe_near(u.help_at, 60.0), u, u.help_at, 60.0)
	var other: Unit = u.helping
	var at := u.help_at
	var until := u.help_until
	if nearest != null:
		_attack(u, nearest)
	elif Globe.distance(u.position, at) > 6.0 and _army.time < until:
		u.target = null
		if not u.is_moving() or Globe.distance(u.destination, at) > 6.0:
			if not _go(u, at):
				until = 0.0
	elif not other.alive or not (other.resupplying or other.recovering) or _army.time >= until:
		if u.side == _army.player:
			message.emit("%s has covered %s and returns to its post." % [u.name, other.name], "good")
		_go(u, u.home)
		u.helping = null
		return
	# A new order clears this; it is still on the same errand.
	u.helping = other if until > 0.0 else null


# ---------------------------------------------------------------- attacking

## A player's unit set to Attack: march on the nearest enemy unit in sight or
## enemy city. Artillery only goes along with infantry or cavalry near it.
func _advance(u: Unit) -> bool:
	if u.strength < FIT or u.ammo < 60.0:
		return false
	if not _goals_known:
		_find_goals(u.side)
	if u.line == "artillery" and _army.sync().nearest_point(_spearheads, u.position, 60.0) < 0:
		return false
	var zones := _goal_zones
	if not zones.is_empty():
		# First of all the battle zones its country wants to have.
		if _march_on_nearest(u, _zone_units, _zone_units_at, _zone_cities):
			u.home = u.position
			return true
		var h := alerts.theaters.nearest_to_take(u.side, u.position, zones)
		if h >= 0 and u.captures and Globe.distance(HexGrid.center(h), u.position) < PUSH_KM and _go(u, HexGrid.center(h)):
			u.push_until = _army.time + DAY * 1.5
			u.home = u.position
			return true
		if not u.by_hand and _politics.countries[u.side].alert.land < Alerts.Level.ATTACK:
			return false  # nothing was said about the rest of the front
	if not _march_on_nearest(u, _goal_units, _goal_units_at, _goal_cities):
		return false
	u.home = u.position  # it does not come back: the front moves with it
	return true


static func _positions(units: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Unit in units:
		out.append(q.position)
	return out


## What _advance needs to know, the same for all units of a country in one hour.
func _find_goals(side: int) -> void:
	_goals_known = true
	_goal_units.assign(_army.field.known_foes(true).filter(func(q: Unit) -> bool: return not Navy.afloat(q)))
	_goal_cities.assign(_politics.cities.filter(func(c: City) -> bool: return _politics.at_war(c.owner, side)))
	_goal_units_at = _positions(_goal_units)
	_goal_zones = alerts.theaters.to_attack(side)
	var inside := func(thing: Object) -> bool: return alerts.theaters.zone_at(thing.position) in _goal_zones
	_zone_units.assign(_goal_units.filter(inside))
	_zone_units_at = _positions(_zone_units)
	_zone_cities.assign(_goal_cities.filter(inside))
	_spearheads.clear()
	for q in _army.of_side(side):
		if q.captures and q.stance == Unit.Stance.ATTACK:
			_spearheads.append(q.position)


func _push(side: int) -> void:
	# Enemy field units and cities.
	# (Not one that is already beaten and running.)
	var foes := _army.field.known_foes(false).filter(func(q: Unit) -> bool: return not Navy.afloat(q))
	var cities := _politics.cities.filter(func(c: City) -> bool: return _politics.at_war(c.owner, side))
	if foes.is_empty() and cities.is_empty():
		return
	var foes_at := _positions(foes)
	var mine := _army.of_side(side).filter(func(q: Unit) -> bool:
			return q.alive and q.captures and q.strength > FIT and q.ammo > 60.0 \
					and not q.resupplying and not q.recovering and q.helping == null and not q.at_sea())
	# In a random order, with this class's own dice, which are saved with the game.
	for i in range(mine.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var other: Unit = mine[i]
		mine[i] = mine[j]
		mine[j] = other
	# One unit picks the nearest target, and the units nearest to it join in:
	# scattered attacks only send each other's hurt units home to recover.
	var lead: Unit = null
	for u: Unit in mine:
		if _march_on_nearest(u, foes, foes_at, cities):
			lead = u
			break
	if lead == null:
		return
	mine.erase(lead)
	mine.sort_custom(func(a: Unit, b: Unit) -> bool:
			return Globe.distance(a.position, lead.position) < Globe.distance(b.position, lead.position))
	var sent := 1
	for u: Unit in mine:
		if sent >= PUSH_UNITS or Globe.distance(u.position, lead.position) > PUSH_KM:
			break
		if _attack(u, lead.target) if lead.target != null else _go(u, lead.destination):
			u.push_until = _army.time + DAY * 2.5
			sent += 1
	lead.push_until = _army.time + DAY * 2.5
	var holder := _politics.owner_of(HexGrid.hex_at(lead.destination.x, lead.destination.y))
	if holder == _army.player or (lead.target != null and lead.target.side == _army.player):
		message.emit("Intelligence: %s forces are advancing on your lines." % _politics.countries[side].name, "bad")


## Attack whichever of these enemy units (and where they are) and cities is
## nearest, within 520 km.
func _march_on_nearest(u: Unit, foes: Array, foes_at: PackedVector2Array, cities: Array) -> bool:
	var best_unit: Unit = null
	var best_city: City = null
	var best_d := PUSH_KM
	var nearest := _army.sync().nearest_point(foes_at, u.position, best_d)
	if nearest >= 0:
		best_unit = foes[nearest]
		best_d = Globe.distance(u.position, best_unit.position)
	for city: City in cities:
		var d := Globe.distance(u.position, city.position)
		if d < best_d:
			best_d = d
			best_city = city
			best_unit = null
	var ok := false
	if best_unit != null:
		ok = _attack(u, best_unit)
	elif best_city != null:
		ok = _go(u, best_city.position)
	if ok:
		u.push_until = _army.time + DAY * 1.5
	return ok
