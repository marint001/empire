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
# What the generals of one country know about the enemy's field units (no
# aircraft). Nothing moves while they think, so it is gathered once for all
# their units instead of once for each. 0: nothing gathered.
var _know_side := 0
var _foes: Array[Unit] = []
var _foes_at := PackedVector2Array()
# Can the country see it? 0: not asked yet, 1: no, 2: yes.
var _foes_seen := PackedByteArray()
# Which of them stand on the country's own land, and all of them by square of
# NEAR_POST_KM: numbers in _foes.
var _foes_inside := PackedInt32Array()
var _foes_by_square := {}
## An enemy this near to a unit's post is attacked wherever it stands.
const NEAR_POST_KM := 90.0


func setup(politics: PoliticalMap, army: Army, combat: Combat) -> void:
	_politics = politics
	_army = army
	_combat = combat
	alerts.setup(politics, army)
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
		if c.surrendered:
			continue
		alerts.hour_passed(c.id)
		_think(c.id)
		if c.id != _army.player and _army.time >= _next_push[c.id]:
			_next_push[c.id] = _army.time + DAY * _rng.randf_range(2.5, 4.0)
			_push(c.id)


## The player changed what units do by themselves.
func set_stance(units: Array, stance: Unit.Stance) -> void:
	for u: Unit in units:
		if u.side != _army.player or not u.mobile:
			continue
		u.stance = stance
		u.by_hand = true
		if u.domain == "air":
			if stance in [Unit.Stance.HOLD, Unit.Stance.RESERVE] and not u.player_order:
				_army.halt(u)
			continue
		if not u.player_order and not u.resupplying and not u.recovering:
			# Its post is where it stands (or where it is marching to).
			if u.helping != null or u.target != null:
				u.helping = null
				u.target = null
				_army.halt(u)
			u.home = u.destination if u.is_moving() else u.position


# ---------------------------------------------------------------- one hour

func _think(side: int) -> void:
	_gather(side)
	for u in _army.of_side(side):
		if u.alive and u.mobile and u.fights() and not u.at_sea():
			_think_unit(u)
	_know_side = 0


## Look up the enemy's field units, for _think.
func _gather(side: int) -> void:
	_know_side = side
	_foes.clear()
	_foes_at.clear()
	_foes_inside.clear()
	_foes_by_square = {}
	if _politics.is_at_war(side):
		for q in _army.units:
			if not q.alive or not q.mobile or q.domain == "air" or not _politics.at_war(q.side, side):
				continue
			var i := _foes.size()
			_foes.append(q)
			_foes_at.append(q.position)
			if _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) == side:
				_foes_inside.append(i)
			var square := _square(q.position)
			if _foes_by_square.has(square):
				_foes_by_square[square].append(i)
			else:
				_foes_by_square[square] = [i]
	_foes_seen.resize(_foes.size())
	_foes_seen.fill(0)


static func _square(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / NEAR_POST_KM), floori(p.y / NEAR_POST_KM))


## Can the country whose generals are thinking see this enemy (a number in _foes)?
func _is_seen(i: int) -> bool:
	if _foes_seen[i] == 0:
		_foes_seen[i] = 2 if _combat.sees(_know_side, _foes_at[i]) else 1
	return _foes_seen[i] == 2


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
			and (u.push_until > _army.time or Globe.distance(t.position, u.home) < 320.0):
		return
	if t != null:
		u.target = null
		u.target_lost = _army.time
	var stance := u.stance if u.side == _army.player else Unit.Stance.DEFEND
	var best := _invader_near(u)
	if stance == Unit.Stance.RESERVE and threats.is_empty():
		best = null  # it keeps its strength for a call for backup
	if best != null:
		if u.line != "artillery":
			_attack(u, best)
		return
	if u.is_moving() and u.push_until > _army.time:
		return
	if stance == Unit.Stance.ATTACK:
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


static func _nearest_of(u: Unit, list: Array[Unit]) -> Unit:
	var best := list[0]
	for q in list:
		if Globe.distance_squared(q.position, u.position) < Globe.distance_squared(best.position, u.position):
			best = q
	return best


## The nearest enemy unit in sight that has come too close to the unit's post.
func _invader_near(u: Unit) -> Unit:
	if _foes.is_empty():
		return null
	var best := -1
	var best_d := 230.0
	for i in _foes_inside:
		var d := Globe.distance(_foes_at[i], u.home)
		if d < best_d and _is_seen(i):
			best_d = d
			best = i
	# Those outside the country: only close to the post.
	var reach := minf(best_d, NEAR_POST_KM)
	for y in range(floori((u.home.y - reach) / NEAR_POST_KM), floori((u.home.y + reach) / NEAR_POST_KM) + 1):
		for square in _squares_across(u.home.x, reach, y):
			for i: int in _foes_by_square.get(square, []):
				var d := Globe.distance(_foes_at[i], u.home)
				# (Of two at the same distance, the first in the list.)
				if d < NEAR_POST_KM and (d < best_d or (d == best_d and i < best)) and _is_seen(i):
					best_d = d
					best = i
	return _foes[best] if best >= 0 else null


