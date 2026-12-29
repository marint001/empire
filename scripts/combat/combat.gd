## Combat: units firing at each other, artillery shells, damage and losses,
## repair, and the capture of land. Ported from the prototype's fireUnit,
## dmgUnit, capture and flip, with 1900 weapons at their real ranges.
##
## step(dt) is called for every fixed simulation step, after Army.step.
## The numbers come from data/units.json (see its "_help" notes).
##
## The volleys, shells and damage themselves are worked out in C++ (WarField.fire
## in native/src/war_field.cpp); this class does the rest.
##
## How a volley works (the prototype's rule): each unit that can fight waits
## `fire_seconds` between volleys. It fires at its attack target if that is
## in range and seen, otherwise at the nearest enemy it can see in range.
## Rifles hit at once; artillery shells land a moment later and hurt every
## enemy near where they fall. Damage is scaled by the shooter's strength
## (a unit at half strength hits about 65% as hard), by luck, and by the
## target's cover: terrain, standing still (dug in), and a nearby own fort.
class_name Combat
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

## Sim seconds in a game day (24 h × 60 min ÷ 5 min).
const SIM_SECONDS_PER_DAY := 288.0
## Land is captured, and units repaired, once per sim second.
const CAPTURE_EVERY := 1.0
## So many hexes of a pocket change hands in one step, on the Earth.
const POCKET_HEXES_A_STEP := 40

## Effects for UnitLayer to draw, each a Dictionary with "kind" ("tracer",
## "shell", "flash", "boom" or "puff"), positions, "age" and "life" in real
## seconds. UnitLayer ages them and removes old ones.
var effects: Array = []
## Counts for the player's war record.
var stats := {"enemy_lost": 0, "own_lost": 0, "land_taken": 0}

## Missiles against targets on the ground, and radar (set up by AirForce).
var missiles := Missiles.new()

var _army: Army
var _politics: PoliticalMap
var _world: WorldMap
var _types: UnitTypes
## Set by the game: units recover faster where supply is good.
var supply: Supply
## Set by the game: an army short of military goods cannot recover strength.
var economy: Economy
## Set by Alliances.
var alliances: Alliances
var _capture_timer := 0.0
var _rng := RandomNumberGenerator.new()
var _contact_timer := 0.0
## For saved games only: which units had which enemies near them (see
## before_saving; while playing, Army.field knows it).
var contacts := PackedInt64Array()
# The same: the shells in the air.
var _shells: Array = []
# Set when a unit was destroyed, so Army removes it.
var _deaths := false
# The pocket search running on a worker thread (-1 when none), and its result.
var _pocket_task := -1
# Is it done, and its result being handed over?
var _pocket_known := false
var _pocket_result: Array = []
# Firing and capture run 10 times a sim second, not every 0.02 s step.
const TICK := 0.1
var _tick_timer := 0.0

## Units move at most about 2.5 km per sim second (a train), so two units
## closing on each other cover at most this much before the next scan.
const CONTACT_MARGIN_KM := 6.0
## An enemy this near is a threat to a unit (see threats).
const THREAT_KM := 26.0


func setup(world: WorldMap, politics: PoliticalMap, army: Army) -> void:
	_world = world
	_politics = politics
	_army = army
	_types = army.types
	_rng.seed = MapNoise.SEED + 7


func step(dt: float) -> void:
	_tick_timer += dt
	if _tick_timer < TICK - 1e-6:
		return
	dt = _tick_timer
	_tick_timer = 0.0
	_finish_pockets(false)
	_contact_timer -= dt
	if _contact_timer <= 0.0:
		_contact_timer = 1.0
		scan_contacts()
	# Only units with an enemy close enough can fire this sim second. That keeps
	# fast speeds cheap: most units are nowhere near an enemy.
	_army.sync().fire(dt, _army.time, _army.player, _rng, effects)
	_count_losses()
	missiles.step(dt)
	_army.navy.step(dt)
	# Capture and repair are checked once per sim second; that is plenty.
	_capture_timer += dt
	if _capture_timer >= CAPTURE_EVERY:
		_repair(_capture_timer)
		_capture_timer = 0.0
		_capture()
	if _deaths:
		_deaths = false
		_army.remove_dead()


## Once a sim second: which fighting units have an enemy within reach, and which
## enemy units are near each unit?
func scan_contacts() -> void:
	_army.sync().scan(_types.capture_blocked_km, CONTACT_MARGIN_KM)


## Sim seconds since the last tick, to draw what flies smoothly.
func since_tick() -> float:
	return _tick_timer


## Can a country see a point right now?
func sees(side: int, p: Vector2) -> bool:
	return _army.sync().sees(side, p)


