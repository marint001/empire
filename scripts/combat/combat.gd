## Combat: units firing at each other, artillery shells, damage and losses,
## repair, and the capture of land. Ported from the prototype's fireUnit,
## dmgUnit, capture and flip, with 1900 weapons at their real ranges.
##
## step(dt) is called for every fixed simulation step, after Army.step.
## The numbers come from data/units.json (see its "_help" notes).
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
## How long a shell flies, in sim seconds.
const SHELL_SECONDS := 0.5
## Land is captured, and units repaired, once per sim second.
const CAPTURE_EVERY := 1.0

## A unit that was not hit for this long is out of the fight (6 game hours).
const FIGHT_OVER := 72.0

## Effects for UnitLayer to draw, each a Dictionary with "kind" ("tracer",
## "shell", "flash", "boom" or "puff"), positions, "age" and "life" in real
## seconds. UnitLayer ages them and removes old ones.
var effects: Array = []
## Counts for the player's war record.
var stats := {"enemy_lost": 0, "own_lost": 0, "land_taken": 0}

var _army: Army
var _politics: PoliticalMap
var _world: WorldMap
var _types: UnitTypes
## Set by the game: units recover faster where supply is good.
var supply: Supply
## Set by the game: an army short of military goods cannot recover strength.
var economy: Economy
var _shells: Array = []
var _capture_timer := 0.0
var _rng := RandomNumberGenerator.new()
# Per country: [position, range] of everything it sees, rebuilt 4 times a sim second.
var _sensors := {}
var _sensor_timer := 0.0
# Units with an enemy close enough that they may fire this sim second
# (see _scan_contacts). Only these look for targets, which keeps fast
# speeds cheap: most units are nowhere near an enemy.
var _in_contact: Array[Unit] = []
var _contact_timer := 0.0
# Unit -> the enemy units near it, refreshed by _scan_contacts().
var _foes_near := {}
# Every fort still standing.
var _forts: Array[Unit] = []
# Country id -> true if it is at war with anyone (at the last scan).
var _warring := {}
# Set when a unit was destroyed, so Army removes it.
var _deaths := false
# The pocket search running on a worker thread (-1 when none), and its result.
var _pocket_task := -1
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
	_sensor_timer -= dt
	if _sensor_timer <= 0.0:
		_sensor_timer = Army.TICK  # units do not move more often than this
		_sensors = {}
	_contact_timer -= dt
	if _contact_timer <= 0.0:
		_contact_timer = 1.0
		_scan_contacts()
	for u in _in_contact:
		if u.alive:
			_fire(u, dt)
	if not _shells.is_empty():
		_land_shells()
	# Capture and repair are checked once per sim second; that is plenty.
	_capture_timer += dt
	if _capture_timer >= CAPTURE_EVERY:
		_repair(_capture_timer)
		_capture_timer = 0.0
		_capture()
	if _deaths:
		_deaths = false
		_army.remove_dead()


## Once a sim second: which fighting units have an enemy within reach?
## Also lists the enemy units near each unit.
func _scan_contacts() -> void:
	_in_contact.clear()
	_foes_near = {}
	_forts.clear()
	for c in _politics.country_list():
		_warring[c.id] = _at_war_with_anyone(c.id)
	var enemies := {}  # country id -> the countries it is at war with
	for pair: Vector2i in _politics.wars:
		for ends: Vector2i in [pair, Vector2i(pair.y, pair.x)]:
			if not enemies.has(ends.x):
				enemies[ends.x] = PackedInt32Array()
			enemies[ends.x].append(ends.y)
	# For each warring country: its enemies, sorted into 40 km squares, so each
	# unit is only compared with enemies in its own and the squares around it.
	var squares := {}
	for id: int in enemies:
		squares[id] = {}
	for q in _army.units:
		if q.kind == "fort" and q.alive:
			_forts.append(q)
		if not q.alive or q.flying or not _warring[q.side]:
			continue
		var key := SightMap.square_of(q.position)
		for id: int in enemies[q.side]:
			var theirs: Dictionary = squares[id]
			if theirs.has(key):
				theirs[key].append(q)
			else:
				theirs[key] = [q]
	for u in _army.units:
		if not u.alive or not _warring[u.side] or not (u.fights() or u.captures):
			continue
		var reach := maxf(u.range_km, _types.capture_blocked_km) + CONTACT_MARGIN_KM
		var firing_reach := u.range_km + CONTACT_MARGIN_KM
		var row := floori(u.position.y / SightMap.SQUARE_KM)
		var col := floori(u.position.x / SightMap.SQUARE_KM)
		var foes: Array[Unit] = []
		var in_reach := false
		var around := ceili(reach / SightMap.SQUARE_KM)  # rockets reach beyond the next square
		var near: Dictionary = squares[u.side]
		for y in range(row - around, row + around + 1):
			for x in range(col - around, col + around + 1):
				var list: Variant = near.get(y * SightMap.COLUMNS + posmod(x, SightMap.COLUMNS))
				if list == null:
					continue
				for q: Unit in list:
					var gap := maxf(Globe.gap_x(q.position.x, u.position.x), absf(q.position.y - u.position.y))
					if gap < reach:
						foes.append(q)
						in_reach = in_reach or gap < firing_reach
		if not foes.is_empty():
			_foes_near[u] = foes
		if in_reach and u.fights():
			_in_contact.append(u)


