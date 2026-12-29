## Situations: ready-made moments to test something quickly, such as a border
## war or a late game with 4,000 units. They are listed on the start screen under
## "Quick test". Such a game is a sandbox game.
##
## A situation begins at one of the start dates (Starts) and then does a list of
## steps with Sandbox. All of them are in data/situations.json, which explains
## the steps.
class_name Situations
extends RefCounted

## Launchers stand so far behind the front, in km.
const REAR_KM := 80.0
const DATA_PATH := "res://data/situations.json"

static var _data := {}
## The situation to begin with after the map was changed for it.
static var wanted := ""

var _sandbox: Sandbox
var _politics: PoliticalMap
var _economy: Economy
var _army_ai: ArmyAI
var _army: Army
var _me := 0
var _foe := 0
var _rng := RandomNumberGenerator.new()
## Where the camera should begin.
var look_at := Vector2.ZERO


static func list() -> Array:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
			return []
		_data = parsed
	return _data.situations


## The situation with this id ({} if there is none).
static func find(id: String) -> Dictionary:
	for each: Dictionary in list():
		if each.id == id:
			return each
	return {}


static func country_named(politics: PoliticalMap, title: String) -> int:
	for c in politics.country_list():
		if c.name == title:
			return c.id
	for c in politics.country_list():
		if c.name.containsn(title):
			return c.id
	return 0


func _init(parts: Dictionary, sandbox: Sandbox) -> void:
	_sandbox = sandbox
	_politics = parts.politics
	_economy = parts.economy
	_army_ai = parts.army_ai
	_army = parts.army
	_rng.seed = 77


## Do all steps. The start date must have been applied already.
func make(situation: Dictionary) -> void:
	_me = country_named(_politics, situation.country)
	_foe = country_named(_politics, situation.foe)
	_sandbox.cheats.sandbox = true
	look_at = _politics.countries[_me].capital_position
	var before := {}
	for u in _army.units:
		before[u.id] = true
	for step: Dictionary in situation.steps:
		_do(step)
	match String(situation.view):
		"front":
			look_at = _front(_me, _foe, 1)[0]
		"foe":
			look_at = _politics.countries[_foe].capital_position
		"fleet":
			if not _army.ships_of(_me).is_empty():
				look_at = _army.ships_of(_me)[-1].position
	_army.look_again()
	_army.update_visibility()


## The countries that a word in the file stands for.
func _who(word: String) -> Array[int]:
	match word:
		"me":
			return [_me]
		"foe":
			return [_foe]
		"all":
			return _sandbox.countries(0)
		"others":
			return _sandbox.countries(0).filter(func(id: int) -> bool: return id != _me)
	return [country_named(_politics, word)]


func _do(step: Dictionary) -> void:
	var against := _who(step.against)[0] if step.has("against") else 0
	for side: int in _who(step.who):
		if side == 0 or (against == side and step.do in ["war", "peace"]):
			continue
		match String(step.do):
			"learn":
				_sandbox.learn_era(side, int(step.era))
			"modernise":
				_sandbox.modernise(side)
			"army":
				_put_army(side, against, step)
			"aircraft":
				_put_aircraft(side, against, step)
			"fleet":
				_put_fleet(side, against, step)
			"sites":
				_put_sites(side, against, step)
			"war":
				_sandbox.war(side, against)
			"peace":
				_sandbox.peace(side, against)
			"rule":
				_sandbox.set_rule(step.rule, side, true)
			"money":
				_sandbox.set_money(side, float(step.amount))
			"goods":
				_sandbox.set_goods(side, "", float(step.amount))
			"pocket":
				_put_pocket(side, against, step)
			"grab":
				_grab(side, _who(step.from)[0], float(step.left))
			"strength":
				_sandbox.set_strength(_army.of_side(side), float(step.percent))
			"alert":
				_army_ai.alerts.set_level(side, step.get("domain", "land"), int(step.level) as Alerts.Level)
			"zone":
				var theaters := _army_ai.alerts.theaters
				var at := _front(side, against, 1)[0]
				# The zone on the other side of the border from there.
				var zone := theaters.zone_at(_front(against, side, 1, at)[0])
				theaters.set_zone(side, zone, Theaters.Priority.HIGH, Theaters.Focus.OFFENSIVE)
				_army_ai.alerts.assign(side)


