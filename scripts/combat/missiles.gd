## Missiles: missiles that attack targets on the ground, from launch to impact, the
## air defence that shoots them down, and the radar stations that see them coming.
##
## A launcher (Unit.strike_km) is a missile site or a regiment on vehicles. It
## fires a salvo at an enemy building or unit within reach: when the player says so
## (right-click), or by itself if it is set to Attack. Computer countries fire at
## what matters most to the enemy, like their bombers.
##
## Every missile is a flight of its own (`flights`), and flies slower than in life
## so that it can be watched:
## - ballistic: high up and over. It can only be shot down on its way down, and only
##   by the air defence of the last decades.
## - cruise: low and straight. Radar sees it late, but any air-defence missile has a
##   chance.
## Air defence (stops_ballistic, stops_cruise in data/units.json) sends an
## interceptor (`shots`), and may try again if that misses. It aims better when a
## radar station of its country follows the missile.
##
## Radar stations (Unit.radar_km) see everything in the air, also aircraft (see
## AirForce.spotted), but nothing on the ground.
##
## Combat calls step() ten times a sim second. Rules: "missiles" in data/units.json.
class_name Missiles
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
## Every so many turns of its generals, a country counts its launchers, air defence
## and radar stations again. (Going through all units each time would cost too much.)
const COUNT_EVERY := 24
## At most so many interceptors are on their way to one missile.
const MOST_SHOTS := 2
const SHOT_SECONDS := 0.8
## The missiles of a salvo leave one after the other, so many sim seconds apart.
const APART := 0.5
## A radar station weaker than this is blind.
const BLIND_BELOW := 30.0

## The missiles in the air, each a Dictionary: "id", "side", "by" (the launcher),
## "cruise", "from", "to" (where it comes down), "time" (sim seconds since launch;
## below 0 it still waits), "lasts", "strike", "salvo" (a key of `salvos`),
## "tracked" (the player knows where it is now), "tried" (air-defence unit id ->
## when it may fire at it again).
var flights: Array = []
## Interceptors: "from", "at" (the id of a flight), "time", "hits", "side", "name".
var shots: Array = []
## What became of each salvo with missiles still flying: "side", "against", "what",
## "building", "left", "hit", "down", "told".
var salvos := {}

var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _economy: Economy
var _rules := {}
var _rng := RandomNumberGenerator.new()
var _next_id := 1
var _timer := 0.0
var _turn := 0
# Country -> {"launchers", "guards", "radars"}: its units of these sorts, and how
# many turns ago they were counted.
var _known := {}
var _age := {}
## Missile number -> the air defence near its way (see _near).
var _close := {}
# Launcher id -> sim time from which it may fire again.
var _rests := {}


func setup(politics: PoliticalMap, army: Army, combat: Combat, economy: Economy) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_economy = economy
	_rules = army.types.missiles
	_rng.seed = MapNoise.SEED + 41
	# A new site or regiment counts at once.
	economy.installation_ready.connect(_on_site_ready)
	economy.production.trained.connect(_on_trained)


func _on_site_ready(_f: Facility, u: Unit) -> void:
	_age.erase(u.side)


func _on_trained(u: Unit, _f: Facility) -> void:
	_age.erase(u.side)


# ---------------------------------------------------------------- who has what

func _count(side: int) -> Dictionary:
	if not _age.has(side) or not _known.has(side):
		var found := {"launchers": [], "guards": [], "radars": []}
		for u in _army.of_side(side):
			if not u.alive:
				continue
			if u.strike_km > 0.0:
				found.launchers.append(u)
			elif u.radar_km > 0.0:
				found.radars.append(u)
			if u.range_air_km > 0.0 and _entry(u).has("stops_cruise"):
				found.guards.append(u)
		_known[side] = found
		_age[side] = 0
		_close.clear()
	return _known[side]


## Units were put on the map or changed sides in some other way (sandbox mode,
## a new country): count them again when next asked.
func look_again() -> void:
	_age.clear()
	_close.clear()


func _entry(u: Unit) -> Dictionary:
	return _army.types.kinds[u.kind]


## Does a radar station of this country see something in the air there? `low`: it
## flies close to the ground; `high`: far above the air.
func radar_sees(side: int, at: Vector2, low := false, high := false) -> bool:
	var share := float(_rules.low_radar) if low else float(_rules.high_radar) if high else 1.0
	for u: Unit in _count(side).radars:
		if u.alive and u.side == side and u.strength >= BLIND_BELOW and Globe.distance(u.position, at) <= u.radar_km * share:
			return true
	return false


