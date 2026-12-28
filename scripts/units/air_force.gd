## AirForce: aircraft of all countries: their airfields, flights, fights in the
## air and bombs.
##
## An aircraft unit (Unit.domain "air") lives at an airfield (Unit.base). It
## takes off with a mission, flies straight there, and comes home when the work
## is done or the fuel runs low. There it is refuelled and rearmed (by Supply)
## and hurt aircraft are repaired (by Combat). Missions:
## - "patrol": circle over a place. Fighters go after every enemy aircraft they
##   see from there; scouts just look.
## - "strike": bomb an enemy unit (Unit.target) or building (target_building).
## - "intercept": shoot down an enemy aircraft (Unit.target).
## - "ferry": move to another airfield (target_building).
## A mission from the player is flown again and again, until it is done or the
## aircraft are called back (H).
##
## Air-defence regiments and sites (Unit.range_air_km) fire at enemy aircraft that
## fly over them, without orders.
##
## By themselves, aircraft do what their stance allows (Unit.Stance), which
## follows the Air alert level (see Alerts): on Defend, fighters rise against
## enemy aircraft over their own land, bombers hit enemy troops there, and
## scouts watch the front. On Attack all of them also cross the border.
## Computer countries' aircraft attack in a war and stay on the ground in peace.
##
## Army calls tick() twice a sim second. Numbers: "air" in data/units.json.
class_name AirForce
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
## A unit takes off with at least this much fuel and ammunition (percent).
const LOADED := 90.0
## Weaker than this, aircraft break off and stay on the ground; by themselves
## they take off only from the second value.
const BEATEN := 40.0
const FIT := 60.0
## Aircraft on patrol circle this far around the place, in km.
const CIRCLE_KM := 10.0
## Fighters on patrol chase enemy aircraft up to this far from their place.
const CHASE_KM := 90.0
## Sight of aircraft on the ground, in km.
const PARKED_SIGHT_KM := 8.0
## At most this many units go after one enemy by themselves.
const MOST_ON_ONE := 2
## Which buildings bombers prefer: these count as this many times nearer.
const PREFERRED := {"airfield": 3.0, "milf": 2.5, "armybase": 2.0, "oilwell": 1.8, "power": 1.6, "oilpower": 1.6, "indf": 1.6}

var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _economy: Economy
var _rules := {}
var _timer := 0.0
# The country whose aircraft were given missions last.
var _turn := 0
# Set when a unit was lost outside a fight, so that Army removes it.
var _losses := false
# Everything in the air at the last tick: a short list to search.
var _in_air: Array[Unit] = []
var _rng := RandomNumberGenerator.new()


func setup(politics: PoliticalMap, army: Army, combat: Combat, economy: Economy) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_economy = economy
	_rules = army.types.air
	_rng.seed = MapNoise.SEED + 31
	economy.facility_captured.connect(_on_captured)


# ---------------------------------------------------------------- what aircraft can do

## How far from its airfield a unit can work and still get home, in km.
func radius_km(u: Unit) -> float:
	return u.fuel_km * float(_rules.radius_share)


## The finished airfields of a country.
func airfields(side: int) -> Array[Facility]:
	return _economy.production.places(side, "air").filter(func(f: Facility) -> bool: return f.done)


## Could it take off now?
func ready(u: Unit) -> bool:
	return u.fuel >= LOADED and (u.ammo_days <= 0.0 or u.ammo >= LOADED) and u.strength >= BEATEN \
			and u.base != null and u.base.strength >= float(_rules.closed_below) and u.refit_to == ""


## Does a country know of an aircraft in the air? It sees it, or it is over its
## own land, where people look up and telephone.
func spotted(side: int, q: Unit) -> bool:
	return _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) == side or _combat.sees(side, q.position)


## May this country's aircraft fly over a place? In peace they stay out of
## other countries.
func _open_sky(side: int, at: Vector2) -> bool:
	var holder := _politics.owner_of(HexGrid.hex_at(at.x, at.y))
	return holder <= 0 or holder == side or _politics.at_war(side, holder)


# ---------------------------------------------------------------- orders of the player