## Places on a country's own side of its border with another one, side by side:
## the stretch nearest to `near` (or to its capital). Without a common border:
## around the point of its land nearest to the other's capital.
func _front(side: int, against: int, count: int, near := Vector2.INF) -> PackedVector2Array:
	var edge := PackedVector2Array()
	for h in HexGrid.COUNT:
		if _politics.owner[h] != side or not _army.grid.land[MovementGrid.cell_at(HexGrid.center(h))]:
			continue
		for direction in 6:
			var n := HexGrid.neighbour(h, direction)
			if n >= 0 and _politics.owner[n] == against:
				edge.append(HexGrid.center(h))
				break
	if edge.is_empty():
		edge.append(_politics.own_land_near(side, _politics.countries[against].capital_position))
	if near == Vector2.INF:
		# Between the two capitals.
		var a := _politics.countries[side].capital_position
		near = Globe.wrap(a + Globe.delta(a, _politics.countries[against].capital_position) * 0.5)
	var list := Array(edge)
	list.sort_custom(func(p: Vector2, q: Vector2) -> bool:
			return Globe.distance_squared(p, near) < Globe.distance_squared(q, near))
	var middle: Vector2 = list[0]
	list.sort_custom(func(p: Vector2, q: Vector2) -> bool:
			return Globe.distance_squared(p, middle) < Globe.distance_squared(q, middle))
	return PackedVector2Array(list.slice(0, count))