func has_radar(side: int) -> bool:
	return not (_count(side).radars as Array).is_empty()


## Has any country at war a radar station?
func radar_at_war() -> bool:
	return _politics.country_list().any(func(c: Country) -> bool: return _politics.is_at_war(c.id) and has_radar(c.id))


# ---------------------------------------------------------------- where a missile is

## How far on its way a missile is, 0 to 1. `ahead`: so many sim seconds later.
static func share_of(f: Dictionary, ahead := 0.0) -> float:
	return clampf((f.time + ahead) / f.lasts, 0.0, 1.0)


## The point on the ground below it.
static func place_of(f: Dictionary, share: float) -> Vector2:
	return Globe.wrap(f.from + Globe.delta(f.from, f.to) * share)


## How high it is: 0 on the ground, 1 at the top of a ballistic missile's way.
static func height_of(f: Dictionary, share: float) -> float:
	return 0.0 if f.cruise else 4.0 * share * (1.0 - share)


## How long a missile flies, in sim seconds.
func seconds_for(km: float, cruise: bool) -> float:
	return maxf(1.0, km / float(_rules.cruise_km_s)) if cruise else float(_rules.ballistic_base) + km / float(_rules.ballistic_km_s)


## Does a country know where a missile is? Its radar or somebody else sees it, or
## it is over its own land.
func _follows(side: int, f: Dictionary, at: Vector2) -> bool:
	return _politics.owner_of(HexGrid.hex_at(at.x, at.y)) == side or _combat.sees(side, at) \
			or radar_sees(side, at, f.cruise, height_of(f, share_of(f)) > 0.35)


# ---------------------------------------------------------------- firing

## Why a launcher cannot fire now ("" if it can).
func why_not(u: Unit) -> String:
	if u.strike_km <= 0.0:
		return "%s has no missiles." % u.name
	if u.at_sea():
		return "%s is at sea." % u.name
	if u.refit_to != "":
		return "%s is getting new weapons." % u.name
	if u.ammo < 100.0 / float(_entry(u).salvos) - 0.01:
		return "%s has no missiles ready: %d%% loaded. New ones come from your military goods." % [u.name, u.ammo]
	var wait: float = _rests.get(u.id, 0.0) - _army.time
	if wait > 0.0:
		return "%s is getting ready to fire again: %s." % [u.name, Words.duration(wait / HOUR)]
	return ""


## The player's order: a salvo at an enemy unit or building (the other is null).
## Returns "" or the reason why not.
func order_fire(u: Unit, enemy: Unit, building: Facility) -> String:
	var owner := enemy.side if enemy != null else building.owner
	if not _politics.at_war(u.side, owner):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[owner].name
	if enemy != null and enemy.flying:
		return "These missiles only hit targets on the ground."
	var at := building.position if enemy == null else enemy.position if enemy.visible or not enemy.seen else enemy.last_seen
	var km := Globe.distance(u.position, at)
	if km > u.strike_km:
		return "That is %d km away. The missiles of %s fly %d km." % [km, u.name, u.strike_km]
	var refused := why_not(u)
	if refused == "":
		if u.is_moving() and u.domain != "sea":
			_army.halt(u)  # they fire standing still
			u.player_order = false
			u.home = u.position
		_launch(u, at, building, enemy.name if enemy != null else building.name, owner)
	return refused


func _launch(u: Unit, at: Vector2, building: Facility, what: String, against: int) -> void:
	var entry := _entry(u)
	var cruise := u.line == "cruise" or u.domain == "sea"
	# A hurt unit has fewer launchers left.
	var count := maxi(1, ceili(float(entry.salvo) * u.strength / 100.0))
	var salvo := _next_id
	salvos[salvo] = {"side": u.side, "against": against, "what": what, "building": building, "left": count, "hit": 0, "down": 0, "told": false}
	for i in count:
		var off := Vector2(_rng.randfn(), _rng.randfn()) * float(entry.miss_km)
		var to := Globe.wrap(at + off)
		flights.append({"id": _next_id, "side": u.side, "by": u, "cruise": cruise, "from": u.position, "to": to,
				"time": -APART * i, "lasts": seconds_for(Globe.distance(u.position, to), cruise), "strike": float(entry.strike),
				"salvo": salvo, "tracked": u.side == _army.player, "tried": {}})
		_next_id += 1
	u.ammo = maxf(0.0, u.ammo - 100.0 / float(entry.salvos))
	u.last_fired = _army.time
	_rests[u.id] = _army.time + float(_rules.rest_hours if u.side == _army.player else _rules.think_rest_hours) * HOUR
	if u.side == _army.player or _combat.sees(_army.player, u.position):
		_combat.effects.append({"kind": "flash", "at": u.position, "age": 0.0, "life": 0.6})