## The squares of one row that lie within `reach` km of x, around the world
## (the last square is cut off at the join, so ask on both sides of it).
static func _squares_across(x: float, reach: float, y: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for part: Vector2 in [Vector2(x - reach, x + reach), Vector2(x - reach, x + reach) + Vector2.ONE * Globe.WIDTH,
			Vector2(x - reach, x + reach) - Vector2.ONE * Globe.WIDTH]:
		if part.y < 0.0 or part.x >= Globe.WIDTH:
			continue
		for col in range(floori(maxf(part.x, 0.0) / NEAR_POST_KM), floori(minf(part.y, Globe.WIDTH) / NEAR_POST_KM) + 1):
			out.append(Vector2i(col, y))
	return out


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
	var foes: Array[Vector2] = []
	for i in _foes.size():
		if _foes[i].fights() and _is_seen(i):
			foes.append(_foes_at[i])
	var places: Array[Vector2] = []
	for city in _politics.cities:
		if city.owner == u.side and _politics.island_of(city.hex) == island:
			places.append(city.position)
	for q in _army.of_side(u.side):
		if q.kind == "fort" and q.alive:
			places.append(q.position)
	var best := Vector2.INF
	var best_d := 900.0
	for p in places:
		var d := Globe.distance(p, u.position)
		if d < best_d and not foes.any(func(f: Vector2) -> bool: return Globe.distance(f, p) < SAFE_KM):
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
	var needed := threats.size()
	var able: Array[Unit] = []
	for q in _army.of_side(u.side):
		if q == u or not q.alive or not q.mobile or not q.fights():
			continue
		if q.helping == u:
			needed -= 1
		elif q.strength >= CALL_STRENGTH and q.ammo >= CALL_AMMO and Globe.distance(q.position, u.position) < 15.0:
			needed -= 1  # already standing beside it
		elif _can_help(q, u):
			able.append(q)
	needed = mini(needed, 2)
	if needed <= 0:
		return
	# Reserves are asked first: they count as much nearer than they are.
	var nearness := func(q: Unit) -> float:
			return Globe.distance(q.position, u.position) * (0.4 if q.stance == Unit.Stance.RESERVE else 1.0)
	able.sort_custom(func(a: Unit, b: Unit) -> bool: return nearness.call(a) < nearness.call(b))
	var coming := PackedStringArray()
	var spot := u.position
	for q in able:
		if coming.size() >= needed:
			break
		var foe := threats[coming.size() % threats.size()]
		if not (_attack(q, foe) or _go(q, spot)):
			continue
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


## May this unit leave its post to help another? Not if it is fighting itself,
## is weak, is on an order of the player, or is told to hold.
func _can_help(q: Unit, u: Unit) -> bool:
	if not q.captures or q.resupplying or q.recovering or q.helping != null:
		return false
	if q.strength < 60.0 or q.ammo < 50.0 or q.at_sea() or q.player_order:
		return false
	if q.side == _army.player and q.stance == Unit.Stance.HOLD:
		return false
	var reach := RESERVE_KM if q.stance == Unit.Stance.RESERVE else BACKUP_KM
	return Globe.distance(q.position, u.position) < reach and _combat.threats(q).is_empty()


## A unit that answered a call: hold off every enemy near the place it was
## called to, until the other unit is back and the enemy gone.
func _cover(u: Unit) -> void:
	var t := u.target
	if t != null and t.alive and Globe.distance(t.position, u.help_at) < 90.0:
		return
	var nearest: Unit = null
	var nearest_d := 60.0
	for i in _foes.size():
		var d := Globe.distance(_foes_at[i], u.help_at)
		if d < nearest_d and _is_seen(i):
			nearest_d = d
			nearest = _foes[i]
	var other := u.helping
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
	if u.line == "artillery" and not _army.units.any(func(q: Unit) -> bool:
			return q.side == u.side and q.captures and q.stance == Unit.Stance.ATTACK \
					and Globe.distance(q.position, u.position) < 60.0):
		return false
	var foes := _army.units.filter(func(q: Unit) -> bool:
			return q.alive and q.mobile and q.domain != "air" and q.visible and _politics.at_war(q.side, u.side))
	var cities := _politics.cities.filter(func(c: City) -> bool: return _politics.at_war(c.owner, u.side))
	if not _march_on_nearest(u, foes, cities):
		return false
	u.home = u.position  # it does not come back: the front moves with it
	return true


func _push(side: int) -> void:
	# Enemy field units and cities.
	# (Not one that is already beaten and running.)
	var foes := _army.units.filter(func(q: Unit) -> bool:
			return q.alive and q.mobile and q.domain != "air" and not q.recovering and _politics.at_war(q.side, side))
	var cities := _politics.cities.filter(func(c: City) -> bool: return _politics.at_war(c.owner, side))
	if foes.is_empty() and cities.is_empty():
		return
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
		if _march_on_nearest(u, foes, cities):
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


## Attack whichever of these enemy units and cities is nearest, within 520 km.
func _march_on_nearest(u: Unit, foes: Array, cities: Array) -> bool:
	var best_unit: Unit = null
	var best_city: City = null
	var best_d := PUSH_KM
	for q: Unit in foes:
		var d := Globe.distance(u.position, q.position)
		if d < best_d:
			best_d = d
			best_unit = q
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
