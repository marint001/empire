## AirForce: aircraft of all countries: their airfields, flights, fights in the
## air and bombs.
##
## An aircraft unit (Unit.domain "air") lives at an airfield (Unit.base). It
## takes off with a mission, flies straight there, and comes home when the work
## is done or the fuel runs low. There it is refuelled and rearmed (by Supply)
## and hurt aircraft are repaired (by Combat). Missions:
## - "patrol": hold over a place. Fighters go after every enemy aircraft they
##   see from there; scouts just look.
## - "strike": bomb an enemy unit (Unit.target) or building (target_building).
## - "intercept": shoot down an enemy aircraft (Unit.target).
## - "ferry": move to another airfield (target_building).
## A mission from the player is flown again and again, until it is done or the
## aircraft are called back (H).
##
## Fights in the air: fighters with missiles (Unit.missile_km) fire them as soon as
## the enemy is known and in reach, a salvo at a time, keep their distance, and go
## home when all are fired. Fighters of the time before missiles have to get close
## and circle each other. A gun is left for whoever has no missiles any more and is
## caught, but it does not do much.
##
## Unit.circling says that a unit stays about where it is (HOLDING, DOGFIGHT). Then
## it is only drawn flying round, a racetrack or a circle: see UnitPainter.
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
enum { STRAIGHT, HOLDING, DOGFIGHT }  # Unit.circling
## Fighters with guns only get this near to each other, in km.
const DOGFIGHT_KM := 4.0
## Fighters with missiles stay this far from the enemy, as a share of the missiles'
## reach, and fly so far round it in each tick (radians).
const KEEP_AWAY := 0.75
const TURN := 0.12
## Air defence that reaches further than this has missiles, not guns.
const MISSILES_FROM_KM := 25.0
## Fighters on patrol chase enemy aircraft up to this far from their place.
const CHASE_KM := 90.0
## Sight of aircraft on the ground, in km.
const PARKED_SIGHT_KM := 8.0
## Radar stations report bombers once in so many sim seconds (10 game minutes).
const RADAR_EVERY := 2.0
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
var _radar_timer := 0.0
# The country whose aircraft were given missions last.
var _turn := 0
# Set when a unit was lost outside a fight, so that Army removes it.
var _losses := false
# When missile sites were last drawn firing: id of the unit -> sim time.
var _shown := {}
# Country -> its list of buildings, if none of them needs repairs.
var _whole := {}
var _rng := RandomNumberGenerator.new()


## Where bombed buildings are repaired (set by Alerts).
var theaters: Theaters


func setup(politics: PoliticalMap, army: Army, combat: Combat, economy: Economy) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_economy = economy
	_rules = army.types.air
	_rng.seed = MapNoise.SEED + 31
	combat.missiles.setup(politics, army, combat, economy)
	army.navy.setup(politics, army, combat, economy)
	army.field.set_flying({"beaten": BEATEN, "loaded": LOADED, "fit": FIT, "chase_km": CHASE_KM,
			"engage_km": float(_rules.engage_km), "dogfight_km": DOGFIGHT_KM, "keep_away": KEEP_AWAY, "turn": TURN,
			"reserve": float(_rules.fuel_reserve), "radius_share": float(_rules.radius_share), "most_on_one": MOST_ON_ONE})
	economy.facility_captured.connect(_on_captured)


# ---------------------------------------------------------------- what aircraft can do

## How far from its airfield a unit can work and still get home, in km.
func radius_km(u: Unit) -> float:
	return u.fuel_km * float(_rules.radius_share)


## The finished airfields of a country, and the decks of its carriers.
func airfields(side: int) -> Array[Facility]:
	var out := _economy.production.places(side, "air").filter(func(f: Facility) -> bool: return f.done)
	out.append_array(_army.navy.decks(side))
	return out


## Can a unit land there at all? Big and heavy aircraft cannot land on a ship.
func _fits(u: Unit, f: Facility) -> bool:
	return f.ship == null or _army.navy.fits_deck(u.kind)