## The enemy units near a unit (within about 25 km) that can fight and that
## its country can see.
func threats(u: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	var found := _army.sync().threats(u, THREAT_KM)
	if not found.is_empty():
		out.assign(found)
	return out


## SaveGame calls these around a save and after loading one.
func before_saving() -> void:
	# A loaded game starts with a fresh look around, so this one takes one too:
	# then both go on in exactly the same way.
	_army.look_again()
	_army.update_visibility()
	contacts = _army.sync().pack_contacts()
	_shells = _army.field.pack_shells()


func after_loading() -> void:
	_army.sync().unpack_contacts(contacts)
	_army.field.unpack_shells(_shells)
	_army.field.set_in_air(_army.units.filter(func(u: Unit) -> bool: return u.flying and u.alive))
	contacts = PackedInt64Array()
	_shells = []


# ---------------------------------------------------------------- firing

## How well a unit's weapons work on another unit: 1.0 is infantry of 1900
## against infantry of 1900. Rifles hardly hurt a tank, and every newer model
## stands more.
static func against(u: Unit, target: Unit) -> float:
	return WarField.against(u, target)


## Take strength off a unit after its cover, and destroy it at 0.
func damage(target: Unit, amount: float, by: Unit) -> void:
	_army.sync().hit(target, amount, by, _army.time)
	_count_losses()


## What the fire of the last moment did: men lost, and units destroyed.
func _count_losses() -> void:
	var results := _army.field.take_results()
	if results.is_empty():
		return
	if economy != null:
		# Some of the men are killed, the wounded come back one day.
		var sides: PackedInt32Array = results[0]
		var men: PackedFloat64Array = results[1]
		for i in sides.size():
			economy.personnel.lost(sides[i], men[i])
	var destroyed: Array = results[2]
	for i in range(0, destroyed.size(), 2):
		_mourn(destroyed[i], destroyed[i + 1])


func _mourn(target: Unit, by: Unit) -> void:
	_deaths = true
	if by != null:
		by.kills += 1
	var country := _politics.countries[target.side]
	country.weariness += (1.5 if target.side == _army.player else 1.0) * (1.0 + economy.governments.bonus(target.side, "weary") if economy != null and economy.governments != null else 1.0)
	if target.side == _army.player or _player_sees(target.position):
		effects.append({"kind": "boom", "at": target.position, "age": 0.0, "life": 1.2, "radius": 3.0})
	if target.side == _army.player:
		stats.own_lost += 1
		message.emit("%s destroyed." % target.name, "bad")
	elif (by != null and by.side == _army.player) or (target.seen and _politics.at_war(_army.player, target.side)):
		stats.enemy_lost += 1
		message.emit("%s %s destroyed." % [country.name, target.name], "good")


# ---------------------------------------------------------------- repair

## Units not under fire for a while win back strength (replacements and
## rest) as long as the country has reservists, quickly near a depot (own city or fort), slowly where supplies
## reach them, not at all when cut off. The prototype's rule, in game days.
func _repair(dt: float) -> void:
	var quiet := _types.repair_after_hours * 12.0  # game hours -> sim seconds
	var resting := _army.sync().resting(_army.time, quiet)
	for i in range(0, resting.size(), 2):
		var u: Unit = resting[i]
		var d: float = resting[i + 1]
		if economy != null and economy.of(u.side).shortage_of("mil") >= 0.5:
			continue  # no replacements or ammunition to spare (the prototype's rule)
		var per_day := 0.0
		if u.domain == "sea":
			per_day = _army.navy.repairs(u)
		elif u.base != null and u.base.ship != null:
			per_day = _types.repair_per_day.near_depot * 0.5  # in the hangar of a carrier
		elif d < _types.depot_km:
			per_day = _types.repair_per_day.near_depot
		elif supply != null:
			per_day = _types.repair_per_day.in_supply * supply.quality(u.side, u.position)
		if economy != null:
			per_day *= 1.0 + economy.research.bonus(u.side, "repair")
		var gain := minf(100.0 - u.strength, per_day * dt / SIM_SECONDS_PER_DAY)
		if gain <= 0.0:
			continue
		if economy != null:
			# The men come from the reserve.
			var men := gain / 100.0 * economy.production.men_of(u.kind)
			if men > 0.0:
				gain *= economy.personnel.call_up(u.side, men) / men
		u.strength += gain


# ---------------------------------------------------------------- capture

## Infantry and cavalry take the enemy hexes around them, unless an enemy
## field unit is close enough to contest them (the prototype's capture()).
func _capture() -> void:
	var taken := _army.sync().captures(_politics.owner, _types.capture_km, _types.capture_blocked_km)
	for i in range(0, taken.size(), 2):
		var side: int = taken[i].side
		for h: int in taken[i + 1]:
			var holder := _politics.owner[h]
			# (Another unit may have taken it a moment ago.)
			if holder != side and _politics.at_war(holder, side):
				take_hex(h, side)


## A hex changes hands: its city and fort go with it, a balloon post on it
## is taken down (the prototype's flip()).
## A hex (with what stands on it) goes to a country; if it is the land of its ally,
## to that ally, unless `exactly`.
func take_hex(h: int, side: int, exactly := false) -> void:
	var was := _politics.owner[h]
	if alliances != null and not exactly:
		side = alliances.new_owner(h, side)
	var city := _politics.city_at(h)
	_politics.set_owner(h, side)
	if side == _army.player:
		stats.land_taken += 1
	if city != null and (was == _army.player or side == _army.player):
		var tone := "good" if side == _army.player else "bad"
		message.emit("%s captured by %s." % [city.name, _politics.countries[side].name], tone)
	for u: Unit in _army.sync().installations_at(h, side):
		var involved := u.side == _army.player or side == _army.player
		if u.kind == "fort":
			if involved:
				message.emit("%s captured by %s." % [u.name, _politics.countries[side].name],
						"good" if side == _army.player else "bad")
			u.side = side
			_army.units_changed()
			u.home = u.position
			u.seen = u.seen or side == _army.player
		else:
			u.alive = false
			_deaths = true
			if involved:
				message.emit("%s overrun and dismantled." % u.name, "good" if side == _army.player else "bad")


## Land cut off behind the front: a country's hexes that its cities and
## troops can no longer reach over its own land fall to the enemy holding
## the land around them. Called once a game day. The search runs on a worker
## thread (it looks at every hex, which would stutter at 100× speed); the
## result is handed over a frame or two later, in step().
func take_pockets() -> void:
	if _pocket_task != -1:
		return
	var sources := {}
	for c in _politics.country_list():
		if c.surrendered or not _at_war_with_anyone(c.id):
			continue
		var hexes := PackedInt32Array()
		for city in _politics.cities:
			if city.owner == c.id:
				hexes.append(city.hex)
		hexes.append_array(_army.sync().troop_hexes(c.id))
		sources[c.id] = hexes
	if sources.is_empty():
		return
	var owner_copy := _politics.owner.duplicate()
	var wars := _politics.war_table()
	_pocket_task = WorkerThreadPool.add_task(func() -> void:
			_pocket_result = PoliticalMap.find_pockets(owner_copy, wars, sources), false, "Pockets")


## The same, finished at once (for tests).
func take_pockets_now() -> void:
	take_pockets()
	_finish_pockets(true)


## Wait for work on other threads (when the game closes).
func finish() -> void:
	_finish_pockets(true)


func _finish_pockets(wait: bool) -> void:
	if _pocket_task == -1:
		return
	if not _pocket_known:
		if not wait and not WorkerThreadPool.is_task_completed(_pocket_task):
			return
		WorkerThreadPool.wait_for_task_completion(_pocket_task)
		_pocket_known = true
	# On the Earth a pocket can be thousands of hexes: some of them each step.
	var most := POCKET_HEXES_A_STEP if MapPlan.is_earth() and not wait else 1 << 30
	while not _pocket_result.is_empty() and most > 0:
		var handover: Array = _pocket_result.pop_front()
		var loser := _politics.countries[handover[0]]
		var hexes: PackedInt32Array = handover[1]
		var winner: int = handover[2]
		if hexes.size() > most:
			_pocket_result.push_front([loser.id, hexes.slice(most), winner])
			hexes = hexes.slice(0, most)
		most -= hexes.size()
		# Things may have moved on since the search began: still at war, still theirs?
		if not _politics.at_war(loser.id, winner):
			continue
		for h in hexes:
			if _politics.owner[h] == loser.id:
				take_hex(h, winner)
		if hexes.size() >= 20 and (winner == _army.player or loser.id == _army.player):
			message.emit("%d hexes of %s land cut off and taken by %s." % [hexes.size(), loser.name,
					_politics.countries[winner].name], "good" if winner == _army.player else "bad")
	if _pocket_result.is_empty():
		_pocket_task = -1
		_pocket_known = false


func _at_war_with_anyone(id: int) -> bool:
	for pair: Vector2i in _politics.wars:
		if pair.x == id or pair.y == id:
			return true
	return false


func _player_sees(p: Vector2) -> bool:
	return sees(_army.player, p)
