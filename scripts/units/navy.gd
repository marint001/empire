## Navy: warships, what they do at sea, and armies that land on a foreign coast.
##
## A ship is a Unit of the domain "sea". Army finds its routes and moves it like
## any other unit, only over water (see costs()); ships fight here, once in a sim
## second (5 game minutes):
## - Guns fire all the time at what is in range: other ships, or troops, forts and
##   (on an order) buildings on the coast.
## - Torpedoes and missiles against ships come in salvos, hours apart. The ships
##   around the target shoot missiles down.
## - A submarine is seen by nobody until it fires, or until a ship with sonar or an
##   aircraft comes close. Only depth charges and torpedoes reach it.
##
## Ships refuel, rearm and are repaired close to an own port or shipyard.
##
## Warships near an enemy coast take the waters there (see Waters): the ports are
## then cut off, and no troop ship can sail through (Army.look_at_seas). Two days
## after the last one has left, the waters are free again. Submarines near enemy
## ports stop a part of the trade.
##
## An army can land away from a port, but only where its side holds the waters.
##
## A carrier is a home for aircraft: its deck is a Facility that sails with it.
##
## By themselves ships follow their stance: Hold only fires, Defend guards the own
## coast, Attack hunts the enemy's ships and closes its ports, Reserve waits in
## harbour. Hurt or empty ships sail home first.
class_name Navy
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
const DAY := 288.0
## Ships weaker than this sail home; they go out again with so much of everything.
const BEATEN := 50.0
const FIT := 80.0
## With less ammunition than this they go and fetch some.
const EMPTY := 15.0
## A target this near is sailed at in a straight line, if no land is in the way.
const STRAIGHT_KM := 80.0
## How far ships go after an enemy by themselves: from their post (Defend), and
## from where they are (Attack).
const GUARD_REACH := 220.0
const HUNT_REACH := 500.0
## So many ships of a country go to the same enemy port.
const TOGETHER := 4
## Off a port: how far out they stand guard, and submarines and carriers lie in wait.
const OFF_PORT_KM := 26.0
const LURK_KM := 70.0
## They only go to ports nearer than this share of what a full tank lasts for.
const WORKS_WITHIN := 0.3
## A computer country lands with so many units.
const LANDING_UNITS := 4
## On the Earth no country begins with more battleships than this.
const MOST_AT_START := 12.0
## On the Earth only the great sea powers, with this many battleships, start with carriers.
const CARRIER_FROM := 4.4
const PARTS_OF_DAY := 24
## Supplies come over so many beaches of a country, the last ones it landed on.
const MOST_BEACHES := 12

## The year in which the game began (Starts sets it), for canals.
var year := 1900.0
## Country id -> line -> how many ships it had at the start.
var first_fleet := {}

var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _economy: Economy
var _world: WorldMap
var _rules := {}
var _rng := RandomNumberGenerator.new()
var _second := 0.0
var _timer := 0.0
var _turn := 0
# Unit id -> sim time: when to look for enemies again, when the next torpedoes and
# missiles are ready, and until when a submarine is in sight.
var _wakes := {}
var _torpedoes := {}
var _missiles := {}
var _found := {}
# Country -> its harbours: [{"at", "cell", "size", "yard"}], looked up once an hour.
var _harbours := {}
# Waters that warships took: hex -> sim time when one was last there.
var _blockade := {}
# Country -> the share of its sea trade that submarines stop.
var _raided := {}
# Ids of units on their way to a landing -> where they go on board. Country ->
# [cell of a beach, the water before it]. The ports the player was told about.
var _ashore := {}
var _landed := {}
var _told := {}
# Kind of ship -> its weapons (see arms), and speed -> costs of sailing.
var _arms := {}
var _open := {}
var _ocean := PackedByteArray()
var _rivers := {}
var _rivers_known := false
var _nothing := PackedFloat32Array()
var _panama := false


func setup(politics: PoliticalMap, army: Army, combat: Combat, economy: Economy) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_economy = economy
	_world = army._world
	_rules = army.types.navy
	_rng.seed = MapNoise.SEED + 53
	army.unit_removed.connect(_on_removed)


# ---------------------------------------------------------------- what ships can do

## The weapons of a kind of ship, with everything it does not have as 0.
func arms(kind: String) -> Dictionary:
	if not _arms.has(kind):
		var entry: Dictionary = _army.types.kinds[kind]
		var out := {}
		for what: String in ["guns", "guns_km", "shore", "torpedo", "torpedo_km", "sea_missile", "sea_missile_km", "sea_salvo",
				"stops_ship", "sonar_km", "depth", "aircraft", "cost"]:
			out[what] = float(entry.get(what, 0.0))
		out.quiet = float(entry.get("quiet", 1.0))
		out.river = bool(entry.get("river", false))
		out.reach = maxf(out.guns_km, maxf(out.torpedo_km, maxf(out.sea_missile_km, out.sonar_km)))
		_arms[kind] = out
	return _arms[kind]


## Ships and troop transports are on the water; everything else is not.
static func afloat(u: Unit) -> bool:
	return u.domain == "sea" or u.at_sea()


## Is this a submarine that nobody sees now?
func is_hidden(u: Unit) -> bool:
	return u.line == "submarine" and _found.get(u.id, -1.0) < _army.time


## Does a country see this unit now?
func knows(side: int, q: Unit) -> bool:
	if q.line == "submarine":
		return q.side == side or _found.get(q.id, -1.0) >= _army.time
	return q.visible if side == _army.player else _combat.sees(side, q.position)


## The country's ships are worth so much together, by what they cost.
func power(side: int) -> float:
	var sum := 0.0
	if _army == null:
		return sum  # a small test world without a navy
	for u in _army.ships_of(side):
		if u.alive:
			sum += float(arms(u.kind).cost) * u.strength / 100.0
	return sum


# ---------------------------------------------------------------- where ships can sail

## What sailing costs a ship: hours per km for each movement cell. Gunboats also go
## up big rivers, through every country that lets them.
func costs(u: Unit) -> RouteCosts:
	var out: RouteCosts = _open.get(u.speed_kmh)
	if out == null:
		out = SeaLanes._sailing_costs(_army.grid, u.speed_kmh)
		if _panama:
			var open := out.open.duplicate()
			for c in SeaLanes.passages(_army.grid, true):
				open[c] = 1.0 / u.speed_kmh
			out = out.with_open(open)
			out.ways.resize(MovementGrid.COUNT)
		if _nothing.is_empty():
			_nothing.resize(MovementGrid.COUNT)
		out.road = _nothing
		out.rail = _nothing
		_open[u.speed_kmh] = out
	if not arms(u.kind).river:
		return out
	var tables := _army._cost_tables
	var key := "%s:%d" % [u.kind, u.side]
	if not tables.has(key):
		var open := out.open.duplicate()
		for c in rivers():
			if _politics.may_enter(u.side, _army.grid.owner[c]):
				open[c] = 1.0 / u.speed_kmh
		var own := out.with_open(open)
		tables[key] = own
	return tables[key]


## The movement cells with a big river -> the place in each where it is widest.
func rivers() -> Dictionary:
	if not _rivers_known:
		_rivers_known = true
		for h in HexGrid.COUNT:
			if _world.hex_flow[h] >= float(_rules.river_flow) and _world.hex_land[h]:
				var at := HexGrid.center(h)
				var c := MovementGrid.cell_at(at)
				if not _army.grid.land[c]:
					continue
				var known := HexGrid.hex_at(_rivers[c].x, _rivers[c].y) if _rivers.has(c) else -1
				if known < 0 or _world.hex_flow[h] > _world.hex_flow[known]:
					_rivers[c] = at
	return _rivers


