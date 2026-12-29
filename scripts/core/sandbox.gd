## Sandbox: does what the sandbox window asks for, at once and for any country:
## puts units and buildings on the map, gives money, goods, technologies and
## land, starts and ends wars, changes how many people live somewhere. The rules
## that stay switched on are in Cheats. Ready-made situations (Situations) are
## made with it too.
class_name Sandbox
extends RefCounted

## Up to this many units are put in one hex; more fill the hexes around it.
const STACK := 4
## An airfield is put within this many km of where aircraft are asked for.
const AIRFIELD_KM := 60.0
## Units asked for further than about this from any land are not made.
const NO_LAND_KM := 30.0

var cheats: Cheats

var _world: WorldMap
var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _diplomacy: Diplomacy
var _army_ai: ArmyAI
var _economy: Economy


## parts: as in SaveGame.
func _init(parts: Dictionary) -> void:
	_world = parts.world
	_politics = parts.politics
	_army = parts.army
	_combat = parts.combat
	_diplomacy = parts.diplomacy
	_army_ai = parts.army_ai
	_economy = parts.economy
	cheats = _army.cheats


## The countries meant by `side`: that one, or all that still exist (0).
func countries(side: int) -> Array[int]:
	if side > 0:
		return [side] as Array[int]
	var out: Array[int] = []
	for c in _politics.country_list():
		if not c.surrendered:
			out.append(c.id)
	return out


# ---------------------------------------------------------------- rules

func set_rule(rule: String, side: int, on: bool) -> void:
	for id in countries(side):
		cheats.set_rule(rule, id, on)
		_economy.work_out_budget(id)
	apply_rules()


func set_see_all(on: bool) -> void:
	cheats.see_all = on
	apply_rules()


## Tell the C++ part about the rules it follows (also after loading a game).
func apply_rules() -> void:
	_army.tell_cheats()
	_army.update_visibility()


# ---------------------------------------------------------------- units

## Put new units on the map, anywhere on land. Aircraft go to the nearest
## airfield of the country, or to a new one. Returns the units that were made.
func place_units(side: int, kind: String, at: Vector2, count := 1) -> Array[Unit]:
	var out: Array[Unit] = []
	var entry: Dictionary = _army.types.kinds[kind]
	if entry.get("domain", "land") == "air":
		return _place_aircraft(side, kind, at, count)
	if entry.get("domain", "land") == "sea":
		return _place_ships(side, kind, at, count)
	if not entry.get("mobile", false):
		var number := 0
		for u in _army.of_side(side):
			number += int(u.kind == kind)
		for h in _land_near(at, count):
			var u := _army.add_fixed(kind, side, "%s %d" % [entry.name, number + out.size() + 1], HexGrid.center(h))
			_economy._installation_hexes[h] = true
			out.append(u)
	else:
		var hexes := _land_near(at, ceili(count / float(STACK)))
		if hexes.is_empty():
			return out
		for i in count:
			var u := _army.add_unit(kind, side, HexGrid.center(hexes[i / STACK % hexes.size()]))
			u.by_hand = side == _army.player  # it stays where it was put
			out.append(u)
	_army.look_again()
	_army.update_visibility()
	return out