## Fly to a place and patrol there; on an own airfield: move there. Returns ""
## or the reason why not.
func order_to(u: Unit, at: Vector2) -> String:
	for f in airfields(u.side):
		if Globe.distance(f.position, at) < 6.0:
			return order_ferry(u, f)
	if not _open_sky(u.side, at):
		return "That is %s airspace: aircraft may only go there at war." % _politics.countries[
				_politics.owner_of(HexGrid.hex_at(at.x, at.y))].name
	var refused := _too_far(u, at)
	if refused == "":
		_order(u, "patrol", at)
	return refused


## Attack an enemy unit: fighters one in the air, bombers (and fighters) one on
## the ground. Scouts go and watch it.
func order_attack(u: Unit, enemy: Unit) -> String:
	if not _politics.at_war(u.side, enemy.side):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[enemy.side].name
	if enemy.flying and u.line != "fighter":
		return "Only fighters can attack aircraft in the air."
	var at := _known_position(u.side, enemy)
	var refused := _too_far(u, at)
	if refused != "":
		return refused
	_order(u, "intercept" if enemy.flying else "strike" if u.bomb > 0.0 else "patrol", at)
	if u.mission != "patrol":
		u.target = enemy
	return ""


## Bomb an enemy building.
func order_bomb(u: Unit, f: Facility) -> String:
	if not _politics.at_war(u.side, f.owner):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[f.owner].name
	var refused := _too_far(u, f.position)
	if refused != "":
		return refused
	_order(u, "strike" if u.bomb > 0.0 else "patrol", f.position)
	if u.mission == "strike":
		u.target_building = f
	return ""


## Move to another airfield of the same country.
func order_ferry(u: Unit, f: Facility) -> String:
	if f == u.base:
		recall(u)
		return ""
	if _economy.production.room(f) <= 0:
		return "%s is full (%d aircraft units)." % [f.name, _economy.kinds[f.kind].room]
	var reach := u.fuel_km * (u.fuel if u.flying else 100.0) / 100.0 * 0.9
	var km := Globe.distance(u.position, f.position)
	if km > reach:
		return "%s is %d km away; %s can fly %d km." % [f.name, km, u.name, reach]
	_order(u, "ferry", f.position)
	u.target_building = f
	if u.flying:
		_move_house(u)
	return ""


## Come home, and forget the mission.
func recall(u: Unit) -> void:
	_clear(u)
	if u.flying:
		_go_home(u)


func _too_far(u: Unit, at: Vector2) -> String:
	if u.base == null:
		return "%s has no airfield." % u.name
	var km := Globe.distance(u.base.position, at)
	if km <= radius_km(u):
		return ""
	return "That is %d km from its airfield. %s can work up to %d km away." % [km, u.name, radius_km(u)]


func _order(u: Unit, mission: String, at: Vector2) -> void:
	_give(u, mission, at)
	u.player_order = u.side == _army.player
	u.by_hand = u.by_hand or u.player_order


func _give(u: Unit, mission: String, at: Vector2) -> void:
	_clear(u)
	u.mission = mission
	u.aim = at
	u.going_home = false


func _clear(u: Unit) -> void:
	u.mission = ""
	u.target = null
	u.target_building = null
	u.player_order = false


# ---------------------------------------------------------------- time

## Called by Army every marching tick (`dt` in sim seconds).
func tick(dt: float) -> void:
	if _army == null:
		return  # a test without aircraft
	var hours := dt / HOUR
	var flying: Array[Unit] = []
	for u in _army.units:
		if u.domain != "air" or not u.alive:
			continue
		u.previous_position = u.position
		if not u.flying and u.mission != "" and ready(u):
			_take_off(u)
		if u.flying:
			_fly(u, hours)
			if u.flying and u.alive:
				flying.append(u)
	_in_air = flying
	if flying.size() > 1:
		_fight(flying, dt)
	if not flying.is_empty():
		_air_defence(flying)
		_scramble()
	_timer += dt
	var turn := HOUR / (_politics.countries.size() - 1)
	while _timer >= turn:
		_timer -= turn
		_turn = _turn % (_politics.countries.size() - 1) + 1
		if not _politics.countries[_turn].surrendered:
			_repair_buildings(_turn)
			_think(_turn)
	if _losses:
		_losses = false
		_army.remove_dead()