## Can a country see a point right now? (Uses the sensors of this step.)
func sees(side: int, p: Vector2) -> bool:
	if not _sensors.has(side):
		_sensors[side] = SightMap.new(_army.sensors(side))
	return (_sensors[side] as SightMap).sees(p)


## The enemy units near a unit (within about 25 km) that can fight and that
## its country can see.
func threats(u: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	for q: Unit in _foes_near.get(u, []):
		if q.alive and q.fights() and _politics.at_war(q.side, u.side) \
				and Globe.distance_squared(q.position, u.position) < THREAT_KM * THREAT_KM and sees(u.side, q.position):
			out.append(q)
	return out


# ---------------------------------------------------------------- firing

func _fire(u: Unit, dt: float) -> void:
	u.cooldown -= dt
	if u.cooldown > 0.0 or (u.ammo <= 0.0 and u.ammo_days > 0.0):
		return
	var target := _pick_target(u)
	u.firing_at = target
	if target == null:
		u.cooldown = 0.5  # look again soon
		return
	u.cooldown = u.fire_seconds * _rng.randf_range(0.85, 1.15)
	var aim_x := Globe.delta(u.position, target.position).x
	if absf(aim_x) > 0.8:
		u.face(1 if aim_x > 0.0 else -1, _army.time)
	# Damage of one volley at full strength.
	var power := u.damage_per_day * u.fire_seconds / SIM_SECONDS_PER_DAY
	power *= u.strength / 100.0 * 0.7 + 0.3
	u.last_fired = _army.time
	if u.ammo_days > 0.0:
		if u.ammo < Supply.LOW:
			power *= 0.6  # saving its shots
		u.ammo = maxf(0.0, u.ammo - 100.0 * u.fire_seconds / (SIM_SECONDS_PER_DAY * u.ammo_days))
	var shown := _player_sees(u.position) or _player_sees(target.position)
	if u.splash_km > 0.0:
		# Artillery: a shell that lands near the target a moment later.
		var spread := u.splash_km * 0.6
		var at := target.position + Vector2(_rng.randf_range(-spread, spread), _rng.randf_range(-spread, spread))
		_shells.append({"side": u.side, "at": at, "lands": _army.time + SHELL_SECONDS,
				"power": power, "radius": u.splash_km, "by": u})
		if shown:
			effects.append({"kind": "flash", "at": u.position, "age": 0.0, "life": 0.3, "a": u})
			effects.append({"kind": "shell", "from": u.position, "to": at, "age": 0.0, "life": 0.7, "a": u})
	else:
		if shown:
			effects.append({"kind": "tracer", "from": u.position, "to": target.position,
					"age": 0.0, "life": 0.45, "own": u.side == _army.player, "a": u, "b": target})
			effects.append({"kind": "puff", "at": target.position + Vector2(
					_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.5, 0.5)), "age": 0.0, "life": 0.6, "b": target})
		damage(target, power * against(u, target) * _rng.randf_range(0.6, 1.3), u)


## How well a unit's weapons work on another unit: 1.0 is infantry of 1900
## against infantry of 1900. Rifles hardly hurt a tank, and every newer model
## stands more.
static func against(u: Unit, target: Unit) -> float:
	return lerpf(1.0, u.damage_hard / maxf(u.damage_per_day, 1.0), target.armour) / target.defence