## Could it take off now?
func ready(u: Unit) -> bool:
	return u.fuel >= LOADED and (u.ammo_days <= 0.0 or u.ammo >= LOADED) and u.strength >= BEATEN \
			and u.base != null and u.base.strength >= float(_rules.closed_below) and u.refit_to == ""


## Does a country know of an aircraft in the air? It sees it, also by radar, or it
## is over its own land, where people look up and telephone. (WarField::spotted does
## not know about radar: where it says no, the script looks again.)
func spotted(side: int, q: Unit) -> bool:
	return _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) == side or _combat.sees(side, q.position) \
			or _combat.missiles.radar_sees(side, q.position)


## The player's radar stations show aircraft that nobody else sees. (Army calls
## this whenever it has worked out what the player can see.)
func look_at_radar() -> void:
	if _army == null or not _combat.missiles.has_radar(_army.player):
		return
	for q in _army.aircraft():
		if q.visible or not q.flying or not q.alive or q.side == _army.player or not _combat.missiles.radar_sees(_army.player, q.position):
			continue
		q.visible = true
		if not q.seen and _politics.at_war(_army.player, q.side):
			message.emit("Radar: %s %s." % [_politics.countries[q.side].name, q.name], "warn")
		q.seen = true
		q.last_seen = q.position


## For the unit card: why a missile launcher cannot fire now ("" if it can).
func why_no_missiles(u: Unit) -> String:
	return _combat.missiles.why_not(u)


## May this country's aircraft fly over a place? In peace they stay out of
## other countries.
func _open_sky(side: int, at: Vector2) -> bool:
	var holder := _politics.owner_of(HexGrid.hex_at(at.x, at.y))
	return _politics.may_enter(side, holder)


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
		return "%s is full (%d aircraft units)." % [f.name, _economy.production.most_aircraft(f)]
	if not _fits(u, f):
		return "%s cannot land on a ship." % u.name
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
	# Most aircraft just fly on; the field hands over those to which something
	# happens, one by one.
	var field := _army.sync()
	var u: Unit = field.fly_on(true, hours, _army.player, _politics.owner)
	while u != null:
		if not u.flying and ready(u):
			_take_off(u)
		if u.flying:
			_fly(u, hours)
		u = field.fly_on(false, hours, _army.player, _politics.owner)
	var flying := field.flying_count()
	if flying > 1:
		_fight(dt)
	if flying > 0:
		_air_defence()
		_scramble()
		_radar_timer += dt
		if _radar_timer >= RADAR_EVERY:
			_radar_timer = 0.0
			_rise_on_radar()
	_timer += dt
	var turn := HOUR / _politics.turns()
	while _timer >= turn:
		_timer -= turn
		_turn = _turn % _politics.turns() + 1
		var side := _politics.on_turn(_turn)
		if not _politics.countries[side].surrendered:
			_repair_buildings(side)
			_think(side)
	if _losses:
		_losses = false
		_army.remove_dead()


## An hour of repairs on a country's bombed buildings.
func _repair_buildings(side: int) -> void:
	var all := _economy.buildings_of(side)
	if _whole.has(side) and is_same(_whole[side], all):
		return
	var whole := true
	for f in all:
		if f.strength >= 100.0:
			continue
		whole = false
		if theaters.repairs(side, theaters.zone_of_hex[f.hex]):
			var points := minf(100.0 - f.strength, float(_rules.building_repair) / 24.0)
			f.strength += points
			_economy.of(side).treasury -= points / 100.0 * float(_rules.repair_cost) * _economy.price_of(side, f.kind)
	if whole:
		_whole[side] = all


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