## An hour of repairs on a country's bombed buildings.
func _repair_buildings(side: int) -> void:
	for f in _economy.facilities:
		if f.owner == side and f.strength < 100.0:
			f.strength = minf(100.0, f.strength + float(_rules.building_repair) / 24.0)


func _take_off(u: Unit) -> void:
	if not _still_wanted(u):
		_clear(u)
		return
	u.flying = true
	u.going_home = false
	if u.mission == "ferry":
		_move_house(u)


## The unit is on its way to its new airfield, which is its home from now on.
func _move_house(u: Unit) -> void:
	var f := u.target_building
	var own := u.side == _army.player
	_clear(u)
	if f.owner == u.side and _economy.production.room(f) > 0:
		u.base = f
	elif own:
		message.emit("%s cannot move: %s has no room any more." % [u.name, f.name], "warn")
	u.going_home = true


## Can the mission still be flown? (The target may be gone, or there is peace.)
func _still_wanted(u: Unit) -> bool:
	match u.mission:
		"patrol":
			return _open_sky(u.side, u.aim)
		"strike":
			if u.target_building != null:
				return _politics.at_war(u.side, u.target_building.owner) and u.target_building.strength > 0.0
			return u.target != null and u.target.alive and _politics.at_war(u.side, u.target.side) and not u.target.flying
		"intercept":
			return u.target != null and u.target.alive and u.target.flying and _politics.at_war(u.side, u.target.side) \
					and spotted(u.side, u.target)
		"ferry":
			return u.target_building != null
	return false


func _fly(u: Unit, hours: float) -> void:
	var km := u.speed_kmh * hours
	if not u.going_home:
		if not _still_wanted(u):
			_clear(u)
			_go_home(u)
		elif u.strength < BEATEN:
			if u.side == _army.player:
				message.emit("%s is badly hurt (%d%%) and breaks off." % [u.name, u.strength], "warn")
			_clear(u)
			_go_home(u)
		elif u.line == "fighter" and u.ammo <= 0.0:
			_go_home(u)
	var home := _home_of(u)
	if home == null:
		_lose(u, "has no airfield left to land on and is lost")
		return
	# Just enough fuel to get back?
	if not u.going_home and u.fuel - 100.0 * km / u.fuel_km \
			<= 100.0 * Globe.distance(u.position, home.position) / u.fuel_km + float(_rules.fuel_reserve):
		_go_home(u)
	var to := home.position if u.going_home else _where_to(u)
	var way := Globe.delta(u.position, to)
	var d := way.length()
	if not u.going_home and u.mission == "patrol" and u.target == null and d <= CIRCLE_KM + km:
		# Round and round over the place.
		var angle := (-way).angle() + minf(km / CIRCLE_KM, 0.8)
		_turn_to(u, -sin(angle))
		u.position = Globe.wrap(to + Vector2.from_angle(angle) * CIRCLE_KM)
		_show_way(u, Vector2.INF)
	elif d <= km:
		km = d
		u.position = to
		if u.going_home:
			_land(u)
		elif u.mission == "strike":
			_drop_bombs(u)
	else:
		_turn_to(u, way.x)
		u.position = Globe.wrap(u.position + way / d * km)
		_show_way(u, to)
	u.fuel = maxf(0.0, u.fuel - 100.0 * km / u.fuel_km)
	if u.fuel <= 0.0 and u.flying:
		_lose(u, "ran out of fuel and is lost")


## Where a unit on a mission flies to now.
func _where_to(u: Unit) -> Vector2:
	match u.mission:
		"strike":
			if u.target != null:
				u.aim = _known_position(u.side, u.target)
		"intercept":
			u.aim = u.target.position
		"patrol":
			# Fighters on patrol go after what they see near their place.
			if u.damage_air > 0.0 and u.line == "fighter":
				u.target = _enemy_aircraft(u, u.aim, CHASE_KM) if u.ammo > 0.0 else null
				if u.target != null:
					return u.target.position
	return u.aim


## Where a country believes a unit is: the player's units only know where it was
## last seen.
func _known_position(side: int, q: Unit) -> Vector2:
	return q.position if side != _army.player or q.visible or not q.seen else q.last_seen


func _go_home(u: Unit) -> void:
	u.going_home = true