## The unit's attack target if it is in range and seen; otherwise the enemy
## it is already firing at; otherwise the nearest enemy in range that its
## country can see.
func _pick_target(u: Unit) -> Unit:
	for t: Unit in [u.target, u.firing_at]:
		if t != null and t.alive and not t.flying and _politics.at_war(u.side, t.side) \
				and Globe.distance(u.position, t.position) <= u.range_km and sees(u.side, t.position):
			return t
	var best: Unit = null
	var best_d := u.range_km
	for q: Unit in _foes_near.get(u, []):
		if not q.alive or q.flying or not _politics.at_war(q.side, u.side):
			continue
		if Globe.gap_x(q.position.x, u.position.x) > best_d or absf(q.position.y - u.position.y) > best_d:
			continue
		var d := Globe.distance(u.position, q.position)
		if d <= best_d and sees(u.side, q.position):
			best_d = d
			best = q
	return best


func _land_shells() -> void:
	var still := []
	for shell: Dictionary in _shells:
		if shell.lands > _army.time:
			still.append(shell)
			continue
		var at: Vector2 = shell.at
		if _player_sees(at) or shell.side == _army.player:
			effects.append({"kind": "boom", "at": at, "age": 0.0, "life": 0.8, "radius": shell.radius * 0.6})
		var radius: float = shell.radius
		for q in _army.units:
			if not q.alive or q.flying or not _politics.at_war(q.side, shell.side):
				continue
			var d := Globe.distance(q.position, at)
			if d < radius:
				damage(q, shell.power * against(shell.by, q) * (1.0 - d / (radius * 1.36)) * _rng.randf_range(0.7, 1.3), shell.by)
	_shells = still


## Take strength off a unit after its cover, and destroy it at 0.
func damage(target: Unit, amount: float, by: Unit) -> void:
	if not target.alive:
		return
	if not target.flying:  # there is no cover in the sky
		amount *= _cover(target)
	if economy != null:
		# Its men: some are killed, the wounded come back one day.
		economy.personnel.lost(target.side, minf(amount, target.strength) / 100.0 * economy.production.men_of(target.kind))
	target.strength -= amount
	# A new fight holds it up until it is out of this hex (see Army.in_battle).
	if _army.time - target.last_hit > FIGHT_OVER:
		target.battle_at = target.position
	target.last_hit = _army.time
	if target.strength > 0.0:
		return
	target.strength = 0.0
	target.alive = false
	_deaths = true
	target.target = null
	var country := _politics.countries[target.side]
	country.weariness += 1.5 if target.side == _army.player else 1.0
	if target.side == _army.player or _player_sees(target.position):
		effects.append({"kind": "boom", "at": target.position, "age": 0.0, "life": 1.2, "radius": 3.0})
	if target.side == _army.player:
		stats.own_lost += 1
		message.emit("%s destroyed." % target.name, "bad")
	elif by != null and by.side == _army.player:
		stats.enemy_lost += 1
		message.emit("%s %s destroyed." % [country.name, target.name], "good")
	elif target.seen and _politics.at_war(_army.player, target.side):
		stats.enemy_lost += 1
		message.emit("%s %s destroyed." % [country.name, target.name], "good")


## Damage factor for a unit on the ground: the land, its trenches, a fort.
func _cover(u: Unit) -> float:
	var factor := 1.0
	var c := MovementGrid.cell_at(u.position)
	if c >= 0:
		factor *= _types.defence_factor(_army.grid.terrain[c])
	if not u.is_moving():
		factor *= _types.dug_in
	elif u.recovering:
		factor *= _types.retreating  # its back to the enemy, out of its trenches
	if u.kind != "fort" and _near_own_fort(u):
		factor *= _types.fort_cover
	return factor


func _near_own_fort(u: Unit) -> bool:
	var r := _types.fort_cover_km
	for q in _forts:
		if q.alive and q.side == u.side and Globe.distance_squared(q.position, u.position) < r * r:
			return true
	return false


# ---------------------------------------------------------------- repair

## Units not under fire for a while win back strength (replacements and
## rest) as long as the country has reservists, quickly near a depot (own city or fort), slowly where supplies
## reach them, not at all when cut off. The prototype's rule, in game days.
func _repair(dt: float) -> void:
	var quiet := _types.repair_after_hours * 12.0  # game hours -> sim seconds
	for u in _army.units:
		if not u.alive or u.flying or u.strength >= 100.0 or _army.time - u.last_hit < quiet:
			continue
		if economy != null and economy.of(u.side).shortage_of("mil") >= 0.5:
			continue  # no replacements or ammunition to spare (the prototype's rule)
		var d := _depot_distance(u)
		var per_day := 0.0
		if d < _types.depot_km:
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