## (WarField.fly in native/src/war_field_flying.cpp does the same for a unit that
## just flies on. CHANGE BOTH TOGETHER.)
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
	var foe := u.target if not u.going_home and u.mission != "strike" else null
	u.circling = STRAIGHT
	if d <= km and not u.going_home and (foe != null or u.mission == "patrol"):
		# It holds over the place, or fights there.
		if foe != null:
			_turn_to(u, Globe.delta(u.position, foe.position).x)
		if foe == null or u.missile_km <= 0.0:
			u.circling = HOLDING if foe == null else DOGFIGHT
		u.position = to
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
			return _army.field.fighting_place(u, u.target)
		"patrol":
			# Fighters on patrol go after what they see near their place.
			if u.damage_air > 0.0 and u.line == "fighter":
				u.target = _enemy_aircraft(u, u.aim, maxf(CHASE_KM, u.missile_km)) if u.ammo > 0.0 else null
			if u.target != null:
				return _army.field.fighting_place(u, u.target)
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
		if not u.based:
			u.look_at_base()
		return u.base
	u.base = _refuge(u)
	return u.base


## The nearest own airfield within reach, better one with room.
func _refuge(u: Unit) -> Facility:
	var best: Facility = null
	var best_score := INF
	for f in airfields(u.side):
		var km := Globe.distance(f.position, u.position)
		if km > u.fuel_km * u.fuel / 100.0 or not _fits(u, f):
			continue
		var score := km + (0.0 if _economy.production.room(f) > 0 else 10000.0)
		if score < best_score:
			best_score = score
			best = f
	return best


func _land(u: Unit) -> void:
	u.flying = false
	u.going_home = false
	u.circling = STRAIGHT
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

## Aircraft of countries at war fire at each other: missiles from far away, guns
## when they are close.
func _fight(dt: float) -> void:
	var hours := dt / HOUR
	var field := _army.field
	var u: Unit = field.next_fight(true, hours, _politics.owner)
	while u != null:
		var foe: Unit = field.fight_foe(u, hours, _politics.owner)
		if foe != null:
			if u.missile_km > 0.0 and u.ammo > 0.0:
				_fire_missiles(u, foe, dt)
			else:
				_fire_guns(u, foe, dt)
		u = field.next_fight(false, hours, _politics.owner)


## Strength taken off `foe` by so many hours of fire.
func _air_damage(u: Unit, foe: Unit, hours: float) -> float:
	# A slow aircraft hardly gets a shot at a much faster one.
	var chance := minf(1.0, u.speed_kmh / foe.speed_kmh)
	return u.damage_air * hours * chance * (u.strength / 100.0 * 0.7 + 0.3) / foe.defence * _rng.randf_range(0.6, 1.4)


func _fire_guns(u: Unit, foe: Unit, dt: float) -> void:
	var hours := dt / HOUR
	if u.line == "fighter" and u.missile_km <= 0.0:
		u.ammo = maxf(0.0, u.ammo - 100.0 * hours / (u.ammo_days * 24.0))
	u.last_fired = _army.time
	u.cooldown -= dt
	if u.cooldown <= 0.0:
		u.cooldown = 1.5
		_show_fire("tracer", 0.45, u, foe)
	_combat.damage(foe, _air_damage(u, foe, hours) * (float(_rules.last_gun) if u.missile_km > 0.0 else 1.0), u)


## One salvo, and then a while to aim the next. All salvos of a load together
## do as much as guns would in the time that their ammunition lasts.
func _fire_missiles(u: Unit, foe: Unit, dt: float) -> void:
	u.cooldown -= dt
	if u.cooldown > 0.0:
		return
	u.cooldown = float(_rules.salvo_hours) * HOUR
	u.last_fired = _army.time
	_show_fire("missile", 0.9, u, foe)
	_combat.damage(foe, _air_damage(u, foe, u.ammo_days * 24.0 / float(_rules.salvos)), u)
	u.ammo -= 100.0 / float(_rules.salvos)
	if u.ammo < 1.0:
		u.ammo = 0.0


## `life`: how many real seconds it is drawn.
func _show_fire(kind: String, life: float, u: Unit, foe: Unit) -> void:
	if _combat.sees(_army.player, u.position) or _combat.sees(_army.player, foe.position):
		_combat.effects.append({"kind": kind, "from": u.position, "to": foe.position, "age": 0.0,
				"life": life, "own": u.side == _army.player, "a": u, "b": foe})