## The airfield a unit flies back to: its own, or if that is lost the nearest
## it can still reach. Null if there is none.
func _home_of(u: Unit) -> Facility:
	if u.base != null and u.base.owner == u.side and u.base.done:
		return u.base
	u.base = _refuge(u)
	return u.base


## The nearest own airfield within reach, better one with room.
func _refuge(u: Unit) -> Facility:
	var best: Facility = null
	var best_score := INF
	for f in airfields(u.side):
		var km := Globe.distance(f.position, u.position)
		if km > u.fuel_km * u.fuel / 100.0:
			continue
		var score := km + (0.0 if _economy.production.room(f) > 0 else 10000.0)
		if score < best_score:
			best_score = score
			best = f
	return best


func _land(u: Unit) -> void:
	u.flying = false
	u.going_home = false
	u.position = u.base.position
	u.garrison = u.base.position
	u.home = u.base.position
	_show_way(u, Vector2.INF)
	if not u.player_order:
		_clear(u)


func _lose(u: Unit, how: String) -> void:
	u.strength = 0.0
	u.alive = false
	u.flying = false
	_losses = true
	_economy.personnel.lost(u.side, _economy.production.men_of(u.kind) * 0.3)
	if u.side == _army.player:
		_combat.stats.own_lost += 1
		message.emit("%s %s." % [u.name, how], "bad")


## The line on the map to where it is flying (none: Vector2.INF).
func _show_way(u: Unit, to: Vector2) -> void:
	if to == Vector2.INF:
		if not u.path.is_empty():
			u.set_route(PackedVector2Array(), PackedByteArray(), PackedFloat32Array())
	elif u.path.is_empty() or u.path[0] != to:
		u.set_route(PackedVector2Array([to]), PackedByteArray([0]), PackedFloat32Array([0.0]))


func _turn_to(u: Unit, x: float) -> void:
	if absf(x) > 0.3:
		u.facing = 1 if x > 0.0 else -1


# ---------------------------------------------------------------- fights in the air

## Aircraft of countries at war that come near each other fire at each other.
func _fight(flying: Array[Unit], dt: float) -> void:
	for u in flying:
		# Within one tick a fighter gets at anything it can fly to in that time.
		var reach := float(_rules.engage_km)
		if u.line == "fighter" and not u.going_home:
			reach += u.speed_kmh * dt / HOUR
		if u.damage_air <= 0.0 or not u.alive or (u.line == "fighter" and u.ammo <= 0.0):
			continue
		var foe: Unit = null
		var best_d := reach
		for q in flying:
			if not q.alive or q.side == u.side or not _politics.at_war(q.side, u.side):
				continue
			var d := Globe.distance(q.position, u.position) - (reach if q == u.target else 0.0)
			if d <= best_d and (q != u.target or d <= 0.0):
				best_d = d
				foe = q
		if foe == null:
			continue
		var hours := dt / HOUR
		if u.line == "fighter":
			u.ammo = maxf(0.0, u.ammo - 100.0 * hours / (u.ammo_days * 24.0))
		u.last_fired = _army.time
		u.cooldown -= dt
		if u.cooldown <= 0.0:
			u.cooldown = 1.5
			if _combat.sees(_army.player, u.position) or _combat.sees(_army.player, foe.position):
				_combat.effects.append({"kind": "tracer", "from": u.position, "to": foe.position, "age": 0.0,
						"life": 0.45, "own": u.side == _army.player, "a": u, "b": foe})
		# A slow aircraft hardly gets a shot at a much faster one.
		var chance := minf(1.0, u.speed_kmh / foe.speed_kmh)
		_combat.damage(foe, u.damage_air * hours * chance * (u.strength / 100.0 * 0.7 + 0.3) / foe.defence
				* _rng.randf_range(0.6, 1.4), u)


