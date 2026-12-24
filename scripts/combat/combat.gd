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
var _shells: Array = []
var _capture_timer := 0.0
var _rng := RandomNumberGenerator.new()
# Per country: [position, range] of everything it sees, rebuilt each step.
var _sensors := {}


func setup(world: WorldMap, politics: PoliticalMap, army: Army) -> void:
	_world = world
	_politics = politics
	_army = army
	_types = army.types
	_rng.seed = MapNoise.SEED + 7


func step(dt: float) -> void:
	_sensors = {}
	for u in _army.units:
		if u.alive and u.fights():
			_fire(u, dt)
	_land_shells()
	# Capture and repair are checked once per sim second; that is plenty.
	_capture_timer += dt
	if _capture_timer >= CAPTURE_EVERY:
		_repair(_capture_timer)
		_capture_timer = 0.0
		_capture()
	_army.remove_dead()


## Can a country see a point right now? (Uses the sensors of this step.)
func sees(side: int, p: Vector2) -> bool:
	if not _sensors.has(side):
		_sensors[side] = _army.sensors(side)
	for s: Array in _sensors[side]:
		var r: float = s[1]
		if (s[0] as Vector2).distance_squared_to(p) <= r * r:
			return true
	return false


# ---------------------------------------------------------------- firing

func _fire(u: Unit, dt: float) -> void:
	u.cooldown -= dt
	if u.cooldown > 0.0:
		return
	var target := _pick_target(u)
	if target == null:
		u.cooldown = 0.5  # look again soon
		return
	u.cooldown = u.fire_seconds * _rng.randf_range(0.85, 1.15)
	if absf(target.position.x - u.position.x) > 0.3:
		u.facing = 1 if target.position.x > u.position.x else -1
	# Damage of one volley at full strength.
	var power := u.damage_per_day * u.fire_seconds / SIM_SECONDS_PER_DAY
	power *= u.strength / 100.0 * 0.7 + 0.3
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
		damage(target, power * _rng.randf_range(0.6, 1.3), u)


## The unit's attack target if it is in range and seen; otherwise the
## nearest enemy in range that its country can see.
func _pick_target(u: Unit) -> Unit:
	var t := u.target
	if t != null and t.alive and u.position.distance_to(t.position) <= u.range_km and sees(u.side, t.position):
		return t
	var best: Unit = null
	var best_d := u.range_km
	for q in _army.units:
		if not q.alive or not _politics.at_war(q.side, u.side):
			continue
		if absf(q.position.x - u.position.x) > best_d or absf(q.position.y - u.position.y) > best_d:
			continue
		var d := u.position.distance_to(q.position)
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
			if not q.alive or not _politics.at_war(q.side, shell.side):
				continue
			var d := q.position.distance_to(at)
			if d < radius:
				damage(q, shell.power * (1.0 - d / (radius * 1.36)) * _rng.randf_range(0.7, 1.3), shell.by)
	_shells = still


## Take strength off a unit after its cover, and destroy it at 0.
func damage(target: Unit, amount: float, by: Unit) -> void:
	if not target.alive:
		return
	var c := MovementGrid.cell_at(target.position)
	if c >= 0:
		amount *= _types.defence_factor(_army.grid.terrain[c])
	if not target.is_moving():
		amount *= _types.dug_in
	if target.kind != "fort" and _near_own_fort(target):
		amount *= _types.fort_cover
	target.strength -= amount
	target.last_hit = _army.time
	if target.strength > 0.0:
		return
	target.strength = 0.0
	target.alive = false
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


func _near_own_fort(u: Unit) -> bool:
	var r := _types.fort_cover_km
	for q in _army.units:
		if q.kind == "fort" and q.alive and q.side == u.side and q.position.distance_squared_to(u.position) < r * r:
			return true
	return false


# ---------------------------------------------------------------- repair

## Units not under fire for a while win back strength (replacements and
## rest), quickly near a depot (own city or fort), slowly within supply
## range, not at all far from home. The prototype's rule, in game days.
func _repair(dt: float) -> void:
	var quiet := _types.repair_after_hours * 12.0  # game hours -> sim seconds
	for u in _army.units:
		if not u.alive or u.strength >= 100.0 or _army.time - u.last_hit < quiet:
			continue
		var d := _depot_distance(u)
		var per_day := 0.0
		if d < _types.depot_km:
			per_day = _types.repair_per_day.near_depot
		elif d < _types.supply_km:
			per_day = _types.repair_per_day.in_supply
		u.strength = minf(100.0, u.strength + per_day * dt / SIM_SECONDS_PER_DAY)


func _depot_distance(u: Unit) -> float:
	var best := INF
	for city in _politics.cities:
		if city.owner == u.side:
			best = minf(best, city.position.distance_to(u.position))
	for q in _army.units:
		if q.kind == "fort" and q.alive and q.side == u.side:
			best = minf(best, q.position.distance_to(u.position))
	return best


# ---------------------------------------------------------------- capture

## Infantry and cavalry take the enemy hexes around them, unless an enemy
## field unit is close enough to contest them (the prototype's capture()).
func _capture() -> void:
	var r := _types.capture_km
	var blocked_r := _types.capture_blocked_km
	for u in _army.units:
		if not u.alive or not u.captures or u.at_sea():
			continue
		var blocked := false
		for q in _army.units:
			if q.alive and q.mobile and q.fights() and _politics.at_war(q.side, u.side) \
					and q.position.distance_squared_to(u.position) < blocked_r * blocked_r:
				blocked = true
				break
		if blocked:
			continue
		var r0 := int((u.position.y - r) / HexGrid.ROW_SPACING) - 1
		var r1 := int((u.position.y + r) / HexGrid.ROW_SPACING) + 1
		var c0 := int((u.position.x - r) / HexGrid.WIDTH) - 1
		var c1 := int((u.position.x + r) / HexGrid.WIDTH) + 1
		for row in range(maxi(r0, 0), mini(r1, HexGrid.ROWS - 1) + 1):
			for col in range(maxi(c0, 0), mini(c1, HexGrid.COLS - 1) + 1):
				var h := row * HexGrid.COLS + col
				var holder := _politics.owner[h]
				if holder == 0 or holder == u.side or not _politics.at_war(holder, u.side):
					continue
				if HexGrid.center(h).distance_to(u.position) < r:
					take_hex(h, u.side)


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
			u.home = u.position
			u.seen = u.seen or side == _army.player
		else:
			u.alive = false
			if involved:
				message.emit("%s overrun and dismantled." % u.name, "good" if side == _army.player else "bad")


## Land cut off behind the front: a country's hexes that its cities and
## troops can no longer reach over its own land fall to the enemy holding
## the land around them. All pockets are found first, then handed over, so
## the order of countries does not matter. Called once a game day.
func take_pockets() -> void:
	var held := {}
	for c in _politics.country_list():
		if c.surrendered or not _at_war_with_anyone(c.id):
			continue
		var holds := PackedInt32Array()
		for u in _army.units:
			if u.side == c.id and u.alive and u.mobile:
				holds.append(HexGrid.hex_at(u.position.x, u.position.y))
		held[c.id] = _politics.held_land(c.id, holds)
	var handovers := []
	for id: int in held:
		for pocket: Array in _politics.cut_off_pockets(id, held):
			handovers.append([id, pocket[0], pocket[1]])
	for handover: Array in handovers:
		var loser := _politics.countries[handover[0]]
		var hexes: PackedInt32Array = handover[1]
		var winner: int = handover[2]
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