# ---------------------------------------------------------------- time

func step(dt: float) -> void:
	if _army == null:
		return  # a test without missiles
	if not flights.is_empty():
		_fly(dt)
	_timer += dt
	var turn := HOUR / _politics.turns()
	while _timer >= turn:
		_timer -= turn
		_turn = _turn % _politics.turns() + 1
		var side := _politics.on_turn(_turn)
		if _age.has(side):
			_age[side] += 1
			if _age[side] >= COUNT_EVERY:
				_age.erase(side)
		if _politics.is_at_war(side) and not _politics.countries[side].surrendered and not _army.cheats.has("still", side):
			_think(side)


func _fly(dt: float) -> void:
	_shots_fly(dt)
	var guards := _guards()
	var landed: Array = []
	for f: Dictionary in flights:
		f.time += dt
		if f.time < 0.0:
			continue
		var share := share_of(f)
		var at := place_of(f, share)
		if f.side != _army.player:
			f.tracked = _army.cheats.see_all or _follows(_army.player, f, at)
			if f.tracked and not salvos[f.salvo].told and _politics.at_war(_army.player, f.side):
				salvos[f.salvo].told = true
				_warn(f)
		if share >= 1.0:
			landed.append(f)
		elif f.cruise or share >= float(_rules.from_share):
			_defend(f, at, guards)
	for f: Dictionary in landed:
		flights.erase(f)
		_close.erase(f.id)
		_strike(f)
	if flights.is_empty():
		shots.clear()
		_close.clear()


## The air defence of all countries at war with somebody whose missiles are flying:
## country -> its units that can shoot missiles down.
func _guards() -> Dictionary:
	var out := {}
	var from := {}
	for f: Dictionary in flights:
		from[f.side] = true
	for c in _politics.country_list():
		if from.keys().any(func(side: int) -> bool: return _politics.at_war(c.id, side)):
			var list: Array = _count(c.id).guards
			if not list.is_empty():
				out[c.id] = list
	return out


## Those of the guards that this missile can come close to in the next sim second.
## Asking all of them ten times a second would take most of the time of a big war.
func _near(f: Dictionary, at: Vector2, side: int, guards: Array) -> Array:
	var known: Dictionary = _close.get(f.id, {})
	if known.is_empty() or f.time >= known.until or f.time < known.since:
		known = {"since": f.time, "until": f.time + 1.0}
		_close[f.id] = known
	if not known.has(side):
		# It flies so far until then, and the guards move a little too.
		var more: float = Globe.distance(f.from, f.to) / f.lasts * 1.2 + 15.0
		known[side] = guards.filter(func(u: Unit) -> bool: return Globe.distance(u.position, at) <= u.range_air_km + more)
	return known[side]


## Everybody who can reach this missile and is ready fires at it.
func _defend(f: Dictionary, at: Vector2, guards: Dictionary) -> void:
	var coming := shots.filter(func(s: Dictionary) -> bool: return s.at == f.id).size()
	var what := "stops_cruise" if f.cruise else "stops_ballistic"
	var one := 100.0 / float(_rules.shots)
	for side: int in guards:
		if not _politics.at_war(side, f.side):
			continue
		var by_radar := -1  # not asked yet
		for u: Unit in _near(f, at, side, guards[side]):
			if coming >= MOST_SHOTS:
				return
			var chance: float = _entry(u).get(what, 0.0)
			if chance <= 0.0 or not u.alive or u.side != side or u.ammo < one or f.tried.get(u.id, -1.0) > f.time \
					or Globe.distance(u.position, at) > u.range_air_km:
				continue
			if by_radar < 0:
				by_radar = int(radar_sees(side, at, f.cruise, height_of(f, share_of(f)) > 0.35))
			chance *= (0.4 + 0.6 * u.strength / 100.0) * (1.0 if by_radar == 1 else float(_rules.without_radar))
			f.tried[u.id] = f.time + float(_rules.reload_s)
			u.ammo -= one
			u.last_fired = _army.time
			shots.append({"from": u.position, "at": f.id, "time": 0.0, "hits": _rng.randf() < chance, "side": side, "name": u.name})
			coming += 1


func _shots_fly(dt: float) -> void:
	for i in range(shots.size() - 1, -1, -1):
		var s: Dictionary = shots[i]
		s.time += dt
		if s.time < SHOT_SECONDS:
			continue
		shots.remove_at(i)
		var f: Variant = flight(s.at)
		if f == null or not s.hits:
			continue
		flights.erase(f)
		if f.tracked or s.side == _army.player:
			_combat.effects.append({"kind": "boom", "at": place_of(f, share_of(f)), "age": 0.0, "life": 0.7, "radius": 1.5})
		salvos[f.salvo].down += 1
		_one_less(f)