## Guns and missiles on the ground fire at enemy aircraft that cross their sky.
## A fast aircraft flies tens of km in one tick, so what counts is how long its
## way of this tick lay inside the circle they cover. Each regiment fires at one
## aircraft unit at a time: the one that is longest within its reach.
func _air_defence(flying: Array[Unit]) -> void:
	for u in _army.units:
		if u.range_air_km <= 0.0 or not u.alive or u.ammo <= 0.0 or u.at_sea():
			continue
		var foe: Unit = null
		var longest := 0.0
		for q in flying:
			if not q.alive or not _politics.at_war(q.side, u.side):
				continue
			var hours := _km_inside(q.previous_position, q.position, u.position, u.range_air_km) / q.speed_kmh
			if hours > longest:
				longest = hours
				foe = q
		if foe == null:
			continue
		u.ammo = maxf(0.0, u.ammo - 100.0 * longest / (u.ammo_days * 24.0))
		u.last_fired = _army.time
		if _combat.sees(_army.player, u.position) or _combat.sees(_army.player, foe.position):
			_combat.effects.append({"kind": "tracer", "from": u.position, "to": foe.position, "age": 0.0,
					"life": 0.45, "own": u.side == _army.player, "a": u, "b": foe})
			_combat.effects.append({"kind": "puff", "at": foe.position, "age": 0.0, "life": 0.6, "b": foe})
		_combat.damage(foe, u.damage_air * longest * (u.strength / 100.0 * 0.7 + 0.3) / foe.defence
				* _rng.randf_range(0.6, 1.4), u)


## How many km of the way from a to b lie within `r` km of a place.
static func _km_inside(a: Vector2, b: Vector2, centre: Vector2, r: float) -> float:
	var from := Globe.delta(centre, a)
	var way := Globe.delta(a, b)
	var km := way.length()
	if km < 0.001:
		return 0.0
	var dir := way / km
	var nearest := -from.dot(dir)  # km along the way where it is closest
	var off := (from + dir * nearest).length_squared()
	if off >= r * r:
		return 0.0
	var half := sqrt(r * r - off)
	return maxf(0.0, minf(km, nearest + half) - maxf(0.0, nearest - half))


## The nearest enemy aircraft in the air that a unit's country sees, within
## `km` of a place.
func _enemy_aircraft(u: Unit, around: Vector2, km: float) -> Unit:
	var best: Unit = null
	var best_d := INF
	for q in _in_air:
		if not q.flying or not q.alive or not _politics.at_war(q.side, u.side) or Globe.distance(q.position, around) > km:
			continue
		var d := Globe.distance(q.position, u.position)
		if d < best_d and spotted(u.side, q):
			best_d = d
			best = q
	return best


# ---------------------------------------------------------------- bombs

func _drop_bombs(u: Unit) -> void:
	var own := u.side == _army.player
	var foe := u.target
	if u.target_building == null and not _combat.sees(u.side, foe.position) \
			and Globe.distance(foe.position, u.position) > u.sight_km:
		if own:
			message.emit("%s did not find the enemy." % u.name, "warn")
		_clear(u)
		_go_home(u)
		return
	if u.target_building == null and Globe.distance(foe.position, u.position) > 1.0:
		return  # it has moved on: now that it is seen, follow it
	var power := u.bomb * (u.strength / 100.0 * 0.7 + 0.3) * u.ammo / 100.0 * _rng.randf_range(0.7, 1.3)
	if _army.time - u.last_hit < HOUR:
		power *= float(_rules.under_fire)  # nobody aims well while being fired at
	u.ammo = 0.0
	u.last_fired = _army.time
	if own or _combat.sees(_army.player, u.position):
		_combat.effects.append({"kind": "boom", "at": u.position, "age": 0.0, "life": 1.0, "radius": 2.5})
	if u.target_building != null:
		_hit_building(u, u.target_building, power)
	else:
		_combat.damage(foe, power / foe.defence, u)
	for q in _army.units:
		if not q.alive or q.flying or not _politics.at_war(q.side, u.side):
			continue
		var d := Globe.distance(q.position, u.position)
		if d < float(_rules.bombs_spread_km) and q != foe:
			_combat.damage(q, power * 0.5 / q.defence, u)
		# The troops below shoot back with what they have.
		if d < 5.0 and q.fights() and q.alive and u.alive:
			_combat.damage(u, q.damage_per_day * float(_rules.ground_fire) * q.strength / 100.0 / u.defence, q)
	if u.alive:
		_go_home(u)