## The point a ship sails through in a movement cell.
func _point_in(u: Unit, cell: int) -> Vector2:
	return rivers().get(cell, MovementGrid.centre(cell)) if arms(u.kind).river else MovementGrid.centre(cell)


## A route was found (see Army): a list of cells becomes points on the water.
func set_course(u: Unit, cells: PackedInt32Array) -> void:
	var points := PackedVector2Array()
	for i in range(1, cells.size() - 1):
		points.append(_point_in(u, cells[i]))
	points.append(u.destination)
	var flat := PackedByteArray()
	flat.resize(points.size())
	var usual := PackedFloat32Array()
	usual.resize(points.size())
	var table := costs(u)
	_army.sync().shape_route(u, points, flat, usual, table.open, table.limits(), Army.SPUR_KM)
	u.wait_hours = 0.0
	u.route_hours = _army.hours_left(u)


## Where exactly a ship goes when it is sent to a place: there, or to the water
## beside it (a port, say). Vector2.INF if there is none.
func water_near(u: Unit, at: Vector2) -> Vector2:
	var table := costs(u).open
	var cell := MovementGrid.cell_at(at)
	if cell >= 0 and table[cell] != INF:
		if _army.grid.land[cell]:
			return _point_in(u, cell)  # a river, or a canal
		if not _world.is_land_at(at.x, at.y):
			return at
	var best := Vector2.INF
	var best_d := MovementGrid.CELL_KM * 2.2
	for c in _cells_near(at, 2):
		if table[c] == INF:
			continue
		var p := _point_in(u, c)
		var d := Globe.distance(p, at)
		if d < best_d:
			best_d = d
			best = p
	return best