## A missile in the air by its number, or null.
func flight(id: int) -> Variant:
	for f: Dictionary in flights:
		if f.id == id:
			return f
	return null


# ---------------------------------------------------------------- impact

func _strike(f: Dictionary) -> void:
	var salvo: Dictionary = salvos[f.salvo]
	var blast := float(_rules.blast_km)
	var hit := false
	var f_side: int = f.side
	if f_side == _army.player or salvo.against == _army.player or _combat.sees(_army.player, f.to):
		_combat.effects.append({"kind": "boom", "at": f.to, "age": 0.0, "life": 1.2, "radius": 3.0})
	var building: Facility = salvo.building
	if building != null and _politics.at_war(f_side, building.owner) and building in _economy.facilities:
		var near := 1.0 - Globe.distance(f.to, building.position) / blast
		if near > 0.0:
			_army.air.bombed(building, f.strike * near * _rng.randf_range(0.8, 1.2))
			hit = true
	for q: Unit in _army.sync().enemies_below(f_side, f.to, blast):
		if not q.alive:
			continue
		var near := 1.0 - Globe.distance(f.to, q.position) / blast
		if near <= 0.0:
			continue
		# Troops are spread out; a site or a fort is not.
		var share := float(_rules.on_troops) if q.mobile else 1.0
		_combat.damage(q, f.strike * near * share * _rng.randf_range(0.8, 1.2) / q.defence, f.by)
		hit = true
	if hit:
		salvo.hit += 1
	_one_less(f)


## A missile is gone. After the last of its salvo the player hears how it went.
func _one_less(f: Dictionary) -> void:
	var salvo: Dictionary = salvos[f.salvo]
	salvo.left -= 1
	if salvo.left > 0:
		return
	salvos.erase(f.salvo)
	var own: bool = salvo.side == _army.player
	if not own and salvo.against != _army.player:
		return
	var parts := PackedStringArray()
	if salvo.hit > 0:
		parts.append("%d hit" % salvo.hit)
	if salvo.down > 0:
		parts.append("%d shot down" % salvo.down)
	if parts.is_empty():
		parts.append("all missed")
	var building: Facility = salvo.building
	if building != null and salvo.hit > 0:
		parts.append("out of action" if building.strength <= 0.0 else "%d%% of it left" % ceili(building.strength))
	message.emit("%s on %s: %s." % ["Your missiles" if own else "%s missiles" % _politics.countries[salvo.side].name, salvo.what,
			", ".join(parts)], ("good" if salvo.hit > 0 else "") if own else ("bad" if salvo.hit > 0 else "good"))


## Something is coming: from whom, about where, and when.
func _warn(f: Dictionary) -> void:
	var near := ""
	var best := INF
	for city in _politics.cities:
		var d := Globe.distance_squared(city.position, f.to)
		if d < best:
			best = d
			near = city.name
	message.emit("%s missiles from %s! Impact near %s in about %s." % ["Cruise" if f.cruise else "Ballistic",
			_politics.countries[f.side].name, near, Words.duration((f.lasts - f.time) / HOUR)], "bad")


# ---------------------------------------------------------------- acting by themselves

## Once a game hour for each country at war.
func _think(side: int) -> void:
	var own := side == _army.player
	for u: Unit in _count(side).launchers:
		if not u.alive or u.side != side or (u.is_moving() and u.domain != "sea") or (own and (not u.mobile or u.player_order or u.stance != Unit.Stance.ATTACK)):
			continue
		if why_not(u) != "" or (not own and _economy.of(side).stock.mil < Supply.TROOPS_FIRST):
			continue  # (its troops need what ammunition there is)
		var target := _pick(u)
		if target != null:
			_launch(u, target.position, target, target.name, target.owner)


## The enemy building that is worth most, the nearer the better.
func _pick(u: Unit) -> Facility:
	var best: Facility = null
	var best_score := INF
	for c in _politics.country_list():
		if not _politics.at_war(u.side, c.id):
			continue
		for f in _economy.buildings_of(c.id):
			if not f.done or f.strength < 25.0:
				continue
			var km := Globe.distance(f.position, u.position)
			var score := km / float(AirForce.PREFERRED.get(f.kind, 1.0))
			if km <= u.strike_km and score < best_score:
				best_score = score
				best = f
	return best