func _hit_building(u: Unit, f: Facility, power: float) -> void:
	var before := f.strength
	f.strength = maxf(0.0, f.strength - power)
	if f.owner != _army.player and u.side != _army.player:
		return
	# Not every raid is news: only when it gets a quarter worse.
	if ceili(before / 25.0) == ceili(f.strength / 25.0) and before < 100.0:
		return
	var tone := "good" if u.side == _army.player else "bad"
	message.emit("%s bombed %s%s: %s." % [u.name, "" if f.owner == _army.player else "the %s " % _politics.countries[f.owner].name,
			f.name, "out of action" if f.strength <= 0.0 else "%d%% left" % ceili(f.strength)], tone)


# ---------------------------------------------------------------- airfields lost

## An airfield changed hands. Aircraft on it get away if they have the fuel and
## another airfield is near enough.
func _on_captured(f: Facility, was: int) -> void:
	for u in _army.units:
		if u.base != f or not u.alive or u.side == f.owner:
			continue
		if u.flying:
			continue  # it finds another one when it turns home
		_clear(u)
		var other := _refuge(u)
		if other == null or u.strength < 20.0:
			_lose(u, "was caught on the ground and is lost")
			continue
		u.base = other
		u.flying = true
		u.going_home = true
		if was == _army.player:
			message.emit("%s escapes to %s." % [u.name, other.name], "warn")


# ---------------------------------------------------------------- acting by themselves

## Every tick: fighters that stand ready rise against enemy aircraft over their
## land (on Attack: anywhere in reach). An hour later these would be far away.
func _scramble() -> void:
	var chased := {}  # enemy aircraft -> how many are after it
	for u in _army.units:
		if u.mission == "intercept" and u.target != null:
			chased[u.target] = chased.get(u.target, 0) + 1
	for u in _army.units:
		if u.line != "fighter" or not _is_idle(u) or not _politics.is_at_war(u.side):
			continue
		var foe := _enemy_aircraft(u, u.base.position, radius_km(u))
		if foe == null or chased.get(foe, 0) >= MOST_ON_ONE or (_stance(u) != Unit.Stance.ATTACK \
				and _politics.owner_of(HexGrid.hex_at(foe.position.x, foe.position.y)) != u.side):
			continue
		_give(u, "intercept", foe.position)
		u.target = foe
		chased[foe] = chased.get(foe, 0) + 1


## Is it ready to be sent out, without an order of the player?
func _is_idle(u: Unit) -> bool:
	return u.alive and not u.flying and u.mission == "" and u.strength >= FIT and ready(u) \
			and _stance(u) in [Unit.Stance.DEFEND, Unit.Stance.ATTACK]


## Once a game hour for each country: missions for aircraft that have none.
func _think(side: int) -> void:
	var war := _politics.is_at_war(side)
	for u in _army.units:
		if u.side != side or u.domain != "air" or not _is_idle(u):
			continue
		var attack := war and _stance(u) == Unit.Stance.ATTACK
		match u.line:
			"fighter":
				if attack:
					_send_fighter(u)
			"bomber":
				if war:
					_send_bomber(u, attack)
			_:
				if war or u.by_hand or _politics.countries[side].alert.air >= Alerts.Level.MEDIUM:
					_send_scout(u, attack)


## What a unit does by itself.
func _stance(u: Unit) -> Unit.Stance:
	if u.side == _army.player:
		return u.stance
	return Unit.Stance.ATTACK if _politics.is_at_war(u.side) else Unit.Stance.RESERVE


## Go with a bomber, or else watch the sky over the nearest enemy in sight.
func _send_fighter(u: Unit) -> void:
	for q in _army.units:
		if q.side == u.side and q.mission == "strike" and not q.going_home and q.alive \
				and Globe.distance(q.aim, u.base.position) <= radius_km(u):
			_give(u, "patrol", q.aim)
			return
	var near := _nearest_enemy(u, true)
	if near != null:
		_give(u, "patrol", _known_position(u.side, near))


func _send_bomber(u: Unit, attack: bool) -> void:
	var foe := _nearest_enemy(u, attack)
	if foe != null:
		_give(u, "strike", _known_position(u.side, foe))
		u.target = foe
		return
	if not attack:
		return
	var best: Facility = null
	var best_score := INF
	for f in _economy.facilities:
		if f.strength < 25.0 or not f.done or not _politics.at_war(f.owner, u.side):
			continue
		var km := Globe.distance(f.position, u.base.position)
		if km <= radius_km(u) and km / float(PREFERRED.get(f.kind, 1.0)) < best_score:
			best_score = km / float(PREFERRED.get(f.kind, 1.0))
			best = f
	if best != null:
		_give(u, "strike", best.position)
		u.target_building = best