func _depot_distance(u: Unit) -> float:
	var best := INF
	for city in _politics.cities:
		if city.owner == u.side:
			best = minf(best, Globe.distance(city.position, u.position))
	for q in _forts:
		if q.alive and q.side == u.side:
			best = minf(best, Globe.distance(q.position, u.position))
	return best


# ---------------------------------------------------------------- capture

## Infantry and cavalry take the enemy hexes around them, unless an enemy
## field unit is close enough to contest them (the prototype's capture()).
func _capture() -> void:
	var r := _types.capture_km
	var blocked_r := _types.capture_blocked_km
	# A short cut to the owners. It is let go before a hex changes hands, or
	# Godot would copy the whole list each time.
	var owner := _politics.owner
	for u in _army.units:
		if not u.alive or not u.captures or u.at_sea():
			continue
		if not _warring.get(u.side, false):
			continue  # not at war with anyone
		var foes: Array = _foes_near.get(u, [])
		var blocked := false
		for q: Unit in foes:
			if q.alive and q.mobile and q.fights() \
					and Globe.distance_squared(q.position, u.position) < blocked_r * blocked_r:
				blocked = true
				break
		if blocked:
			continue
		var r0 := int((u.position.y - r) / HexGrid.ROW_SPACING) - 1
		var r1 := int((u.position.y + r) / HexGrid.ROW_SPACING) + 1
		var c0 := int((u.position.x - r) / HexGrid.WIDTH) - 1
		var c1 := int((u.position.x + r) / HexGrid.WIDTH) + 1
		var side := u.side
		var taken := PackedInt32Array()
		for row in range(maxi(r0, 0), mini(r1, HexGrid.ROWS - 1) + 1):
			for col in range(c0, c1 + 1):
				var h := row * HexGrid.COLS + posmod(col, HexGrid.COLS)
				var holder := owner[h]
				if holder == 0 or holder == side or not _politics.at_war(holder, side):
					continue
				if Globe.distance(HexGrid.center(h), u.position) < r:
					taken.append(h)
		if not taken.is_empty():
			owner = PackedByteArray()
			for h in taken:
				take_hex(h, side)
			owner = _politics.owner


## A hex changes hands: its city and fort go with it, a balloon post on it
## is taken down (the prototype's flip()).
func take_hex(h: int, side: int) -> void:
	var was := _politics.owner[h]
	var city := _politics.city_at(h)
	_politics.set_owner(h, side)
	if side == _army.player:
		stats.land_taken += 1
	if city != null and (was == _army.player or side == _army.player):
		var tone := "good" if side == _army.player else "bad"
		message.emit("%s captured by %s." % [city.name, _politics.countries[side].name], tone)
	for u in _army.units:
		if u.mobile or not u.alive or u.side == side:
			continue
		if HexGrid.hex_at(u.position.x, u.position.y) != h:
			continue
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
		for u in _army.units:
			if u.side == c.id and u.alive and u.mobile and u.domain != "air":
				hexes.append(HexGrid.hex_at(u.position.x, u.position.y))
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
	if _pocket_task == -1 or (not wait and not WorkerThreadPool.is_task_completed(_pocket_task)):
		return
	WorkerThreadPool.wait_for_task_completion(_pocket_task)
	_pocket_task = -1
	var handovers := _pocket_result
	_pocket_result = []
	for handover: Array in handovers:
		var loser := _politics.countries[handover[0]]
		var hexes: PackedInt32Array = handover[1]
		var winner: int = handover[2]
		# Things may have moved on since the search began: still at war, still theirs?
		if not _politics.at_war(loser.id, winner):
			continue
		for h in hexes:
			if _politics.owner[h] == loser.id:
				take_hex(h, winner)
		if hexes.size() >= 20 and (winner == _army.player or loser.id == _army.player):
			message.emit("%d hexes of %s land cut off and taken by %s." % [hexes.size(), loser.name,
					_politics.countries[winner].name], "good" if winner == _army.player else "bad")


func _at_war_with_anyone(id: int) -> bool:
	for pair: Vector2i in _politics.wars:
		if pair.x == id or pair.y == id:
			return true
	return false


func _player_sees(p: Vector2) -> bool:
	return sees(_army.player, p)