## The units of a step as a list of kinds, the newest the country knows, mixed.
func _kinds(side: int, step: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for line: String in step.units:
		var model := _economy.production.newest(side, line)
		if model != "":
			for i in int(step.units[line]):
				out.append(model)
	for i in range(out.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var other := out[i]
		out[i] = out[j]
		out[j] = other
	return out


func _put_army(side: int, against: int, step: Dictionary) -> void:
	var kinds := _kinds(side, step)
	var places := PackedVector2Array()
	match String(step.at):
		"front":
			places = _front(side, against, ceili(kinds.size() / 2.0))
		"rear":  # out of reach of the enemy's guns, and near their supplies
			var front := _front(side, against, 1)[0]
			var back := Globe.delta(front, _politics.countries[side].capital_position)
			places.append_array(_places_near(_politics.own_land_near(side, Globe.wrap(front + back.limit_length(REAR_KM))), ceili(kinds.size() / 2.0)))
		"port":
			var port := _own_port(side, against)
			places.append(port.port if not port.is_empty() else _politics.countries[side].capital_position)
		"capital":
			places.append(_politics.countries[side].capital_position)
		"spread":
			var land := PackedInt32Array()
			for h in HexGrid.COUNT:
				if _politics.owner[h] == side and _army.grid.land[MovementGrid.cell_at(HexGrid.center(h))] \
						and _politics.island_of(h) == _politics.island_of(_politics.countries[side].capital_hex):
					land.append(h)
			for i in ceili(kinds.size() / 2.0):
				places.append(HexGrid.center(land[_rng.randi_range(0, land.size() - 1)]))
	for i in kinds.size():
		var u := _army.add_unit(kinds[i], side, places[i / 2 % places.size()])
		u.by_hand = side == _army.player and step.at in ["front", "rear", "port"] and not step.get("follow", false)


## The middles of the hexes nearest to a place that troops can stand on.
func _places_near(at: Vector2, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for h in _sandbox._land_near(at, count):
		out.append(HexGrid.center(h))
	return out


## Finished sites beside the towns nearest to the front, two at each town.
func _put_sites(side: int, against: int, step: Dictionary) -> void:
	var front := _front(side, against, 1)[0]
	var towns := _politics.cities.filter(func(c: City) -> bool: return c.owner == side)
	towns.sort_custom(func(a: City, b: City) -> bool:
			return Globe.distance_squared(a.position, front) < Globe.distance_squared(b.position, front))
	var done := 0
	for kind: String in step.units:
		for i in int(step.units[kind]):
			_economy.place_installation(side, kind, towns[mini(done / 2, towns.size() - 1)].position)
			done += 1


func _put_aircraft(side: int, against: int, step: Dictionary) -> void:
	var kinds := _kinds(side, step)
	var home := _politics.own_land_near(side, _front(side, against, 1)[0], 70.0)
	var in_each := 24 if step.get("crowded", false) else int(_economy.kinds.airfield.room)
	var field: Facility = null
	for i in kinds.size():
		if i % in_each == 0:
			field = _sandbox.place_building(side, "airfield", home)
		if field == null:
			return
		var u := _army.add_unit(kinds[i], side, field.position)
		u.base = field
		u.stance = Unit.Stance.ATTACK


## The own port nearest to any port of the enemy, as in Navy.harbours ({}: none).
func _own_port(side: int, against: int) -> Dictionary:
	var goals: Array = _army.navy.harbours(against).map(func(h: Dictionary) -> Vector2: return h.at)
	if goals.is_empty():
		goals.append(_politics.countries[against].capital_position)
	var best := {}
	var nearest := INF
	for h: Dictionary in _army.navy.harbours(side):
		for goal: Vector2 in goals:
			var d := Globe.distance_squared(h.at, goal)
			if h.own and not h.yard and d < nearest:
				nearest = d
				best = h
	return best


## Ships off the own port that is nearest to the enemy. New carriers
## have their aircraft.
func _put_fleet(side: int, against: int, step: Dictionary) -> void:
	var navy := _army.navy
	var port := _own_port(side, against)
	if port.is_empty():
		return
	var kinds := _kinds(side, step)
	for i in kinds.size():
		var u := _army.add_unit(kinds[i], side, navy.place_off(port.at, Navy.OFF_PORT_KM, i / Army.STACK))
		u.by_hand = side == _army.player
		if u.deck != null:
			navy.fill_new_deck(u)


## Units behind the enemy's lines, in a small piece of land that they hold.
func _put_pocket(side: int, against: int, step: Dictionary) -> void:
	var edge := _front(against, side, 1)[0]
	var capital := _politics.countries[against].capital_position
	var at := Globe.wrap(edge + Globe.delta(edge, capital).normalized() * float(step.km))
	at = _politics.own_land_near(against, at)
	_sandbox.paint(side, at, 22.0)
	look_at = at
	var units: Array[Unit] = []
	for kind in _kinds(side, step):
		units.append_array(_sandbox.place_units(side, kind, at))
	for u in units:
		u.ammo = float(step.get("ammo", 100))


## `side` takes the land of another country, the nearest first, until only a
## part of it is left. The capital stays with its owner.
func _grab(side: int, from: int, left: float) -> void:
	var c := _politics.countries[from]
	var start := _politics.countries[side].capital_position
	var hexes: Array = []
	for h in HexGrid.COUNT:
		if _politics.owner[h] == from and Globe.distance(HexGrid.center(h), c.capital_position) > 60.0:
			hexes.append(h)
	var gap := func(h: int) -> float:
			return Globe.distance(HexGrid.center(h), start) - Globe.distance(HexGrid.center(h), c.capital_position)
	var order := {}
	for h: int in hexes:
		order[h] = gap.call(h)
	hexes.sort_custom(func(a: int, b: int) -> bool: return order[a] < order[b])
	# (Not the units on it: they are put back on their own land.)
	_sandbox.give_hexes(side, PackedInt32Array(hexes.slice(0, maxi(0, c.land - int(c.start_land * left)))))
	c.start_land = maxi(c.start_land, c.land)
	for u in _army.of_side(from):
		if u.mobile and u.domain == "land" and _politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) != from:
			_sandbox.move([u] as Array[Unit], _politics.own_land_near(from, u.position, 15.0))