## The nearest enemy unit on the ground within reach that is seen now. Units in
## a fight count as nearer: helping there does the most good. Without `attack`
## only those on the country's own land or close to its own troops.
func _nearest_enemy(u: Unit, attack: bool) -> Unit:
	var best: Unit = null
	var best_score := INF
	for q in _army.units:
		if not q.alive or q.domain == "air" or q.kind == "balloon" or not _politics.at_war(q.side, u.side) or q.at_sea():
			continue
		var km := Globe.distance(q.position, u.base.position)
		if km > radius_km(u) * 0.95:
			continue
		var score := km + (0.0 if _army.time - q.last_hit < HOUR * 6.0 else 200.0)
		if score >= best_score or not _combat.sees(u.side, q.position):
			continue
		if not attack and _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) != u.side \
				and not _army.units.any(func(v: Unit) -> bool: return v.side == u.side and v.fights() \
						and Globe.distance(v.position, q.position) < 25.0):
			continue
		best_score = score
		best = q
	return best


## Scouts fly to a different place each time: over their own troops (or towns,
## if no troops are in reach), or with
## `attack` over the enemy's towns, buildings and where units were last seen.
func _send_scout(u: Unit, attack: bool) -> void:
	var places := PackedVector2Array()
	var reach := radius_km(u) * 0.9
	for q in _army.units:
		if q.domain != "air" and q.alive and q.mobile and Globe.distance(q.position, u.base.position) < reach \
				and (q.side == u.side or (attack and q.seen and u.side == _army.player and _politics.at_war(q.side, u.side))):
			places.append(q.position if q.side == u.side else q.last_seen)
	if attack:
		for city in _politics.cities:
			if _politics.at_war(city.owner, u.side) and Globe.distance(city.position, u.base.position) < reach:
				places.append(city.position)
		for f in _economy.facilities:
			if _politics.at_war(f.owner, u.side) and Globe.distance(f.position, u.base.position) < reach:
				places.append(f.position)
	if places.is_empty():
		for city in _politics.cities:
			if city.owner == u.side and Globe.distance(city.position, u.base.position) < reach:
				places.append(city.position)
	if not places.is_empty():
		_give(u, "patrol", places[_rng.randi_range(0, places.size() - 1)])


# ---------------------------------------------------------------- in words

## What an aircraft unit is doing, in a few words.
func status(u: Unit) -> String:
	var what := _mission_text(u)
	if u.flying:
		if u.going_home:
			return "Flying home%s" % ("" if u.mission == "" else ", then again: %s" % what)
		return what[0].to_upper() + what.substr(1)
	if u.base != null and u.base.strength < float(_rules.closed_below):
		return "[color=#ff7a6b]On the ground: the airfield is bombed out[/color]"
	if u.strength < BEATEN:
		return "[color=#ffc44d]On the ground: being repaired[/color]"
	if not ready(u) and _combat.supply != null and _combat.supply.short_of(u) != "":
		return "[color=#ffc44d]On the ground: waits for %s[/color]" % _combat.supply.short_of(u)
	if u.refit_to != "":
		return "On the ground: getting new weapons"
	if not ready(u):
		return "On the ground: refuelling and rearming" + ("" if what == "" else ", then: %s" % what)
	return "On the ground, ready to take off" if what == "" else "Taking off: %s" % what


func _mission_text(u: Unit) -> String:
	match u.mission:
		"patrol":
			return "patrolling" if u.target == null else "attacking the %s %s" % [_politics.countries[u.target.side].name, u.target.name]
		"strike", "intercept":
			if u.target_building != null:
				return "bombing the %s %s" % [_politics.countries[u.target_building.owner].name, u.target_building.name]
			if u.target != null:
				return "attacking the %s %s" % [_politics.countries[u.target.side].name, u.target.name]
		"ferry":
			return "moving to %s" % u.target_building.name if u.target_building != null else ""
	return ""