## Guns and missiles on the ground fire at enemy aircraft that cross their sky.
## A fast aircraft flies tens of km in one tick, so what counts is how long its
## way of this tick lay inside the circle they cover. Each regiment fires at one
## aircraft unit at a time: the one that is longest within its reach.
func _air_defence() -> void:
	for u: Unit in _army.sync().flak():
		var picked := _army.field.pick_aircraft(u)
		if picked.is_empty():
			continue  # another one has just shot it down
		var foe: Unit = picked[0]
		var longest: float = picked[1]
		u.ammo = maxf(0.0, u.ammo - 100.0 * longest / (u.ammo_days * 24.0))
		u.last_fired = _army.time
		if u.range_air_km > MISSILES_FROM_KM:
			if _army.time - _shown.get(u.id, -10.0) >= 1.5:  # (these are no steady fire)
				_shown[u.id] = _army.time
				_show_fire("missile", 0.9, u, foe)
		elif _combat.sees(_army.player, u.position) or _combat.sees(_army.player, foe.position):
			_show_fire("tracer", 0.45, u, foe)
			_combat.effects.append({"kind": "puff", "at": foe.position, "age": 0.0, "life": 0.6, "b": foe})
		_combat.damage(foe, u.damage_air * longest * (u.strength / 100.0 * 0.7 + 0.3) / foe.defence
				* _rng.randf_range(0.6, 1.4), u)


## The nearest enemy aircraft in the air that a unit's country sees, within
## `km` of a place.
func _enemy_aircraft(u: Unit, around: Vector2, km: float) -> Unit:
	return _army.sync().nearest_aircraft(u.side, u.position, around, km, _politics.owner)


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
	for q: Unit in _army.sync().enemies_below(u.side, u.position, maxf(float(_rules.bombs_spread_km), 5.0)):
		if not q.alive:
			continue
		var d := Globe.distance(q.position, u.position)
		if d < float(_rules.bombs_spread_km) and q != foe:
			_combat.damage(q, power * 0.5 / q.defence, u)
		# The troops below shoot back with what they have.
		if d < 5.0 and q.fights() and q.alive and u.alive:
			_combat.damage(u, q.damage_per_day * float(_rules.ground_fire) * q.strength / 100.0 / u.defence, q)
	if u.alive:
		_go_home(u)


## A building is hit by bombs or a missile.
func bombed(f: Facility, power: float) -> void:
	f.strength = maxf(0.0, f.strength - power)
	_whole.erase(f.owner)


func _hit_building(u: Unit, f: Facility, power: float, how := "bombed") -> void:
	var before := f.strength
	bombed(f, power)
	if f.owner != _army.player and u.side != _army.player:
		return
	# Not every raid is news: only when it gets a quarter worse.
	if ceili(before / 25.0) == ceili(f.strength / 25.0) and before < 100.0:
		return
	var tone := "good" if u.side == _army.player else "bad"
	message.emit("%s %s %s%s: %s." % [u.name, how, "" if f.owner == _army.player else "the %s " % _politics.countries[f.owner].name,
			f.name, "out of action" if f.strength <= 0.0 else "%d%% left" % ceili(f.strength)], tone)


# ---------------------------------------------------------------- airfields lost