## The nearest hexes to a point that troops can stand on.
func _land_near(at: Vector2, count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var ring := 0
	var reach := 6.0
	while out.size() < count and ring < 12:
		out = PackedInt32Array()
		var near := {}
		for h in Population._hexes_around(at, reach):
			var cell := MovementGrid.cell_at(HexGrid.center(h))
			if _world.hex_land[h] and cell >= 0 and _army.grid.land[cell]:
				near[h] = Globe.distance_squared(HexGrid.center(h), at)
		var list := near.keys()
		list.sort_custom(func(a: int, b: int) -> bool: return near[a] < near[b] if near[a] != near[b] else a < b)
		out.append_array(PackedInt32Array(list.slice(0, count)))
		if out.is_empty() and reach > NO_LAND_KM:
			break  # the open sea
		reach *= 1.6
		ring += 1
	return out


## Ships go to the water nearest to the place (none, if that is far away).
func _place_ships(side: int, kind: String, at: Vector2, count: int) -> Array[Unit]:
	var out: Array[Unit] = []
	var spot := _army.navy.water_near(_army.types.make(kind, side, "", at), at)
	if spot != Vector2.INF:
		for i in count:
			var u := _army.add_unit(kind, side, spot)
			u.by_hand = side == _army.player
			out.append(u)
		_army.look_again()
		_army.update_visibility()
	return out


func _place_aircraft(side: int, kind: String, at: Vector2, count: int) -> Array[Unit]:
	var out: Array[Unit] = []
	while out.size() < count:
		var field: Facility = null
		var best := AIRFIELD_KM
		for f in _economy.production.places(side, "air"):
			var d := Globe.distance(f.position, at)
			if f.done and d < best and _economy.production.room(f) > 0:
				best = d
				field = f
		if field == null:
			field = place_building(side, "airfield", at)
		if field == null:
			break
		for i in mini(count - out.size(), maxi(1, _economy.production.room(field))):
			var u := _army.add_unit(kind, side, field.position)
			u.base = field
			u.by_hand = side == _army.player
			out.append(u)
	return out


## A finished building on the country's own land, near a place (or, if there is
## no room, anywhere on its land). Null if there is none.
func place_building(side: int, kind: String, at: Vector2) -> Facility:
	var h := _economy.hex_near(side, kind, at, AIRFIELD_KM)
	var f: Facility = _economy._add(side, kind, h, true) if h >= 0 else _economy._seed(side, kind, at, true, WorldMap.WIDTH_KM)
	if f == null:
		return null
	if _economy.kinds[kind].has("becomes"):
		_economy._stand_up(f)
	elif kind == "port":
		_army.open_port(f)
	return f


func heal(units: Array[Unit]) -> void:
	for u in units:
		u.strength = 100.0
		u.recovering = false


func refill(units: Array[Unit]) -> void:
	for u in units:
		u.ammo = 100.0
		u.fuel = 100.0
		u.ran_out = false
		u.cut_off = false


func set_strength(units: Array[Unit], strength: float) -> void:
	for u in units:
		u.strength = clampf(strength, 1.0, 100.0)


func remove(units: Array[Unit]) -> void:
	for u in units:
		u.alive = false
	_army.remove_dead()


## Put units somewhere else at once.
func move(units: Array[Unit], at: Vector2) -> void:
	for u in units:
		if u.domain == "sea" and _army.navy.water_near(u, at) != Vector2.INF:
			_army.put_at(u, _army.navy.water_near(u, at))
	var walkers := units.filter(func(u: Unit) -> bool: return u.domain == "land")
	var hexes := _land_near(at, ceili(walkers.size() / float(STACK)))
	if hexes.is_empty():
		walkers.clear()
	for i in walkers.size():
		_army.put_at(walkers[i], HexGrid.center(hexes[i / STACK % hexes.size()]))
	_army.look_again()
	_army.update_visibility()


# ---------------------------------------------------------------- money, goods, research

func add_money(side: int, amount: float) -> void:
	for id in countries(side):
		_economy.of(id).treasury += amount


func set_money(side: int, amount: float) -> void:
	for id in countries(side):
		_economy.of(id).treasury = amount


## Goods in store; "" means all of them.
func set_goods(side: int, commodity: String, amount: float) -> void:
	for id in countries(side):
		for c in _economy.commodities:
			if commodity in ["", c]:
				_economy.of(id).stock[c] = maxf(0.0, amount)


func add_goods(side: int, commodity: String, amount: float) -> void:
	for id in countries(side):
		for c in _economy.commodities:
			if commodity in ["", c]:
				_economy.of(id).stock[c] = maxf(0.0, _economy.of(id).stock[c] + amount)


## A technology, with everything it needs.
func learn(side: int, tech: String) -> void:
	for id in countries(side):
		for need in _economy.research.missing(id, tech):
			_economy.research.learn(id, need)
		_economy.research.learn(id, tech)
	_economy.research.look_at_world()


## Every technology up to an era (as in data/research.json).
func learn_era(side: int, era: int) -> int:
	var research := _economy.research
	var learned := 0
	for tech: String in research.techs:
		if int(research.techs[tech].era) <= era and not research.is_soon(tech):
			for id in countries(side):
				if not research.is_known(id, tech):
					learn(id, tech)
					learned += 1
	return learned


## Give all of a country's units the newest weapons it knows.
func modernise(side: int) -> int:
	var changed := 0
	for id in countries(side):
		for u in _army.of_side(id):
			var to := _economy.production.newer_for(u)
			if to != "":
				_army.types.equip(u, to)
				u.refit_to = ""
				changed += 1
	return changed


## Finish every building, unit being built, new weapon, railway and road now.
func finish_all(side: int) -> void:
	var quick := {}
	for id in countries(side):
		quick[id] = cheats.has("quick", id)
		cheats.set_rule("quick", id, true)
	for id: int in quick:
		_economy.finish_now(id)
	for id: int in quick:
		cheats.set_rule("quick", id, quick[id])


# ---------------------------------------------------------------- land

## Give all land within some km of a place to a country.
func paint(side: int, at: Vector2, km: float) -> int:
	if km <= 5.0:  # exactly the hex that was clicked
		var h := HexGrid.hex_at(at.x, at.y)
		return give_hexes(side, [h] as PackedInt32Array) if h >= 0 else 0
	return give_hexes(side, Population._hexes_around(at, km))


func give_hexes(side: int, hexes: PackedInt32Array) -> int:
	var stats := _combat.stats.duplicate()
	var changed := 0
	for h in hexes:
		var was := _politics.owner[h]
		if was > 0 and was != side:
			_combat.take_hex(h, side, true)
			changed += 1
	changed += _politics.waters.claim(side, hexes)
	_combat.stats = stats  # nobody fought for it
	if changed > 0:
		_diplomacy.affairs.bring_back(side)
	return changed


## One country gets everything another one has; its army is disbanded.
func give_country(from: int, to: int) -> void:
	if from == to or _politics.countries[from].surrendered or _politics.countries[to].surrendered:
		return
	if not _politics.at_war(from, to):
		_politics.set_war(from, to, true)
	_diplomacy.surrender(from, to)


# ---------------------------------------------------------------- countries

func war(a: int, b: int) -> void:
	_diplomacy.declare_war(a, b)


func peace(a: int, b: int) -> void:
	_diplomacy.make_peace(a, b)


## An end to every war of a country (0: of the world).
func peace_with_all(side: int) -> void:
	for pair: Vector2i in _politics.wars.keys():
		if side in [0, pair.x, pair.y]:
			_diplomacy.make_peace(pair.x, pair.y)


func relations(a: int, b: int) -> float:
	return _diplomacy.relations(a, b)


func set_relations(a: int, b: int, value: float) -> void:
	_diplomacy.change_relations(a, b, value - _diplomacy.relations(a, b))


# ---------------------------------------------------------------- how they are ruled

## Countries that do not exist (yet, or any more), by name.
func missing_countries() -> Array[Country]:
	var out: Array[Country] = []
	for c: Country in _politics.countries.slice(1):
		if c.unborn or c.surrendered:
			out.append(c)
	out.sort_custom(func(a: Country, b: Country) -> bool: return a.name < b.name)
	return out


## Let one of them be born, out of whoever holds its capital. "" or why not.
func create_country(id: int) -> String:
	var births := _diplomacy.new_countries
	var c := _politics.countries[id]
	var from := _politics.owner_of(births._capital_hex(c))
	return "" if from > 0 and births.make(id, from) else "%s cannot be made: there is no land for it." % c.name


func chances() -> Dictionary:
	return _diplomacy.chances


func governments() -> Governments:
	return _diplomacy.governments


func set_government(side: int, to: String) -> void:
	for id in countries(side):
		_diplomacy.governments.set_government(id, to)


func replace_leader(side: int) -> void:
	for id in countries(side):
		_diplomacy.governments.replace_leader(id)


# ---------------------------------------------------------------- people

func set_approval(side: int, value: float) -> void:
	for id in countries(side):
		_economy.of(id).approval = clampf(value, 0.0, 100.0)
		if cheats.is_held(id, "approval"):
			cheats.hold(id, "approval", value)


## `millions` of people, in town and country alike.
func set_population(side: int, millions: float) -> void:
	for id in countries(side):
		_economy.people.grow_country(id, millions / maxf(_economy.people.total(id), 0.001))
		_economy.of(id).population = _economy.people.total(id)
		_economy.personnel.fill_reserve(id)
		_economy.work_out_budget(id)


## Hold a number at a value (see Cheats.held), or let it go.
func hold(side: int, what: String, value: float) -> void:
	for id in countries(side):
		cheats.hold(id, what, value)
		if what == "stability":
			_politics.countries[id].stability = value
		_economy.hold_numbers(id)


func release(side: int, what: String) -> void:
	for id in countries(side):
		cheats.release(id, what)
		_economy.work_out_budget(id)