static func _cells_near(at: Vector2, reach: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var middle := MovementGrid.cell_at(at)
	if middle < 0:
		return out
	var row := middle / MovementGrid.COLS
	for y in range(maxi(0, row - reach), mini(MovementGrid.ROWS, row + reach + 1)):
		for x in range(-reach, reach + 1):
			out.append(y * MovementGrid.COLS + posmod(middle % MovementGrid.COLS + x, MovementGrid.COLS))
	return out


## Is this movement cell part of the one sea that all oceans are? (Not a lake, and
## not land with a canal.)
func _is_ocean(cell: int) -> bool:
	if _ocean.is_empty():
		var middle := MovementGrid.cell_at(Vector2(0.0, WorldMap.HEIGHT_KM / 2.0))
		var hours: PackedFloat32Array = MovementGrid.spread({middle: 0.0}, SeaLanes._sailing_costs(_army.grid, 1.0), 0, 0)[0]
		_ocean.resize(hours.size())
		for c in hours.size():
			_ocean[c] = int(hours[c] < INF and not _army.grid.land[c])
	return _ocean[cell] == 1


## The open sea nearest to a place on the coast (Vector2.INF: none).
func dock_near(at: Vector2, reach := 3) -> Vector2:
	var best := Vector2.INF
	var best_d := INF
	for c in _cells_near(at, reach):
		if _army.grid.land[c]:
			continue
		var p := MovementGrid.centre(c)
		var d := Globe.distance(p, at)
		if d < best_d and _is_ocean(c):
			best_d = d
			best = p
	return best


## The harbours a country's ships can use: its own ports and shipyards on the open
## sea, the biggest first, then those of allies in the same war.
func harbours(side: int) -> Array:
	if not _harbours.has(side):
		_look_for_harbours(side)
	return _harbours[side]


func _look_for_harbours(side: int) -> void:
	var out := []
	for who: int in [side] + _politics.lets_through(side):
		for p: Dictionary in _army.sea_lanes.ports:
			if SeaLanes.holder(p) == who:
				var at := dock_near(p.at)
				if at != Vector2.INF:
					out.append({"at": at, "port": p.at, "cell": p.cell, "yard": false, "own": who == side,
							"size": ((p.city as City).population if p.has("city") else 0.05) - (0.0 if who == side else 1000.0)})
		for f in _economy.production.places(who, "sea"):
			if f.done:
				var at := dock_near(f.position)
				if at != Vector2.INF:
					out.append({"at": at, "port": f.position, "cell": -1, "yard": true, "own": who == side, "size": -1.0 - (0.0 if who == side else 1000.0)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.size > b.size if a.size != b.size else a.at < b.at)
	_harbours[side] = out


## The harbour a ship lies in now ({} at sea).
func harbour_of(u: Unit) -> Dictionary:
	var best := {}
	var best_d := float(_rules.harbour_km)
	for h: Dictionary in harbours(u.side):
		var d := Globe.distance(h.at, u.position) - (5.0 if h.yard else 0.0)
		if d < best_d:
			best_d = d
			best = h
	return best


func _nearest_harbour(u: Unit) -> Vector2:
	var best := Vector2.INF
	var best_d := INF
	for h: Dictionary in harbours(u.side):
		var d := Globe.distance_squared(h.at, u.position)
		if d < best_d:
			best_d = d
			best = h.at
	return best


## Ports or sea lanes changed: look again when asked next.
func ports_changed() -> void:
	_harbours.clear()


## A new ship comes out of a shipyard.
func launch_place(f: Facility) -> Vector2:
	if _army == null:
		return f.position
	_harbours.erase(f.owner)  # (this yard may be new)
	var at := dock_near(f.position)
	return at if at != Vector2.INF else f.position


# ---------------------------------------------------------------- orders

## Sail to a place. Returns "" or the reason why not.
func order_to(u: Unit, at: Vector2, later := false) -> String:
	var spot := Vector2.INF
	for h: Dictionary in harbours(u.side):  # a click on a port or a shipyard
		if Globe.distance(h.port, at) < 12.0:
			spot = h.at
			break
	if spot == Vector2.INF:
		spot = water_near(u, at)
	if spot == Vector2.INF:
		return "%s can only sail at sea and on big rivers." % u.name if arms(u.kind).river else "Ships can only sail at sea."
	if later and u.target == null and u.target_building == null and u.is_moving():
		u.orders.append(spot)
		u.player_order = u.side == _army.player
		return ""
	u.target = null
	u.target_building = null
	_army._new_order(u)
	_army._request_route(u, spot)
	return ""


## The same for several ships. Big groups lie a little apart.
func order_fleet(list: Array, at: Vector2, later := false) -> String:
	var refused := ""
	for i in list.size():
		var u: Unit = list[i]
		var spot := at
		if i >= Army.STACK:
			var next := Globe.wrap(at + Vector2.from_angle(i / Army.STACK * 2.4) * 9.0 * sqrt(i / Army.STACK))
			if not _world.is_land_at(next.x, next.y) and not _world.is_land_at(at.x, at.y):
				spot = next
		var why := order_to(u, spot, later)
		refused = why if why != "" else refused
	return refused


## Sail at an enemy and fire at it for as long as it lasts.
func order_attack(u: Unit, enemy: Unit) -> String:
	if enemy.flying:
		return "Only fighters can attack aircraft in the air. Ships with air defence fire at them by themselves."
	if not _politics.at_war(u.side, enemy.side):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[enemy.side].name
	var a := arms(u.kind)
	if afloat(enemy):
		if enemy.line == "submarine" and a.depth <= 0.0:
			return "%s has nothing that reaches a submarine. Send destroyers." % u.name
		if a.guns + a.torpedo + a.sea_missile <= 0.0:
			return "%s has no weapons against ships." % u.name
	elif a.shore <= 0.0:
		return "%s has no guns for targets on land." % u.name
	elif _firing_place(u, enemy.position) == Vector2.INF:
		return "%s is too far from the water: the guns of %s fire %d km." % [enemy.name, u.name, a.guns_km]
	u.target_building = null
	_army._new_order(u)
	if u.target != enemy:
		u.target_since = _army.time
	u.target = enemy
	u.chase_requested = -1.0e9
	_wakes.erase(u.id)
	_follow(u)
	return ""


## Shell an enemy building near the water.
func order_shell(u: Unit, f: Facility) -> String:
	if not _politics.at_war(u.side, f.owner):
		return "You are not at war with %s. Declare war in Diplomacy (G) first." % _politics.countries[f.owner].name
	var a := arms(u.kind)
	if a.shore <= 0.0:
		return "%s has no guns for targets on land." % u.name
	if _firing_place(u, f.position) == Vector2.INF:
		return "%s is too far from the water: the guns of %s fire %d km." % [f.name, u.name, a.guns_km]
	u.target = null
	_army._new_order(u)
	u.target_building = f
	u.chase_requested = -1.0e9
	_wakes.erase(u.id)
	_follow(u)
	return ""


## The nearest water from which a ship's guns reach a place (Vector2.INF: none).
func _firing_place(u: Unit, at: Vector2) -> Vector2:
	var reach: float = arms(u.kind).guns_km * 0.95
	if Globe.distance(u.position, at) <= reach:
		return u.position
	var table := costs(u).open
	var best := Vector2.INF
	var best_d := INF
	for c in _cells_near(at, ceili(reach / MovementGrid.CELL_KM) + 1):
		if table[c] == INF:
			continue
		var p := MovementGrid.centre(c)
		# From the middle of the cell as far towards the target as it needs to go.
		var gap := Globe.distance(p, at)
		if gap > reach:
			if gap > reach + MovementGrid.CELL_KM * 0.6:
				continue
			p = Globe.wrap(p + Globe.delta(p, at) / gap * (gap - reach + 0.2))
			if MovementGrid.cell_at(p) != c or (not _army.grid.land[c] and _world.is_land_at(p.x, p.y)):
				continue
		var d := Globe.distance_squared(p, u.position)
		if d < best_d:
			best_d = d
			best = p
	return best


func _drop_target(u: Unit) -> void:
	u.target = null
	u.target_building = null
	u.target_lost = _army.time
	_army.halt(u)


## Close in on the target, and stay with it.
func _follow(u: Unit) -> void:
	var a := arms(u.kind)
	var aim := Vector2.INF
	var stand := 1.0
	if u.target != null:
		var enemy := u.target
		if not enemy.alive or enemy.flying or not _politics.at_war(u.side, enemy.side):
			_drop_target(u)
			return
		if not knows(u.side, enemy):
			# Out of sight: look where it was last, and give up there.
			if u.side == _army.player and enemy.line != "submarine" and enemy.seen and Globe.distance(u.position, enemy.last_seen) > 8.0:
				aim = enemy.last_seen
			else:
				if u.side == _army.player and u.player_order:
					message.emit("%s has lost sight of the enemy %s." % [u.name, enemy.name], "warn")
				_drop_target(u)
				return
		elif afloat(enemy):
			aim = enemy.position
			stand = _stand_off(u, a, enemy)
		else:
			aim = _firing_place(u, enemy.position)
	else:
		var f := u.target_building
		if not _politics.at_war(u.side, f.owner) or f.strength <= 0.0:
			if u.side == _army.player and f.strength <= 0.0:
				message.emit("%s has silenced %s." % [u.name, f.name], "good")
			_drop_target(u)
			return
		aim = _firing_place(u, f.position)
	if aim == Vector2.INF:
		_drop_target(u)
		return
	var gap := Globe.distance(u.position, aim)
	if gap <= stand:
		if u.is_moving() or u.waiting_for_route:
			_army._stop(u)
		return
	var end := u.path[-1] if not u.path.is_empty() else Vector2.INF
	if u.waiting_for_route or (end != Vector2.INF and Globe.distance(end, aim) <= maxf(2.0, gap * 0.2)):
		return
	if gap < STRAIGHT_KM:
		var table := costs(u)
		if _army.sync().straight_hours(u.position, aim, table.open, table.limits()) < INF:
			u.destination = aim
			u.set_route(PackedVector2Array([aim]), PackedByteArray([0]), PackedFloat32Array([0.0]))
			u.route_hours = _army.hours_left(u)
			return
	if _army.time - u.chase_requested > 6.0:
		u.chase_requested = _army.time
		_army._request_route(u, aim)


## How near a ship goes to another one: its best weapon must reach.
func _stand_off(u: Unit, a: Dictionary, enemy: Unit) -> float:
	if enemy.line == "submarine":
		return maxf(1.0, minf(a.sonar_km, 6.0) * 0.4)
	if a.sea_missile > 0.0 and u.ammo >= float(_rules.missile_ammo):
		return a.sea_missile_km * 0.8
	if u.line == "submarine" or (a.torpedo > 0.0 and enemy.line == "battleship"):
		return a.torpedo_km * 0.7
	return maxf(1.0, a.guns_km * 0.6)


# ---------------------------------------------------------------- time

## Called by Combat, ten times in a sim second.
func step(dt: float) -> void:
	if _army == null:
		return  # a test without ships
	_second += dt
	if _second >= 1.0 - 1e-6:
		_each_second(_second)
		_second = 0.0
	_timer += dt
	var turn := HOUR / _politics.turns()
	while _timer >= turn:
		_timer -= turn
		_turn = _turn % _politics.turns() + 1
		var side := _politics.on_turn(_turn)
		_hour(side)


func _each_second(dt: float) -> void:
	var ships := _army.ships()
	if ships.is_empty():
		return
	var hours := dt / HOUR
	var wars := {}
	var hunted := false
	for u in ships:
		if not u.alive:
			continue
		if not wars.has(u.side):
			wars[u.side] = _politics.is_at_war(u.side)
		if not wars[u.side]:
			u.target_building = null
			continue
		u.battle_at = Vector2(INF, INF)  # fire does not hold ships up
		hunted = hunted or u.line == "submarine"
		if u.target != null or u.target_building != null:
			_follow(u)
		_fight(u, hours)
	if hunted:
		_look_from_above(ships, wars)
	if _combat._deaths:
		_combat._deaths = false
		_army.remove_dead()


## Every marching tick (called by Army, before the aircraft fly).
func carry_decks() -> void:
	if _army == null:
		return
	for u in _army.ships():
		if u.deck != null and u.alive:
			_carry(u)


## Submarines that nobody found are not on the player's map. (Army calls this when
## it has worked out what is in sight.)
func hide_submarines() -> void:
	if _army == null or _army.cheats.see_all:
		return
	for u in _army.ships():
		if u.line == "submarine" and u.side != _army.player and is_hidden(u):
			u.visible = false
			u.seen = false


## The flight deck and the aircraft on it go where the ship goes.
func _carry(u: Unit) -> void:
	var deck := u.deck
	deck.strength = u.strength
	if deck.position == u.position and deck.owner == u.side:
		return
	deck.position = u.position
	deck.owner = u.side
	deck.hex = HexGrid.hex_at(u.position.x, u.position.y)
	for q in _army.aircraft_of(u.side):
		if q.base == deck:
			q.look_at_base()
			if not q.flying:
				q.position = u.position
				q.previous_position = u.position
				q.home = u.position
				q.garrison = u.position


## Aircraft find submarines close to where they fly.
func _look_from_above(ships: Array[Unit], wars: Dictionary) -> void:
	var up: Array[Unit] = []
	for q in _army.aircraft():
		if q.flying and q.alive and wars.get(q.side, false):
			up.append(q)
	if up.is_empty():
		return
	var km := float(_rules.from_aircraft_km)
	for u in ships:
		if u.line != "submarine" or not u.alive or not is_hidden(u):
			continue
		var near: float = km * arms(u.kind).quiet
		for q in up:
			if _politics.at_war(q.side, u.side) and Globe.distance(q.position, u.position) < near:
				_find(u)
				break


## A submarine is in sight for a while.
func _find(u: Unit) -> void:
	_found[u.id] = _army.time + float(_rules.found_hours) * HOUR


func _on_removed(u: Unit) -> void:
	if u.domain == "sea":
		for table: Dictionary in [_wakes, _torpedoes, _missiles, _found]:
			table.erase(u.id)
		if u.deck != null:
			_sink_deck(u)
	_ashore.erase(u.id)


## A carrier is gone, and what stood on its deck with it. Aircraft in the air look
## for another place to land.
func _sink_deck(u: Unit) -> void:
	var deck := u.deck
	deck.done = false
	for q: Unit in _army.aircraft_of(u.side).duplicate():
		if q.base != deck or not q.alive:
			continue
		q.look_at_base()
		if not q.flying:
			_army.air._lose(q, "went down with %s" % u.name)
			_combat._deaths = true
	deck.ship = null
	u.deck = null


# ---------------------------------------------------------------- fights

## One ship fires with everything that reaches something.
func _fight(u: Unit, hours: float) -> void:
	if _wakes.get(u.id, 0.0) > _army.time or u.ammo <= 0.0:
		return
	var a := arms(u.kind)
	if a.reach <= 0.0:
		return
	var near := _army.sync().enemies_below(u.side, u.position, a.reach + 40.0)
	if near.is_empty() and u.target_building == null:
		_wakes[u.id] = _army.time + 3.0  # nothing can be here sooner
		return
	var vessels: Array[Unit] = []
	var subs: Array[Unit] = []
	var ashore: Array[Unit] = []
	for q: Unit in near:
		if not q.alive or q.domain == "air":
			continue
		if q.domain == "land" and not q.at_sea():
			# Troops ashore: only those that the guns reach.
			if a.shore > 0.0 and Globe.distance(q.position, u.position) <= a.guns_km and knows(u.side, q):
				ashore.append(q)
			continue
		if q.line == "submarine":
			if a.sonar_km > 0.0 and Globe.distance(q.position, u.position) <= a.sonar_km * float(arms(q.kind).quiet):
				_find(q)
			if knows(u.side, q):
				subs.append(q)
		elif not knows(u.side, q):
			continue
		else:
			vessels.append(q)
	if vessels.is_empty() and subs.is_empty() and ashore.is_empty() and u.target_building == null:
		return
	var health := 0.35 + 0.65 * u.strength / 100.0
	if a.sea_missile > 0.0 and not vessels.is_empty():
		_fire_missiles(u, a, vessels)
	if a.torpedo > 0.0:
		_fire_torpedoes(u, a, vessels, subs)
	if a.depth > 0.0 and not subs.is_empty():
		var sub := _best(u, subs, minf(a.sonar_km, 8.0))
		if sub != null:
			_spend(u, hours)
			_hit(u, sub, a.depth * hours * health / sub.defence * _rng.randf_range(0.5, 1.5), "puff")
	if a.guns <= 0.0:
		return
	var foe := _best(u, vessels, a.guns_km)
	if foe != null:
		var share: float = Globe.distance(u.position, foe.position) / a.guns_km
		_spend(u, hours)
		_hit(u, foe, a.guns * float(_rules.gun_hits) * hours * health * lerpf(1.4, 0.6, share) / foe.defence * _rng.randf_range(0.6, 1.4), "shell")
	elif u.target_building != null:
		var f := u.target_building
		if Globe.distance(u.position, f.position) <= a.guns_km:
			_spend(u, hours)
			_show(u, f.position, null, "shell")
			_army.air._hit_building(u, f, a.shore / 24.0 * hours * health * _rng.randf_range(0.6, 1.4) * 1.5, "shelled")
	elif u.stance != Unit.Stance.RESERVE or u.target != null or u.side != _army.player:
		var troops := _best(u, ashore, a.guns_km)
		if troops != null:
			_spend(u, hours)
			_hit(u, troops, a.shore / 24.0 * hours * health / troops.defence * _rng.randf_range(0.6, 1.4), "shell")


## The target of a weapon: the one it was sent at, or else the nearest, but the
## dearer ones count as nearer.
func _best(u: Unit, list: Array[Unit], km: float) -> Unit:
	var best: Unit = null
	var best_score := INF
	for q in list:
		var d := Globe.distance(q.position, u.position)
		if d > km or not q.alive:
			continue
		if q == u.target:
			return q
		var score := d - (float(arms(q.kind).cost) * 0.02 if q.domain == "sea" else 0.0)
		if score < best_score:
			best_score = score
			best = q
	return best


func _spend(u: Unit, hours: float) -> void:
	u.ammo = maxf(0.0, u.ammo - 100.0 * hours / (u.ammo_days * 24.0))
	u.last_fired = _army.time


func _hit(u: Unit, q: Unit, amount: float, how: String) -> void:
	_show(u, q.position, q, how)
	q.battle_at = Vector2(INF, INF) if q.domain == "sea" else q.battle_at
	_combat.damage(q, amount, u)


func _show(u: Unit, at: Vector2, q: Unit, how: String) -> void:
	if not _combat.sees(_army.player, u.position) and not _combat.sees(_army.player, at):
		return
	match how:
		"shell":
			_combat.effects.append({"kind": "flash", "at": u.position, "age": 0.0, "life": 0.3, "a": u})
			_combat.effects.append({"kind": "shell", "from": u.position, "to": at, "age": 0.0, "life": 0.7, "a": u})
		"missile":
			_combat.effects.append({"kind": "missile", "from": u.position, "to": at, "age": 0.0, "life": 1.4,
					"own": u.side == _army.player, "a": u, "b": q})
		"torpedo":
			_combat.effects.append({"kind": "tracer", "from": u.position, "to": at, "age": 0.0, "life": 0.9,
					"own": u.side == _army.player, "a": u, "b": q})
			_combat.effects.append({"kind": "boom", "at": at, "age": 0.0, "life": 0.9, "radius": 1.5})
		"puff":
			_combat.effects.append({"kind": "puff", "at": at, "age": 0.0, "life": 0.9})


func _fire_missiles(u: Unit, a: Dictionary, vessels: Array[Unit]) -> void:
	var share := float(_rules.missile_ammo)
	if _missiles.get(u.id, 0.0) > _army.time or u.ammo < share:
		return
	var best := _best(u, vessels, a.sea_missile_km)
	if best == null or float(arms(best.kind).cost) < 40.0 and best != u.target and best.domain == "sea":
		return  # (not on a gunboat)
	_missiles[u.id] = _army.time + float(_rules.missile_hours) * HOUR
	u.ammo -= share
	u.last_fired = _army.time
	# The target and the ships around it shoot some down.
	var through := 1.0
	var guards := 0
	for q in vessels:
		var stops: float = arms(q.kind).stops_ship if q.domain == "sea" else 0.0
		if stops > 0.0 and guards < 3 and q.ammo > 0.0 and Globe.distance(q.position, best.position) <= float(_rules.guard_km):
			through *= 1.0 - stops * q.strength / 100.0
			guards += 1
	var hits := 0
	for i in maxi(1, ceili(a.sea_salvo * u.strength / 100.0)):
		hits += int(_rng.randf() < through * float(_rules.missile_hits))
	_show(u, best.position, best, "missile")
	if hits > 0:
		_combat.damage(best, a.sea_missile * hits / best.defence * _rng.randf_range(0.7, 1.3), u)
	if u.line == "submarine":
		_find(u)


func _fire_torpedoes(u: Unit, a: Dictionary, vessels: Array[Unit], subs: Array[Unit]) -> void:
	if _torpedoes.get(u.id, 0.0) > _army.time or u.ammo < float(_rules.torpedo_ammo):
		return
	# Also at submarines, if it can hear them.
	var foe := _best(u, vessels + subs if a.sonar_km > 0.0 else vessels, a.torpedo_km)
	if foe == null:
		return
	_torpedoes[u.id] = _army.time + float(_rules.torpedo_hours) * HOUR
	u.ammo -= float(_rules.torpedo_ammo)
	u.last_fired = _army.time
	_show(u, foe.position, foe, "torpedo")
	var unseen := is_hidden(u)
	if _rng.randf() < float(_rules.torpedo_hits) * (1.3 if unseen else 1.0) * (0.5 + 0.5 * u.strength / 100.0):
		_combat.damage(foe, a.torpedo / sqrt(foe.defence) * _rng.randf_range(0.7, 1.3), u)
	if u.line == "submarine":
		_find(u)


# ---------------------------------------------------------------- one hour

func _hour(side: int) -> void:
	_look_for_harbours(side)
	if _politics.countries[side].surrendered:
		return
	var ships := _army.ships_of(side)
	if not ships.is_empty():
		var war := _politics.is_at_war(side)
		if war or _rest_needed(side):
			var still := _army.cheats.has("still", side)
			var ports := _enemy_ports(side) if war else []
			for i in ships.size():
				if ships[i].alive:
					if war:
						_take_waters(ships[i])
					if not still:
						_think(ships[i], i, war, ports)
		if side != _army.player and not _army.cheats.has("still", side):
			_fill_decks(side)
	if posmod(int(_army.time / HOUR), PARTS_OF_DAY) == side % PARTS_OF_DAY:
		_day(side)


## In peace the ships of a computer country lie in harbour, and there is nothing to
## decide for most of them.
func _rest_needed(side: int) -> bool:
	return side == _army.player or _politics.countries[side].alert.sea >= Alerts.Level.MEDIUM \
			or _army.ships_of(side).any(func(u: Unit) -> bool: return Globe.distance(u.position, u.home) > 10.0 or u.recovering or u.target != null)


## What a ship does by itself.
func _stance(u: Unit, number: int, war: bool) -> Unit.Stance:
	if u.side == _army.player:
		return u.stance
	if not war:
		return Unit.Stance.DEFEND if _politics.countries[u.side].alert.sea >= Alerts.Level.MEDIUM else Unit.Stance.RESERVE
	# A third guards the own coast; all of them if the enemy is much stronger.
	if number % 3 == 2 or u.line == "gunboat":
		return Unit.Stance.DEFEND
	var theirs := 0.0
	for c in _politics.country_list():
		if _politics.at_war(u.side, c.id):
			theirs = maxf(theirs, _power_now(c.id))
	return Unit.Stance.ATTACK if u.line == "submarine" or _power_now(u.side) > theirs * 0.6 else Unit.Stance.DEFEND


# Worked out once for each moment: many ships ask.
var _powers := {}
var _powers_at := -1.0

func _power_now(side: int) -> float:
	if _powers_at != _army.time:
		_powers_at = _army.time
		_powers = {}
	if not _powers.has(side):
		_powers[side] = power(side)
	return _powers[side]


func _think(u: Unit, number: int, war: bool, ports: Array) -> void:
	var own := u.side == _army.player
	var in_port := harbour_of(u)
	if u.recovering:
		if u.strength >= FIT and u.ammo >= FIT and (u.fuel_km <= 0.0 or u.fuel >= FIT):
			u.recovering = false
			if own:
				message.emit("%s is ready for sea again." % u.name, "good")
		elif in_port.is_empty() and not u.is_moving() and not u.waiting_for_route:
			_go_home(u)
			return
		else:
			return
	var home := _nearest_harbour(u)
	var way_home := Globe.distance(home, u.position) if home != Vector2.INF else INF
	var dry := u.fuel_km > 0.0 and home != Vector2.INF and u.fuel < 100.0 * way_home * 1.6 / u.fuel_km + 8.0
	var hurt := u.strength < BEATEN or u.ammo < EMPTY
	if in_port.is_empty() and home != Vector2.INF and (dry or (hurt and not (own and u.stance == Unit.Stance.HOLD))) \
			and not (u.player_order and u.is_moving() and u.target == null and not dry):
		if own:
			message.emit("%s %s and sails home." % [u.name, "is badly hurt (%d%%)" % u.strength if u.strength < BEATEN
					else "is running out of fuel" if dry else "is out of ammunition"], "warn")
		_go_home(u)
		return
	if not in_port.is_empty() and hurt and u.target == null and not u.is_moving():
		u.recovering = true
		return
	if u.player_order:
		u.by_hand = true
		if u.is_moving() or u.waiting_for_route or u.target != null or u.target_building != null or not u.orders.is_empty():
			return
		u.player_order = false
		u.home = u.position
	var stance := _stance(u, number, war)
	if stance == Unit.Stance.HOLD:
		return
	if u.target_building != null:
		return
	if u.target != null:
		var leash := HUNT_REACH * 1.3 if stance == Unit.Stance.ATTACK else GUARD_REACH * 1.3
		if stance != Unit.Stance.RESERVE and Globe.distance(u.target.position, u.home if stance == Unit.Stance.DEFEND else u.position) < leash:
			return
		_drop_target(u)
	if stance == Unit.Stance.RESERVE:
		if in_port.is_empty() and not u.is_moving() and not u.waiting_for_route:
			u.home = resting_place(u)
			_go(u, u.home)
		return
	if war and u.ammo > 30.0:
		var foe := _prey(u, stance)
		if foe != null:
			if order_attack(u, foe) == "":
				u.player_order = false
				return
	if stance == Unit.Stance.ATTACK and not ports.is_empty() and u.line != "gunboat":
		var near := ports.filter(func(p: Dictionary) -> bool: return u.fuel_km <= 0.0 or p.km < u.fuel_km * WORKS_WITHIN)
		if not near.is_empty():
			var port: Dictionary = near[number / TOGETHER % near.size()]
			u.home = place_off(port.at, LURK_KM if u.line in ["submarine", "carrier"] else OFF_PORT_KM, number)
	elif stance == Unit.Stance.DEFEND and not own and Globe.distance(u.home, home) > GUARD_REACH:
		u.home = resting_place(u)
	if Globe.distance(u.position, u.home) > 12.0 and not u.is_moving() and not u.waiting_for_route:
		if not _go(u, u.home):
			u.home = u.position


func _go(u: Unit, to: Vector2) -> bool:
	if order_to(u, to) != "":
		return false
	u.player_order = false
	return true


func _go_home(u: Unit) -> void:
	var at := _nearest_harbour(u)
	if at == Vector2.INF:
		return
	u.target = null
	u.target_building = null
	var post := u.home
	if _go(u, at):
		u.recovering = true
		u.home = post


## Where a ship waits when it is in reserve: its home port, if that is still ours.
func resting_place(u: Unit) -> Vector2:
	for h: Dictionary in harbours(u.side):
		if Globe.distance(h.at, u.garrison) < 5.0:
			return u.garrison
	var at := _nearest_harbour(u)
	if at != Vector2.INF:
		u.garrison = at
		return at
	return u.position


## A place at sea off a port, on the side of the open water. Several ships do not
## all lie in the same spot.
func place_off(dock: Vector2, km: float, number: int) -> Vector2:
	var best := dock
	var best_score := -INF
	for i in 12:
		var p := Globe.wrap(dock + Vector2.from_angle((i + (number % TOGETHER) * 0.2) * TAU / 12.0) * km)
		var cell := MovementGrid.cell_at(p)
		if cell < 0 or not _is_ocean(cell) or _world.is_land_at(p.x, p.y):
			continue
		var score := -absi((i - number * 3) % 12) * 0.1
		for j in 6:  # water all around
			var q := Globe.wrap(p + Vector2.from_angle(j * TAU / 6.0) * km)
			var beside := MovementGrid.cell_at(q)
			score += 1.0 if beside >= 0 and _is_ocean(beside) else 0.0
		if score > best_score:
			best_score = score
			best = p
	return best


## The enemy ship or troop transport to go after, unless its friends are too strong.
func _prey(u: Unit, stance: Unit.Stance) -> Unit:
	var a := arms(u.kind)
	var middle := u.position if stance == Unit.Stance.ATTACK else u.home
	var reach := HUNT_REACH if stance == Unit.Stance.ATTACK else GUARD_REACH
	if u.line == "gunboat":
		reach = 60.0
	elif u.line == "carrier":
		return null  # its aircraft do that
	var best: Unit = null
	var best_d := INF
	var near := _army.sync().enemies_below(u.side, middle, reach)
	for q: Unit in near:
		if not q.alive or not afloat(q) or not knows(u.side, q) or (q.line == "submarine" and a.depth <= 0.0) \
				or water_near(u, q.position) == Vector2.INF:
			continue
		var d := Globe.distance(q.position, u.position)
		if d < best_d:
			best_d = d
			best = q
	if best == null or u.line == "submarine":
		return best
	var theirs := 0.0
	for q: Unit in near:
		if q.domain == "sea" and q.alive and knows(u.side, q) and Globe.distance(q.position, best.position) < 60.0:
			theirs += float(arms(q.kind).cost) * q.strength
	var ours := 0.0
	for q in _army.ships_of(u.side):
		if q.alive and Globe.distance(q.position, u.position) < 90.0:
			ours += float(arms(q.kind).cost) * q.strength
	return best if ours * 1.4 >= theirs else null


## The enemy's ports on the open sea, the nearest to the own main port first.
func _enemy_ports(side: int) -> Array:
	var own := harbours(side)
	var from: Vector2 = own[0].at if not own.is_empty() else _politics.countries[side].capital_position
	var out := []
	for c in _politics.country_list():
		if _politics.at_war(side, c.id) and not c.surrendered:
			for h: Dictionary in harbours(c.id):
				if h.own and not h.yard:
					out.append({"at": h.at, "cell": h.cell, "owner": c.id, "km": Globe.distance(h.at, from)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.km < b.km if a.km != b.km else a.cell < b.cell)
	return out


## Refuelling and rearming, once an hour (called by Supply).
func supply(u: Unit) -> void:
	if harbour_of(u).is_empty():
		return
	var share := 100.0 / float(_rules.refill_hours)
	u.ammo = minf(100.0, u.ammo + _combat.supply._draw(u.side, "mil", u.ammo_goods, minf(share, 100.0 - u.ammo)))
	u.fuel = minf(100.0, u.fuel + _combat.supply._draw(u.side, "oil", u.fuel_goods, minf(share, 100.0 - u.fuel)))


## How much of its strength a ship gets back in a day where it is now.
func repairs(u: Unit) -> float:
	var h := harbour_of(u)
	return 0.0 if h.is_empty() else float(_rules.yard_repair_per_day if h.yard else _rules.repair_per_day)


# ---------------------------------------------------------------- waters, trade and blockade

## Can this ship hold waters against others? (Submarines and river boats cannot.)
func _holds(u: Unit) -> bool:
	return u.alive and u.line in ["battleship", "destroyer", "carrier"] and u.strength > 25.0


## A warship takes the enemy's waters around it, and gives back those the enemy
## took, unless an enemy warship is there too.
func _take_waters(u: Unit) -> void:
	if not _holds(u):
		return
	var waters := _politics.waters
	var km := float(_rules.blockade_km)
	var take := {}  # who gets them -> hexes
	for h in waters.near(u.position, km):
		var holder := waters.holder(h)
		if holder == u.side:
			if _blockade.has(h):
				_blockade[h] = _army.time
			continue
		if not _politics.at_war(u.side, holder):
			continue
		var rightful := waters.rightful(h)
		var who := rightful if rightful == u.side or rightful in _politics.lets_through(u.side) else u.side
		if not take.has(who):
			take[who] = PackedInt32Array()
		take[who].append(h)
	if take.is_empty():
		return
	for q: Unit in _army.sync().enemies_below(u.side, u.position, km + 10.0):
		if q.domain == "sea" and _holds(q) and not q.recovering:
			return  # first that one must go
	for who: int in take:
		waters.claim(who, take[who])
		for h: int in take[who]:
			if waters.held.get(h, 0) == who:
				_blockade[h] = _army.time
			else:
				_blockade.erase(h)
	if u.side == _army.player:
		for p: Dictionary in _army.sea_lanes.ports:
			if not _told.has(p.cell) and _politics.at_war(u.side, SeaLanes.holder(p)) and Globe.distance(p.at, u.position) < km + 15.0:
				_told[p.cell] = true
				message.emit("Your ships hold the waters off %s: nothing gets in or out, and your troops can land there." % (
						(p.facility as Facility).name if p.has("facility") else (p.city as City).name), "good")


## Once a day for each country: waters are free again when the ships have left, and
## how much trade the enemy's submarines stop.
func _day(side: int) -> void:
	_open_canals()
	var waters := _politics.waters
	var free := {}
	for h: int in _blockade.keys():
		if waters.held.get(h, 0) == 0:
			_blockade.erase(h)
		elif waters.held[h] == side and _army.time - float(_blockade[h]) > float(_rules.blockade_ends_days) * DAY:
			_blockade.erase(h)
			var rightful := waters.rightful(h)
			if not free.has(rightful):
				free[rightful] = PackedInt32Array()
			free[rightful].append(h)
	for who: int in free:
		waters.claim(who, free[who])
	if side == _army.player:
		_told.clear()
	_raided.erase(side)
	if not _politics.is_at_war(side):
		return
	var lurking := 0
	var ports := harbours(side)
	for u in _army.ships():
		if u.line == "submarine" and u.alive and not u.recovering and u.ammo > EMPTY and _politics.at_war(side, u.side) \
				and ports.any(func(h: Dictionary) -> bool: return h.own and Globe.distance(h.at, u.position) < float(_rules.raid_km)):
			lurking += 1
	if lurking > 0:
		_raided[side] = minf(float(_rules.raid_most), lurking * float(_rules.raid))
	if side != _army.player and not _army.cheats.has("still", side):
		_plan_landing(side)


## The share of a country's sea trade that gets past the enemy's submarines.
func trade_left(side: int) -> float:
	return 1.0 - float(_raided.get(side, 0.0))


# ---------------------------------------------------------------- landings

## No way leads over land or between own ports to where an army was sent. Can it
## land there from the sea? It marches to a port first (or, without one, to the
## coast), sails, and goes on by land. False if there is no way at all.
func send_ashore(u: Unit) -> bool:
	if u.domain != "land" or _army == null:
		return false
	var goal := u.destination
	if _ashore.get(u.id, Vector2.INF) == goal:
		_ashore.erase(u.id)
		return false  # it could not even get to the port
	_ashore.erase(u.id)
	var from := _way_out(u)
	if from.is_empty():
		return false
	var beach := beach_for(u.side, goal, from.sea)
	var refused := ""
	if beach.is_empty():
		refused = "there is no way by land, and no coast within %d km of there where an army could land." % _rules.landing_km
	elif not _is_open(u.side, beach.sea):
		refused = "an army can only land where your warships hold the waters. Send some to that coast first."
	u.target = null
	if refused == "" and Globe.distance(from.land, u.position) > 12.0:
		_ashore[u.id] = from.land
		u.orders.insert(0, goal)
		_army._request_route(u, from.land)
		return true
	if refused == "":
		refused = _sail(u, from.sea, beach, goal)
	if refused != "":
		if u.side == _army.player:
			message.emit("%s: %s" % [u.name, refused], "warn")
		u.orders.clear()
	return true


## Where an army leaves the land it stands on: { "land", "sea" } ({}: nowhere).
func _way_out(u: Unit) -> Dictionary:
	var island := _politics.island_of(HexGrid.hex_at(u.position.x, u.position.y))
	var friends := _politics.lets_through(u.side)
	var out := {}
	var best_d := INF
	for p: Dictionary in _army.sea_lanes.ports:
		if (SeaLanes.holder(p) == u.side or SeaLanes.holder(p) in friends) and _politics.island_of(SeaLanes.hex_of(p)) == island:
			var d := Globe.distance(p.at, u.position)
			if d < best_d and dock_near(p.at) != Vector2.INF:
				best_d = d
				out = {"land": p.at, "sea": dock_near(p.at)}
	if not out.is_empty():
		return out
	# No port: from the open coast, as after a landing, if no enemy is in the way.
	out = beach_for(u.side, u.position, u.position, true)
	return out if not out.is_empty() and _is_open(u.side, out.sea) else {}


## The best place on the coast near a goal: {"sea", "land"} ({} if none).
## `anywhere`: also on the land of a country it is at peace with.
func beach_for(side: int, goal: Vector2, from: Vector2, anywhere := false) -> Dictionary:
	var island := _politics.island_of(HexGrid.hex_at(goal.x, goal.y))
	var best := {}
	var best_score := INF
	var open := {}  # sea cell -> may troops land from there?
	var most := float(_rules.landing_km)
	for c in _cells_near(goal, ceili(most / MovementGrid.CELL_KM)):
		if not _army.grid.land[c]:
			continue
		var land := MovementGrid.centre(c)
		var km := Globe.distance(land, goal)
		var h := HexGrid.hex_at(land.x, land.y)
		if km > most or not _world.hex_land[h] or _politics.island_of(h) != island \
				or not (anywhere or _politics.may_enter(side, _politics.owner_of(h))):
			continue
		for d in _cells_near(land, 1):
			if not _is_ocean(d):
				continue
			var sea := MovementGrid.centre(d)
			var score := km + Globe.distance(sea, from) * 0.05
			if score >= best_score:
				continue
			# Near the goal, and rather where no enemy holds the waters.
			if not open.has(d):
				open[d] = _is_open(side, sea)
			score += 0.0 if open[d] else 400.0
			if score < best_score:
				best_score = score
				best = {"sea": sea, "land": land}
	return best


## Can a side's troops land from this place at sea? Not where an enemy holds most
## of the waters around it.
func _is_open(side: int, sea: Vector2) -> bool:
	var near := _politics.waters.near(sea, MovementGrid.CELL_KM)
	var theirs := 0
	for h in near:
		theirs += int(_politics.at_war(side, _politics.waters.holder(h)))
	return theirs * 2 <= near.size()


## Supplies also come over the beaches where a country landed, as long as it has
## the land there and no enemy the waters: movement cells (see Supply).
func beaches(side: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for each: Array in _landed.get(side, []):
		var land := MovementGrid.centre(each[0])
		if _politics.owner_of(HexGrid.hex_at(land.x, land.y)) == side and _is_open(side, each[1]):
			out.append(each[0])
	return out


func _sail(u: Unit, dock: Vector2, beach: Dictionary, goal: Vector2) -> String:
	var table := SeaLanes._sailing_costs(_army.grid, _army.types.ship_speed_kmh)
	if _nothing.is_empty():
		_nothing.resize(MovementGrid.COUNT)
	table.road = _nothing
	table.rail = _nothing
	var cells: PackedInt32Array = Pathfinder.find(MovementGrid.cell_at(dock), MovementGrid.cell_at(beach.sea), table)[0]
	if cells.is_empty():
		return "no way leads there by sea."
	var points := PackedVector2Array()
	for c in cells:
		points.append(MovementGrid.centre(c))
	# Straight across open water, then the last stretch to the beach.
	var none := PackedFloat32Array()
	none.resize(points.size())
	var flat := PackedByteArray()
	flat.resize(points.size())
	_army.sync().shape_route(u, points, flat, none, table.open, [], Army.SPUR_KM)
	points = u.path
	points.insert(0, u.position)
	points.append(beach.land)
	var by_ship := PackedByteArray()
	by_ship.resize(points.size())
	by_ship.fill(1)
	by_ship[0] = 0
	none = PackedFloat32Array()
	none.resize(points.size())
	u.waiting_for_route = false
	u.destination = beach.land
	u.set_route(points, by_ship, none)
	u.route_hours = _army.hours_left(u)
	var landed: Array = _landed.get(u.side, []).filter(func(each: Array) -> bool: return each[0] != MovementGrid.cell_at(beach.land))
	landed.append([MovementGrid.cell_at(beach.land), beach.sea])
	_landed[u.side] = landed.slice(-MOST_BEACHES)
	if Globe.distance(beach.land, goal) > 3.0 and (u.orders.is_empty() or u.orders[0] != goal):
		u.orders.insert(0, goal)
	return ""


## A computer country lands beside an enemy town where its ships hold the waters
## and few troops are in sight.
func _plan_landing(side: int) -> void:
	var best: City = null
	var best_score := INF
	for city in _politics.cities:
		if not _politics.at_war(side, city.owner):
			continue
		var dock := dock_near(city.position, 2)
		if dock == Vector2.INF or _politics.waters.held.get(HexGrid.hex_at(dock.x, dock.y), 0) != side:
			continue
		var guards := 0
		for q: Unit in _army.sync().enemies_below(side, city.position, 60.0):
			guards += int(q.alive and q.fights() and not afloat(q))
		if guards <= 2 and guards * 100.0 - city.population < best_score:
			best_score = guards * 100.0 - city.population
			best = city
	if best == null:
		return
	var island := _politics.island_of(best.hex)
	var ready: Array[Unit] = []
	var there := 0
	for u in _army.of_side(side):
		if not u.alive or not u.captures or not u.mobile:
			continue
		if _politics.island_of(HexGrid.hex_at(u.position.x, u.position.y)) == island or u.at_sea() or _ashore.has(u.id):
			there += 1
		elif u.strength >= 70.0 and u.ammo >= 70.0 and u.target == null and u.helping == null and not u.recovering and not u.resupplying \
				and u.push_until < _army.time and not u.is_moving():
			ready.append(u)
	if there >= LANDING_UNITS * 2 or ready.size() < LANDING_UNITS * 2:
		return  # (some must stay at home)
	ready.sort_custom(func(a: Unit, b: Unit) -> bool:
			var da := Globe.distance_squared(a.position, best.position)
			var db := Globe.distance_squared(b.position, best.position)
			return da < db if da != db else a.id < b.id)
	for u in ready.slice(0, LANDING_UNITS):
		if _army.order_move(u, best.position) == "":
			u.player_order = false
			u.home = best.position
			u.push_until = _army.time + DAY * 12.0
	if best.owner == _army.player:
		message.emit("Intelligence: %s is getting an army ready to land near %s." % [_politics.countries[side].name, best.name], "bad")


# ---------------------------------------------------------------- carriers

## The flight decks of a country's carriers.
func decks(side: int) -> Array[Facility]:
	var out: Array[Facility] = []
	for u in _army.ships_of(side):
		if u.alive and u.deck != null:
			out.append(u.deck)
	return out


## A new ship gets a flight deck, if it is a carrier.
func fit_out(u: Unit) -> void:
	if _army == null or arms(u.kind).aircraft <= 0.0 or u.deck != null:
		return
	var f := Facility.new()
	f.kind = "deck"
	f.owner = u.side
	f.position = u.position
	f.hex = HexGrid.hex_at(u.position.x, u.position.y)
	f.name = u.name
	f.ship = u
	u.deck = f


## May this kind of aircraft land on a ship?
func fits_deck(kind: String) -> bool:
	return not _army.types.kinds[kind].get("no_deck", false)


## A computer country sends aircraft to its carriers.
func _fill_decks(side: int) -> void:
	for deck in decks(side):
		if _economy.production.room(deck) <= 0:
			continue
		for q in _army.aircraft_of(side):
			if q.alive and not q.flying and q.mission == "" and q.base != null and q.base.ship == null and fits_deck(q.kind) \
					and _army.air.ready(q) and _army.air.order_ferry(q, deck) == "":
				return  # one an hour


# ---------------------------------------------------------------- fleets at the start

## The ships a country has at the start: line -> how many. None without a port.
func fleet_at_start(side: int) -> Dictionary:
	var c := _politics.countries[side]
	if harbours(side).filter(func(h: Dictionary) -> bool: return h.own).is_empty():
		return {}
	var size := 2.0
	if _politics.countries[side].surrendered:
		return {}
	if MapPlan.is_earth():
		size = sqrt(_politics.people_at_start[side] * c.wealth) * c.technology * 0.9
		if _politics.is_sea_nation(side):
			size *= 1.4  # an island lives by the sea
		size = minf(size, MOST_AT_START)
	elif c.island:
		size = 2.6
	var carriers := roundi(size * 0.45 if size < 4.0 else size * 0.25)
	if MapPlan.is_earth() and size < CARRIER_FROM and not (size >= 3.8 and _politics.is_sea_nation(side)):
		carriers = 0
	return {"battleship": roundi(size), "destroyer": maxi(1, roundi(size * 1.5)), "submarine": roundi(size * 0.9),
			"carrier": carriers}


## Every country gets its ships and a shipyard (see Starts).
func place_fleets(began: float) -> void:
	year = began
	_open_canals()
	for c in _politics.country_list():
		var fleet := fleet_at_start(c.id)
		first_fleet[c.id] = fleet
		if fleet.is_empty():
			continue
		var docks := harbours(c.id).filter(func(h: Dictionary) -> bool: return h.own and not h.yard)
		if docks.is_empty():
			continue
		if _economy.production.places(c.id, "sea").is_empty() and fleet.battleship + fleet.destroyer >= 2:
			_economy._seed(c.id, "shipyard", docks[0].at, true)
		var number := 0
		for line: String in fleet:
			var model := _economy.production.newest(c.id, line)
			if model == "":
				continue
			for i: int in fleet[line]:
				# Together in groups, in the first few ports.
				var at: Vector2 = docks[number / TOGETHER % mini(docks.size(), 5)].at
				number += 1
				var u := _army.add_unit(model, c.id, at)
				if u.deck != null:
					fill_new_deck(u)
	_harbours.clear()


func fill_new_deck(ship: Unit) -> void:
	for model in deck_crew(ship.kind, func(line: String) -> String: return _economy.production.newest(ship.side, line)):
		_army.add_unit(model, ship.side, ship.position).base = ship.deck


## The aircraft a new carrier begins with, fighters and bombers. `newest`: the
## newest model of a line that the country knows.
func deck_crew(carrier: String, newest: Callable) -> Array[String]:
	var out: Array[String] = []
	for i in ceili(arms(carrier).aircraft / 2.0):  # (there is room for more)
		var model: String = newest.call(["fighter", "bomber"][i % 2])
		if model == "" or not fits_deck(model):
			model = newest.call("fighter")
		if model != "" and fits_deck(model):
			out.append(model)
	return out


## The Panama canal opened in August 1914. (Suez is older than the game.)
func _open_canals() -> void:
	var open := MapPlan.is_earth() and year + _army.time / DAY / 365.0 >= 1914.6
	if open != _panama:
		_panama = open
		_open.clear()
		_army.pathfinder.clear_cache()


## After loading a game.
func after_loading() -> void:
	_open.clear()
	_powers_at = -1.0


## How many ships of each line a computer country wants now.
func wanted(side: int) -> Dictionary:
	var out := {}
	var first: Dictionary = first_fleet.get(side, {})
	for line: String in first:
		if _economy.production.newest(side, line) != "":
			out[line] = ceili(int(first[line]) * (Production.WAR_SIZE if _politics.is_at_war(side) else 1.0))
	return out


# ---------------------------------------------------------------- in words

## What a ship is doing, in a few words.
func status(u: Unit) -> String:
	var port := harbour_of(u)
	if u.recovering:
		if port.is_empty():
			return "[color=#ffc44d]Sailing home for repairs, fuel and ammunition[/color]"
		return "[color=#ffc44d]In harbour: %s[/color]" % ("being repaired" if u.strength < FIT else "taking in fuel and ammunition")
	if u.target_building != null:
		return "Shelling %s" % u.target_building.name if not u.is_moving() else "Sailing to shell %s" % u.target_building.name
	if u.target != null:
		return "Attacking the %s %s" % [_politics.countries[u.target.side].name, u.target.name] \
				+ (" · under fire" if _army.time - u.last_hit < 2.0 else "")
	if _army.time - u.last_hit < 2.0:
		return "Under fire"
	if u.waiting_for_route:
		return "Working out a route…"
	if u.is_moving():
		return "At sea: about %s to go" % Words.duration(_army.hours_left(u)) \
				+ (", then %d more stop%s" % [u.orders.size(), "" if u.orders.size() == 1 else "s"] if not u.orders.is_empty() else "")
	if not port.is_empty():
		return "In harbour" + ("" if u.fuel >= 99.0 and u.ammo >= 99.0 else ", taking in fuel and ammunition")
	if _holds(u) and _politics.waters.near(u.position, float(_rules.blockade_km)).size() > 0:
		for h in _politics.waters.near(u.position, float(_rules.blockade_km)):
			if _blockade.has(h) and _politics.waters.held.get(h, 0) == u.side:
				return "[color=#a5d86a]Closing an enemy coast[/color]"
	return "On guard at sea"