## An airfield changed hands. Aircraft on it get away if they have the fuel and
## another airfield is near enough.
func _on_captured(f: Facility, was: int) -> void:
	for u in _army.aircraft():
		if u.base != f or not u.alive or u.side == f.owner:
			continue
		if u.flying:
			u.look_at_base()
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
	var ready_ones := _army.field.scramblers(_army.player, _politics.owner)
	if ready_ones.is_empty():
		return
	var chased := {}  # enemy aircraft -> how many are after it
	for u in _army.aircraft():
		if u.mission == "intercept" and u.target != null:
			chased[u.target] = chased.get(u.target, 0) + 1
	for u: Unit in ready_ones:
		if u.line != "fighter" or not _is_idle(u) or not _politics.is_at_war(u.side):
			continue
		var foe := _enemy_aircraft(u, u.base.position, radius_km(u))
		if foe == null or chased.get(foe, 0) >= MOST_ON_ONE or (_stance(u) != Unit.Stance.ATTACK \
				and _politics.owner_of(HexGrid.hex_at(foe.position.x, foe.position.y)) != u.side):
			continue
		_give(u, "intercept", foe.position)
		u.target = foe
		chased[foe] = chased.get(foe, 0) + 1


## Bombers on their way to a country with radar are seen before they cross the
## border, and radar shows where they are heading: its fighters rise at once.
func _rise_on_radar() -> void:
	var radar := _combat.missiles
	if not radar.radar_at_war():
		return
	for q in _army.aircraft():
		if not q.flying or not q.alive or q.mission != "strike" or q.going_home:
			continue
		var side := _politics.owner_of(HexGrid.hex_at(q.aim.x, q.aim.y))
		if side <= 0 or not _politics.at_war(side, q.side) or not radar.has_radar(side) or not radar.radar_sees(side, q.position):
			continue
		var after_it := 0
		var ready_ones: Array[Unit] = []
		for u in _army.aircraft_of(side):
			if u.mission == "intercept" and u.target == q:
				after_it += 1
			elif u.line == "fighter" and _is_idle(u) and Globe.distance(u.base.position, q.position) <= radius_km(u):
				ready_ones.append(u)
		if ready_ones.is_empty() or after_it >= MOST_ON_ONE:
			continue
		ready_ones.sort_custom(func(a: Unit, b: Unit) -> bool:
				var da := Globe.distance_squared(a.position, q.position)
				var db := Globe.distance_squared(b.position, q.position)
				return da < db if da != db else a.id < b.id)
		for u: Unit in ready_ones.slice(0, MOST_ON_ONE - after_it):
			_give(u, "intercept", q.position)
			u.target = q


## Is it ready to be sent out, without an order of the player?
func _is_idle(u: Unit) -> bool:
	return u.alive and not u.flying and u.mission == "" and u.strength >= FIT and ready(u) \
			and _stance(u) in [Unit.Stance.DEFEND, Unit.Stance.ATTACK]


## Once a game hour for each country: missions for aircraft that have none.
func _think(side: int) -> void:
	if _army.cheats.has("still", side):
		return
	var war := _politics.is_at_war(side)
	for u in _army.aircraft_of(side):
		if not _is_idle(u):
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
	for q in _army.aircraft():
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
	var best: Unit = _army.sync().bomb_target(u.side, u.base.position, radius_km(u) * 0.95, _army.time, attack, _politics.owner)
	if best == null or not _army.navy.is_hidden(best):
		return best
	# The field does not know that nobody sees a submarine: look for another one.
	best = null
	var best_d := INF
	for q: Unit in _army.field.enemies_below(u.side, u.base.position, radius_km(u) * 0.95):
		var d := Globe.distance(q.position, u.base.position)
		if d < best_d and q.alive and q.mobile and q.domain != "air" and _army.navy.knows(u.side, q) \
				and (attack or _politics.owner_of(HexGrid.hex_at(q.position.x, q.position.y)) == u.side):
			best_d = d
			best = q
	return best


## Scouts fly to a different place each time: over their own troops (or towns,
## if no troops are in reach), or with
## `attack` over the enemy's towns, buildings and where units were last seen.
func _send_scout(u: Unit, attack: bool) -> void:
	var reach := radius_km(u) * 0.9
	var places := _army.sync().troops_within(u.side, u.base.position, reach, attack and u.side == _army.player)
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
		return "[color=#ff7a6b]On the ground: the airfield is bombed out[/color]" if u.base.ship == null \
				else "[color=#ff7a6b]On deck: %s is too badly hurt to launch aircraft[/color]" % u.base.name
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
