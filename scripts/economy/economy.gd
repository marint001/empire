## Economy: buildings, goods, money and people for every country. A port of
## the prototype's economy (initEconomy, econTick, econDaily, seedFac), with
## 1900 numbers from data/economy.json.
##
## Every game hour, for each country:
## 1. Buildings under construction make progress (faster with infrastructure
##    spending). Finished buildings work, lowest tier first: farms and mines,
##    then power, then factories. A building short of an input slows down.
##    Efficiency depends on approval, infrastructure and corporate tax.
## 2. The people and the army use food, goods, coal, electricity and
##    military goods. What is missing is a shortage, which hurts approval
##    (and an army short of military goods cannot recover strength).
## 3. With automatic trade on, the country's businesses sell big surpluses
##    and buy shortages on the world market. This is private trade: it does
##    not touch the treasury (a change from the prototype, whose treasury got
##    every sale, which made 1900 governments absurdly rich), but imports pay
##    the tariff. The player's Buy and Sell buttons are government trade.
## 4. Taxes come in, upkeep and government spending go out.
## 5. Work: soldiers are missing from the workforce, and buildings that cannot
##    find enough workers slow down. Schooling makes workers more skilled.
##    Unemployment and approval move. Population makes towns grow.
## Once a game day, world prices drift, and computer countries may start a
## building for their worst shortage.
class_name Economy
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

## While a message goes out: which part of the economy it comes from ("" for its own).
var speaker := ""
## A building changed hands; it was `was`'s.
signal facility_captured(f: Facility, was: int)
## A fort or air-defence site is finished: from now on it is a unit.
signal installation_ready(f: Facility, u: Unit)

const DATA_PATH := "res://data/economy.json"
const HOUR := 12.0  # sim seconds in a game hour
## Approval with nothing pushing it up or down (the prototype's value).
const APPROVAL_BASE := 58.0
## Which deposit bit each "need" requires (WorldMap.Deposit).
const NEED_BITS := {"plains": 64, "forest": 32, "oil": 1, "coal": 2, "ore": 4, "uranium": 8, "rubber": 16}
## On the Earth the countries of the computer are worked out every so many hours.
const EARTH_HOURS := 4.0
const NEED_TEXT := {"plains": "open farmland", "forest": "forest", "oil": "an oil field", "coal": "a coal deposit",
		"ore": "a metal ore deposit", "uranium": "a uranium deposit", "rubber": "warm southern lowland",
		"city": "within %d km of your city", "coast": "on the coast", "land": "anywhere on your own land"}

## The data file, as read.
var data := {}
## Commodity ids in order, their names and today's world prices.
var commodities: Array[String] = []
var names := {}
var prices := {}
var base_prices := {}
## Commodities that cannot be bought or sold abroad.
var untradeable := {}
## facility kind -> entry from the data file.
var kinds := {}
## Every building on the map.
var facilities: Array[Facility] = []
## Country id -> CountryEconomy.
var countries := {}
## Where the people live, and how their numbers grow.
var people := Population.new()
## New units: the queues of the army bases.
var production := Production.new()
## Active soldiers and the reserve.
var personnel := Personnel.new()
## What each country knows, and what it is working on.
var research := Research.new()
## Envoys and spies, which cost money (set by ForeignAffairs.setup).
var affairs: ForeignAffairs
## Set by Governments: how the countries are ruled.
var governments: Governments
# The buildings of each country, in the order of `facilities` (see buildings_of),
# and what a unit of each model costs a day.
var _by_side := {}
var _by_side_count := -1
var _upkeeps := {}
# Where things stand that need room (see _standing_things), and for how many
# buildings, which cities and how many units that was worked out.
var _standing := PackedVector2Array()
var _standing_at := PackedInt32Array([-1, -1, -1])
var _rows: Array[Vector2i] = []  # see _rows_of()
## Game hours since the start.
var hour := 0

var _world: WorldMap
var _politics: PoliticalMap
var _army: Army
var _timer := 0.0
# The country worked out last this hour.
var _turn := 0
var _rng := RandomNumberGenerator.new()
# Hex -> Facility, and hexes with forts or balloon posts (kept free).
var _by_hex := {}
# One entry per hex: 1 for the open sea (see _is_open_sea).
var _open_sea := PackedByteArray()
var _installation_hexes := {}
# What people expect a government to spend, in percent of GDP: the starting
# levels in economy.json (the prototype expected modern levels, like 3% on
# health, which no government spent in 1900). More than this pleases them.
var _usual := {}


func setup(world: WorldMap, politics: PoliticalMap, army: Army) -> void:
	_world = world
	_politics = politics
	_army = army
	_rng.seed = MapNoise.SEED + 11
	load_data()
	for u in army.units:
		if not u.mobile:
			_installation_hexes[HexGrid.hex_at(u.position.x, u.position.y)] = true
	for c in politics.country_list():
		countries[c.id] = _new_country()
	research.setup(politics, army, self)
	research.message.connect(_pass_on.bind("research"))
	_seed_buildings()
	people.setup(world, politics, army, self)
	people.message.connect(_pass_on.bind("land"))
	personnel.setup(politics, army, self)
	personnel.message.connect(_pass_on.bind("forces"))
	production.setup(politics, army, self)
	production.message.connect(_pass_on.bind("training"))
	army.types.men = people.data.men
	for u in army.units:
		u.men = production.men_of(u.kind)
	for c in politics.country_list():
		_tick(c.id)  # fill in the numbers before the first hour passes
	army.unit_removed.connect(_on_unit_removed)
	politics.hex_changed.connect(_on_hex_changed)
	politics.territory_changed.connect(_on_territory_changed)


## A message of one of the parts of the economy.
func _pass_on(text: String, tone: String, from: String) -> void:
	speaker = from
	message.emit(text, tone)
	speaker = ""


func buildings_of(side: int) -> Array[Facility]:
	if _by_side_count != facilities.size():
		_by_side = {}
		_by_side_count = facilities.size()
		for f in facilities:
			if not _by_side.has(f.owner):
				_by_side[f.owner] = [] as Array[Facility]
			(_by_side[f.owner] as Array[Facility]).append(f)
	if _by_side.has(side):
		return _by_side[side]
	var none: Array[Facility] = []
	return none


## What a million people of a country use of something a day. Poor people buy
## little that comes from factories.
func demand_of_million(side: int, commodity: String) -> float:
	var amount: float = data.demand_per_million[commodity]
	var wealth := _politics.countries[side].wealth
	return amount if wealth >= 1.0 or commodity == "agri" else amount * wealth


## Buildings came, went or changed hands: make the lists again.
func buildings_changed() -> void:
	_by_side_count = -1
	_standing_at = PackedInt32Array([-1, -1, -1])


func of(country_id: int) -> CountryEconomy:
	return countries[country_id]


## Called for every fixed simulation step.
func step(dt: float) -> void:
	# Every country is worked out once a game hour, each at its own moment in
	# it, so the work is spread out instead of coming in one lump.
	_timer += dt
	var turn := HOUR / _politics.turns()
	while _timer >= turn - 1e-6:
		_timer -= turn
		_turn += 1
		var c := _politics.countries[_politics.on_turn(_turn)]
		var each := roundi(24.0 / ticks_a_day(c.id))
		if not c.surrendered and (hour + c.id) % each == 0:
			_tick(c.id)
			personnel.hour_passed(c.id)
			production.hour_passed(c.id)
			research.hour_passed(c.id)
			if each > 1 and (hour + c.id) / each % (24 / each) == 0:
				_own_day(c, hour / 24)
		if _turn >= _politics.turns():
			_turn = 0
			hour += 1
			people.hour_passed()
			if hour % 24 == 0:
				_daily()


## How often a country is worked out in a day: every hour. On the Earth, with its
## 170 countries, only the player's: the others every few hours, for all of them
## at once (that makes no difference you could notice, and a lot for the speed).
func ticks_a_day(side: int) -> float:
	return 24.0 if side == _army.player or not MapPlan.is_earth() else 24.0 / EARTH_HOURS


# ---------------------------------------------------------------- set-up

func load_data() -> void:
	if not data.is_empty():
		return
	research.load_data()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	data = parsed
	for entry: Dictionary in data.commodities:
		commodities.append(entry.id)
		names[entry.id] = entry.name
		if not entry.get("tradeable", true):
			untradeable[entry.id] = true
		prices[entry.id] = float(entry.price)
		base_prices[entry.id] = float(entry.price)
	kinds = data.facilities
	for s: Dictionary in data.spending:
		_usual[s.id] = float(s.start)


func _new_country() -> CountryEconomy:
	var e := CountryEconomy.new()
	var start: Dictionary = data.start
	e.treasury = start.treasury
	for t: Dictionary in data.taxes:
		e.taxes[t.id] = t.start / 100.0
	for s: Dictionary in data.spending:
		e.spending[s.id] = s.start / 100.0
	for k in commodities:
		e.stock[k] = float(start.stock.get(k, start.stock.default))
		e.produced[k] = 0.0
		e.used[k] = 0.0
	return e


## A country that is being born out of another (see NewCountries): before it has
## land. It knows what that one knows, and has its taxes and spending.
func add_country(id: int, from: int) -> void:
	var e := _new_country()
	var parent := of(from)
	for what: String in ["taxes", "spending", "known", "bonuses", "makes_more"]:
		e.set(what, (parent.get(what) as Dictionary).duplicate())
	e.auto_research = {"technology": true, "units": true}
	e.treasury = 0.0
	countries[id] = e
	_army.sight_factor[id] = _army.sight_factor.get(from, 1.0)
	production.add_country(id)


## Once it has its land: `share` of the money and goods, buildings, soldiers.
func settle_in(id: int, from: int, share: float, year: float) -> void:
	var e := of(id)
	var parent := of(from)
	var money := maxf(0.0, parent.treasury) * share * 0.4  # most of it stays with the old government
	parent.treasury -= money
	e.treasury += money
	for k in commodities:
		var part: float = parent.stock[k] * share
		parent.stock[k] -= part
		e.stock[k] = part
	e.approval = 68.0
	e.service = personnel.rules().service_start
	personnel.fill_reserve(id)
	build_up(id, Starts.buildings_at(year))
	for side: int in [id, from]:
		_tick(side)


## The prototype's initEconomy: farms, power and consumer goods factories to
## match the population, plus a fixed set of mines and factories, near
## random cities of each country.
func _seed_buildings() -> void:
	for c in _politics.country_list():
		var own_cities := _politics.cities.filter(func(city: City) -> bool: return city.owner == c.id)
		if own_cities.is_empty():
			continue
		var millions := c.land * Population.AVERAGE_PER_HEX / 1.0e6
		for city: City in own_cities:
			millions += city.population
		if MapPlan.is_earth():
			millions = _politics.people_at_start[c.id]
		var per_m: Dictionary = data.demand_per_million
		var plan := {}
		for kind: String in data.start.buildings:
			plan[kind] = for_size(c.id, int(data.start.buildings[kind]))
		# Enough of the main producer for what the people use (and a spare farm).
		for pair: Array in [["agri", "farm"], ["cons", "consf"], ["elec", "power"]]:
			var out: float = kinds[pair[1]].out[pair[0]]
			plan[pair[1]] = maxi(1, ceili(millions * (demand_of_million(c.id, pair[0]) if per_m.has(pair[0]) else 0.0) / out))
		plan["farm"] += 1
		# Coal for the people, the power stations and the factories.
		var coal: float = millions * demand_of_million(c.id, "coal")
		for kind: String in plan:
			coal += float(kinds[kind]["in"].get("coal", 0.0)) * plan[kind]
		plan["coalmine"] = ceili(coal / float(kinds.coalmine.out.coal))
		for kind: String in plan:
			var nowhere := false
			for i in int(plan[kind]):
				var city: City = own_cities[_rng.randi_range(0, own_cities.size() - 1)]
				var anchor := city.position + Vector2(_rng.randf_range(-60, 60), _rng.randf_range(-60, 60))
				if not nowhere and _seed(c.id, kind, anchor, true) == null:
					nowhere = _seed(c.id, kind, anchor, true, WorldMap.WIDTH_KM) == null  # look all over the country


## The countries of the usual map are all about as big: some 15 million people.
## On the Earth a number in the data counts for so many people: a small country
## gets fewer mines and factories, a big one more (but always at least one).
func for_size(side: int, count: int) -> int:
	if not MapPlan.is_earth() or count <= 0:
		return count
	return maxi(1, roundi(count * clampf(_politics.people_at_start[side] * _politics.countries[side].wealth / 10.0, 0.1, 10.0)))


## Add the industry of a later year to a country at once (see Starts): `least`
## of each kind ({ kind: how many }), and then more farms, mines, factories and
## power stations until it makes about what it uses.
func build_up(side: int, least: Dictionary) -> void:
	var towns := _politics.cities.filter(func(city: City) -> bool: return city.owner == side)
	if towns.is_empty():
		return
	var have := {}
	for f in facilities:
		if f.owner == side:
			have[f.kind] = have.get(f.kind, 0) + 1
	var add := func(kind: String) -> bool:
		var city: City = towns[_rng.randi_range(0, towns.size() - 1)]
		var anchor := city.position + Vector2(_rng.randf_range(-90, 90), _rng.randf_range(-90, 90))
		var f := _seed(side, kind, anchor, true)
		if f == null:
			f = _seed(side, kind, anchor, true, WorldMap.WIDTH_KM)
		if f == null:
			return false
		have[kind] = have.get(kind, 0) + 1
		return true
	for kind: String in least:
		while unlocked(side, kind) and have.get(kind, 0) < for_size(side, int(least[kind])):
			if not add.call(kind):
				break
	var units := _army.of_side(side).size()
	var millions := people.total(side)
	var hopeless := {}  # no place left for these: they are bought abroad
	for i in 80:
		var makes := {}
		var uses := {}
		for c: String in data.demand_per_million:
			uses[c] = millions * demand_of_million(side, c)
		for c: String in data.demand_per_unit:
			uses[c] = uses.get(c, 0.0) + units * float(data.demand_per_unit[c])
		for kind: String in have:
			for c: String in kinds[kind]["in"]:
				uses[c] = uses.get(c, 0.0) + float(kinds[kind]["in"][c]) * have[kind] * 0.85
			for c: String in kinds[kind].out:
				makes[c] = makes.get(c, 0.0) + float(kinds[kind].out[c]) * have[kind] * 0.85 * research.makes_more(side, kind)
		var worst := ""
		var worst_share := 1.0
		for c: String in uses:
			var share: float = makes.get(c, 0.0) / maxf(uses[c], 0.01)
			if share < worst_share and not hopeless.has(c) and producer_of(side, c) != "":
				worst_share = share
				worst = c
		if worst == "":
			break
		var producer := producer_of(side, worst)
		# (A country with a billion people needs hundreds: several at once.)
		var missing: float = (uses[worst] - makes.get(worst, 0.0)) / (float(kinds[producer].out[worst]) * 0.85 * research.makes_more(side, producer))
		for k in (clampi(int(missing * 0.5), 1, 60) if MapPlan.is_earth() else 1):
			if not add.call(producer):
				hopeless[worst] = true
				break


## The kind of building a country would add to get more of something: the most
## modern one it can build and run ("" if there is none).
func producer_of(side: int, commodity: String) -> String:
	var best := ""
	for kind: String in kinds:
		if kinds[kind].out.has(commodity) and unlocked(side, kind) and (kind != "nuclear" or of(side).stock.uran > 50.0) \
				and (best == "" or kind == "nuclear"):
			best = kind
	return best


## Put a building near a point (the prototype's seedFac): the nearest
## suitable hex within `reach` km, at least 26 km from the point and 22 km
## from other buildings, installations and cities. Returns it, or null.
func _seed(side: int, kind: String, anchor: Vector2, done: bool, reach := 260.0) -> Facility:
	var where := _needs(side, kind)
	where.merge({"owner": _politics.owner, "side": side, "reach": reach, "least": 26.0, "taken": _standing_things(), "crowd": 22.0,
			"full": people.hexes(), "rows": _rows_of(side)})
	var h: int = MapTables.building_place(anchor, where, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING)
	return _add(side, kind, h, done) if h >= 0 else null


## Do new ground units march off from this kind of building?
func makes_troops(kind: String) -> bool:
	return kinds[kind].get("trains", "") in ["land", "missile"]


## What can_build() asks of a hex besides that it is free, for
## MapTables.building_place. CHANGE BOTH TOGETHER.
func _needs(side: int, kind: String) -> Dictionary:
	var need: String = kinds[kind].need
	var out := {}
	if need == "coast":
		_is_open_sea(0)
		return {"open_sea": _open_sea}
	if need == "land" or makes_troops(kind):
		out = {"cell_land": _army.grid.land, "cells": Vector2i(MovementGrid.COLS, MovementGrid.ROWS), "cell_km": MovementGrid.CELL_KM}
	if need == "land":
		return out
	if makes_troops(kind):
		var islands := PackedInt32Array([_politics.island_of(_politics.countries[side].capital_hex)])
		for port: Dictionary in _army.sea_lanes.ports:
			if SeaLanes.holder(port) == side:
				islands.append(_politics.island_of(SeaLanes.hex_of(port)))
		out.island = _politics.island_numbers()
		out.islands = islands
	if need == "city":
		out.cities = _politics.town_places(side)
		out.city_km = float(data.city_radius_km)
	else:
		out.deposits = _world.hex_deposits
		out.bits = NEED_BITS[need]
	return out


## The first and last row of hexes with land of a country: looking for a place all
## over the Earth would take long.
func _rows_of(side: int) -> Vector2i:
	if _rows.is_empty():
		var land := MapTables.by_owner(_politics.owner, _politics.countries.size())
		for id in land.size():
			var hexes: PackedInt32Array = land[id]
			_rows.append(Vector2i(hexes[0], hexes[-1]) / HexGrid.COLS if not hexes.is_empty() else Vector2i(0, -1))
	return _rows[side]


## Where all buildings, cities and installations stand.
func _standing_things() -> PackedVector2Array:
	var now := PackedInt32Array([facilities.size(), _politics.cities_version, _army.units.size()])
	if now != _standing_at:
		_standing_at = now
		_standing = _find_standing_things()
	return _standing


func _find_standing_things() -> PackedVector2Array:
	var out := PackedVector2Array()
	for f in facilities:
		out.append(f.position)
	for city in _politics.cities:
		out.append(city.position)
	for u in _army.units:
		if not u.mobile:
			out.append(u.position)
	return out


static func _crowded(p: Vector2, taken: PackedVector2Array) -> bool:
	for q in taken:
		if absf(q.x - p.x) < 22.0 and absf(q.y - p.y) < 22.0:
			return true
	return false


func _add(side: int, kind: String, h: int, done: bool) -> Facility:
	var f := Facility.new()
	f.kind = kind
	f.owner = side
	f.hex = h
	f.position = HexGrid.center(h)
	f.done = done
	var nearest := ""
	var best_d := INF
	for city in _politics.towns_of(side):
		if city.position.distance_to(f.position) < best_d:
			best_d = city.position.distance_to(f.position)
			nearest = city.name
	f.name = "%s near %s" % [kinds[kind].name, nearest]
	# A second one near the same town gets a number.
	var number := 1
	for other in buildings_of(side):
		if other.kind == kind and other.name.begins_with(f.name) and other.name.trim_suffix(" (%d)" % number) == f.name:
			number += 1
	if number > 1:
		f.name += " (%d)" % number
	var standing := _standing_things()  # (up to date, without this one)
	facilities.append(f)
	standing.append(f.position)
	_standing = standing
	_standing_at[0] = facilities.size()
	if _by_side_count == facilities.size() - 1:
		_by_side_count += 1
		if not _by_side.has(side):
			_by_side[side] = [] as Array[Facility]
		(_by_side[side] as Array[Facility]).append(f)
	_by_hex[h] = f
	research.buildings_changed()
	return f


# ---------------------------------------------------------------- building

## Nothing stands on this hex yet: no building, fort or settlement.
func is_free(h: int) -> bool:
	return not _by_hex.has(h) and not _installation_hexes.has(h) and people.place_at(h) == null


## The building on this hex, or null.
func facility_at(h: int) -> Facility:
	return _by_hex.get(h)


## Can a country build this kind of building on this hex? (The prototype's elig.)
func can_build(kind: String, h: int, side: int) -> bool:
	if h < 0 or _politics.owner[h] != side or not is_free(h):
		return false
	var need: String = kinds[kind].need
	if need == "coast":
		for dir in 6:
			if _is_open_sea(HexGrid.neighbour(h, dir)):
				return true
		return false
	if need == "land":
		return _army.grid.land[MovementGrid.cell_at(HexGrid.center(h))] != 0
	# New units march off from there, so it needs firm land all around.
	if makes_troops(kind):
		var centre := HexGrid.center(h)
		if not _army.grid.land[MovementGrid.cell_at(centre)] or not _can_leave(h, side):
			return false
	if need == "city":
		var r: float = data.city_radius_km
		var p := HexGrid.center(h)
		for city in _politics.towns_of(side):
			if absf(city.position.x - p.x) < r and absf(city.position.y - p.y) < r \
					and city.position.distance_to(p) < r:
				return true
		return false
	return _world.hex_deposits[h] & NEED_BITS[need] != 0


## Can troops get away from here: is it on the capital's land, or on an island
## with a port of this country? (The player can build a port there first.)
func _can_leave(h: int, side: int) -> bool:
	var island := _politics.island_of(h)
	if island == _politics.island_of(_politics.countries[side].capital_hex):
		return true
	for port: Dictionary in _army.sea_lanes.ports:
		if SeaLanes.holder(port) == side and _politics.island_of(SeaLanes.hex_of(port)) == island:
			return true
	return false


## Sea that joins the ocean, so not a lake. Worked out once, when first asked.
func _is_open_sea(h: int) -> bool:
	if _open_sea.is_empty():
		# Spread out from the join of the map, which lies in the open ocean.
		_open_sea = MapTables.open_sea(_world.hex_land, HexGrid.hex_at(0.0, WorldMap.HEIGHT_KM / 2.0), HexGrid.SIZE)
	if h < 0 or _world.hex_land[h]:
		return false
	return _open_sea[h] == 1


## A computer country builds something near its capital, or else anywhere on
## its land, if it has the money and `keep` more. Returns true if it started.
## `near`: close to this place instead of the capital.
func build_somewhere(side: int, kind: String, keep := 0.0, near := Vector2.INF) -> bool:
	var capital := _politics.capital_of(side)
	var e := of(side)
	var cost := price_of(side, kind)
	if capital == null or capital.owner != side or e.treasury < cost + keep:
		return false
	var anchor := (capital.position if near == Vector2.INF else near) + Vector2(_rng.randf_range(-80, 80), _rng.randf_range(-80, 80))
	var f := _seed(side, kind, anchor, false)
	if f == null:
		f = _seed(side, kind, anchor, false, WorldMap.WIDTH_KM)
	if f == null:
		return false
	e.treasury -= cost
	return true


## The own hex nearest to a place where this kind can stand (-1 if none is
## within `reach` km).
func hex_near(side: int, kind: String, at: Vector2, reach := 40.0) -> int:
	var best := -1
	var best_d := reach
	for row in range(maxi(0, int((at.y - reach) / HexGrid.ROW_SPACING)), mini(HexGrid.ROWS - 1, int((at.y + reach) / HexGrid.ROW_SPACING) + 1) + 1):
		for col in range(int((at.x - reach) / HexGrid.WIDTH) - 1, int((at.x + reach) / HexGrid.WIDTH) + 2):
			var h := row * HexGrid.COLS + posmod(col, HexGrid.COLS)
			var d := Globe.distance(HexGrid.center(h), at)
			if d < best_d and can_build(kind, h, side):
				best_d = d
				best = h
	return best


## What a building costs a country, in $M. An air-defence site also needs its
## guns or missiles: the newest it knows.
func price_of(side: int, kind: String) -> float:
	if _army.cheats.has("free", side):
		return 0.0
	var price := float(kinds[kind].cost)
	var model := production.newest(side, kinds[kind].becomes) if kinds[kind].has("becomes") else ""
	if model != "":
		price += float(_army.types.kinds[model].cost)
	return price


## How far a fort or air-defence site would fire, in km (0 for other buildings).
func reach_of(kind: String, side: int) -> float:
	if not kinds.has(kind) or not kinds[kind].has("becomes"):
		return 0.0
	var model := production.newest(side, kinds[kind].becomes)
	var entry: Dictionary = _army.types.kinds.get(model if model != "" else kind, {})
	for reach: String in ["range_air_km", "strike_km", "radar_km"]:
		if entry.has(reach):
			return entry[reach]
	return entry.get("range_km", 0.0)


## A fort or air-defence site is finished: a unit takes the place of the building.
func _stand_up(f: Facility) -> Unit:
	var line: String = kinds[f.kind].becomes
	var model := production.newest(f.owner, line)
	if model == "":
		# Forts have only one model. (Others fall back on the first of their line.)
		model = line if _army.types.kinds.has(line) else production.oldest(line)
	_standing_things()
	buildings_of(f.owner).erase(f)  # (these two lists stay right without making them again)
	facilities.erase(f)
	_by_side_count = facilities.size()
	_by_hex.erase(f.hex)
	_installation_hexes[f.hex] = true
	var u := _army.add_fixed(model, f.owner, f.name, f.position)
	_standing_at = PackedInt32Array([facilities.size(), _politics.cities_version, _army.units.size()])
	personnel.call_up(f.owner, production.men_of(model))
	installation_ready.emit(f, u)
	return u


## A finished fort or air-defence site near a place, for free (see Starts).
func place_installation(side: int, kind: String, at: Vector2) -> Unit:
	var h := hex_near(side, kind, at)
	return _stand_up(_add(side, kind, h, true)) if h >= 0 else null


## A fort or site is gone: something else can be built there.
func _on_unit_removed(u: Unit) -> void:
	if not u.mobile:
		_installation_hexes.erase(HexGrid.hex_at(u.position.x, u.position.y))


## Every hex where the country could build this kind now (for placing).
func buildable_hexes(kind: String, side: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for h in _politics.hexes_of(side):
		if can_build(kind, h, side):
			out.append(h)
	return out


## Start building. Returns "" if started, otherwise the reason it was not.
func build(side: int, kind: String, h: int) -> String:
	var k: Dictionary = kinds[kind]
	if not unlocked(side, kind):
		return "%s needs research first." % k.name
	if not can_build(kind, h, side):
		return "You can only build on a green hex."
	var e := of(side)
	var price := price_of(side, kind)
	if e.treasury < price:
		return "Not enough money for a %s (%s)." % [String(k.name).to_lower(), CountryEconomy.money(price)]
	e.treasury -= price
	var f := _add(side, kind, h, false)
	if _army.cheats.has("quick", side):
		_complete(f)
	elif side == _army.player:
		message.emit("Construction started: %s, %d days." % [f.name, k.days], "good")
	return ""


## A building is finished.
func _complete(f: Facility) -> void:
	f.done = true
	research.buildings_changed()
	if f.owner == _army.player:
		message.emit("%s finished building." % f.name, "good")
	if kinds[f.kind].has("becomes"):
		_stand_up(f)
	elif f.kind == "port":
		_army.open_port(f)


## Everything a country is building is finished now (sandbox mode;
## the rule "quick" must be on).
func finish_now(side: int) -> void:
	for f: Facility in facilities.duplicate():
		if f.owner == side and not f.done:
			_complete(f)
		if f.owner == side:
			production.finish_now(f)
	for u in _army.of_side(side):
		if u.refit_to != "":
			u.refit_days = 0.0


## Numbers of a country that sandbox mode holds at a value (see Cheats).
func hold_numbers(side: int) -> void:
	var e := of(side)
	var cheats := _army.cheats
	e.approval = cheats.hold_or(side, "approval", e.approval)
	e.unemployment = cheats.hold_or(side, "unemployment", e.unemployment)
	work_out_budget(side)


## Does a country know how to build this kind? (Some wait for a later step of
## the game: 'needs_research' in the data file.)
func unlocked(side: int, kind: String) -> bool:
	return not kinds[kind].get("needs_research", false) and research.can_make(side, "building", kind)


## What a kind of building is for: "Makes 22 food a day, uses 1 coal". With
## `side`, what it makes with that country's technology.
func purpose_text(kind: String, side := 0) -> String:
	var k: Dictionary = kinds[kind]
	match k.get("trains", ""):
		"land":
			return "Builds ground units"
		"missile":
			return "Builds launchers for ballistic and cruise missiles"
		"air":
			return "Builds aircraft and is home to %d units of them" % k.room
		"sea":
			return "Builds warships"
	match kind:
		"lab":
			return "Works on one technology at a time"
		"port":
			return "Troops can board ships here for any other port of yours, also from an island without a town. Brings in supplies too"
		"fort":
			var fort: Dictionary = _army.types.kinds.fort
			return "Fires at enemy troops within %d km, shelters your troops near it, and supplies them" % fort.range_km
		"aa_site":
			var model := production.newest(side, "airdef")
			var entry: Dictionary = _army.types.kinds[model if model != "" else "aa_gun"]
			return "Fires at enemy aircraft within %d km (%s)%s" % [entry.range_air_km, _model_text(side, model),
					", and at missiles" if entry.has("stops_cruise") else ""]
		"radar_site":
			var model := production.newest(side, "radar")
			var entry: Dictionary = _army.types.kinds[model if model != "" else production.oldest("radar")]
			return "Sees aircraft and missiles within %d km (%s). Fighters rise earlier, and air defence hits missiles more often" % [
					entry.radar_km, _model_text(side, model)]
		"missile_site":
			var model := production.newest(side, "missile")
			var entry: Dictionary = _army.types.kinds[model if model != "" else production.oldest("missile")]
			return "Fires missiles at enemy buildings and troops within %d km, on your order (%s)" % [entry.strike_km, _model_text(side, model)]
	var out: Dictionary = k.out
	if side > 0:
		out = out.duplicate()
		for c: String in out:
			out[c] = snappedf(float(out[c]) * research.makes_more(side, kind), 0.1)
	var text := "Makes %s a day" % goods_text(out)
	return text if k["in"].is_empty() else text + ", uses " + goods_text(k["in"])


func _model_text(side: int, model: String) -> String:
	return _army.types.equipment(model, _politics.countries[side].bloc).get("name", "") if model != "" and side > 0 else "after research"


## Goods as text: "3 timber, 1.5 rubber".
func goods_text(goods: Dictionary) -> String:
	var parts := PackedStringArray()
	for c: String in goods:
		var amount: float = goods[c]
		parts.append("%s %s" % [str(amount) if amount != roundf(amount) else str(int(amount)),
				String(names[c]).to_lower()])
	return ", ".join(parts)


## Buy (amount > 0) or sell (amount < 0) goods on the world market at once.
## Returns "" if done, otherwise why not.
func trade(side: int, commodity: String, amount: float) -> String:
	var e := of(side)
	if untradeable.has(commodity):
		return "%s cannot be bought or sold abroad." % names[commodity]
	if _army.open_to_trade(side) <= 0.0:
		return "The enemy holds the waters off all our ports: nothing can be shipped."
	var price: float = prices[commodity]
	if amount > 0.0:
		var cost: float = amount * price * 1.04 * (1.0 + e.taxes.get("tariff", 0.0))
		if e.treasury < cost:
			return "Not enough money."
		e.treasury -= cost
		e.stock[commodity] += amount
		message.emit("Bought %d %s for %s." % [amount, String(names[commodity]).to_lower(), CountryEconomy.money(cost)], "")
	else:
		var q := -amount
		if e.stock[commodity] < q:
			return "Not enough %s in store." % String(names[commodity]).to_lower()
		e.stock[commodity] -= q
		var gain := q * price * 0.92
		e.treasury += gain
		message.emit("Sold %d %s for %s." % [q, String(names[commodity]).to_lower(), CountryEconomy.money(gain)], "")
	return ""


## Explain where a kind may be built, for the build list.
func need_text(kind: String) -> String:
	var need: String = kinds[kind].need
	var text: String = NEED_TEXT[need]
	return text % int(data.city_radius_km) if need == "city" else text


# ---------------------------------------------------------------- the hour

func _tick(side: int) -> void:
	var per_day := ticks_a_day(side)
	var hours := 24.0 / per_day
	var e := of(side)
	var tx := e.taxes
	var sp := e.spending
	var st := e.stock
	var own := buildings_of(side)
	# 1. Construction.
	for f in own:
		if not f.done:
			f.progress += (1.0 + (sp.infra - 0.03) * 5.0) * (1.0 + research.bonus(side, "build")) / per_day
			if f.progress >= float(kinds[f.kind].days) or _army.cheats.has("quick", side):
				_complete(f)
	# Production, lowest tier first.
	var efficiency: float = (0.7 + 0.3 * e.approval / 100.0) * (1.0 + (sp.infra - 0.03) * 3.0) \
			* (1.0 - maxf(0.0, tx.corp - 0.2) * 0.8) * e.staffing * skill_factor(side)
	var produced := {}
	var used := {}
	var wanted := {}  # what the buildings would use if it were there
	for k in commodities:
		produced[k] = 0.0
		used[k] = 0.0
		wanted[k] = 0.0
	var tiers: Array[Array] = [[], [], [], [], []]
	for f in own:
		if f.done and int(kinds[f.kind].tier) < 5:
			tiers[int(kinds[f.kind].tier)].append(f)
	for tier in 5:
		for f: Facility in tiers[tier]:
			var k: Dictionary = kinds[f.kind]
			var r: float = efficiency * f.strength / 100.0
			for c: String in k["in"]:
				wanted[c] += k["in"][c] * efficiency
				var need: float = k["in"][c] * r / per_day
				if need > 0.0 and st[c] < need:
					r *= st[c] / need
			f.rate = r
			for c: String in k["in"]:
				st[c] -= k["in"][c] * r / per_day
				used[c] += k["in"][c] * r
			var more := r * research.makes_more(side, f.kind)  # technology: more from the same
			for c: String in k.out:
				st[c] += k.out[c] * more / per_day
				produced[c] += k.out[c] * more
	# 2. What the people and the army use.
	e.population = people.total(side)
	var army_units := _army.sync().count_units(side)
	var demand := {}
	for c: String in data.demand_per_million:
		demand[c] = demand.get(c, 0.0) + e.population * demand_of_million(side, c)
	for c: String in data.demand_per_unit:
		demand[c] = demand.get(c, 0.0) + army_units * data.demand_per_unit[c]
	for c: String in e.army_drew:
		used[c] += e.army_drew[c] * per_day  # ammunition and fuel, already taken (see Supply)
	e.army_drew = {}
	e.shortage = {}
	for c: String in demand:
		var need: float = demand[c] / per_day
		var take := minf(st[c], need)
		st[c] -= take
		used[c] += demand[c]
		e.shortage[c] = 1.0 - take / need if need > 0.0 else 0.0
	# 3. World trade.
	var traded := 0.0
	var bought := 0.0
	if e.auto_trade:
		# Merchants cannot pass where an enemy holds the water off the ports.
		var open := _army.open_to_trade(side)
		e.trade_open = open
		for c in commodities:
			var use := maxf(used[c], wanted[c])
			if untradeable.has(c) or (use <= 0.0 and produced[c] <= 0.0 and st[c] < 1.0):
				continue  # cannot be traded, or nothing to do with this one
			var target := maxf(use * 5.0, 40.0)
			if st[c] > target * 3.0:
				var q := minf((st[c] - target * 3.0) * 0.02, 3.0) * hours * open
				st[c] -= q
				traded += q * prices[c] * 0.92
			elif st[c] < target and use > 0.0:
				var q := minf((target - st[c]) * 0.08, 6.0) * hours * open
				st[c] += q
				var value: float = q * prices[c] * 1.04
				traded -= value * (1.0 + tx.tariff)
				bought += value
	e.trade_today += traded
	e.imports_today += bought
	e.produced = produced
	e.used = used
	# 4. Money.
	work_out_budget(side)
	e.treasury += e.net / per_day
	# 5. People.
	e.under_arms = people.under_arms(side)
	var workforce := maxf(0.01, e.population * Population.CAN_WORK - e.under_arms - e.wounded / 1.0e6)
	e.workforce = workforce
	e.industry_jobs = 0.0
	for f in own:
		e.industry_jobs += float(kinds[f.kind].jobs) * (1.0 if f.done else 0.5) / 1000.0
	# Only some people can leave their fields and crafts for a mine or factory;
	# more where many live in towns.
	var industry: Dictionary = people.data.industry
	e.industry_workers = workforce * (float(industry.base)
			+ float(industry.urban) * people.in_places(side, people.data.town) / maxf(e.population, 0.01))
	e.staffing = minf(1.0, e.industry_workers / maxf(e.industry_jobs, 0.001))
	e.unemployment = _army.cheats.hold_or(side, "unemployment", clampf((workforce * 0.1 - e.industry_jobs) / workforce, 0.0, 0.6))
	# Schooling works slowly: a generation, not a year.
	e.skill += (skill_target(side) - e.skill) * 0.08 / 365.0 / per_day
	e.approval = _army.cheats.hold_or(side, "approval", e.approval + (approval_target(side) - e.approval) * (0.05 if hours == 1.0 else 1.0 - pow(0.95, hours)))


## The daily budget with today's taxes and spending. Runs every hour, and at
## once when the player changes a rate (so the numbers move while paused).
func work_out_budget(side: int) -> void:
	var e := of(side)
	var tx := e.taxes
	e.gdp = e.population * 9.0 * _politics.countries[side].wealth
	for c in commodities:
		e.gdp += e.produced[c] * prices[c]
	e.gdp = _army.cheats.hold_or(side, "gdp", e.gdp * _army.cheats.hold_or(side, "gdp_times", 1.0))
	var consumer_value: float = e.used.get("cons", 0.0) * prices.get("cons", 0.0)
	var collected := 1.0 + research.bonus(side, "income")  # a better administration
	e.revenue = {"inc": e.gdp * 0.6 * tx.inc * collected, "corp": e.gdp * 0.3 * tx.corp * collected,
			"sales": (consumer_value + e.gdp * 0.25) * tx.sales * collected, "tariff": e.imports * tx.tariff}
	var upkeep := 0.0
	for f in buildings_of(side):
		upkeep += float(kinds[f.kind].upkeep) * (1.0 if f.done else 0.3)
	if _upkeeps.is_empty():
		for kind: String in _army.types.kinds:
			_upkeeps[kind] = production.upkeep_of(kind)
	# Units on a higher alert level cost more.
	var alert := _politics.countries[side].alert
	var military := _army.sync().army_upkeep(side, _upkeeps, alert_upkeep(alert.land), alert_upkeep(alert.air), alert_upkeep(alert.sea))
	if governments != null:
		military *= 1.0 + governments.bonus(side, "upkeep")
	if _army.cheats.has("free", side):
		upkeep = 0.0
		military = 0.0
	e.costs = {"facilities": upkeep, "military": military, "reserve": personnel.cost(side),
			"interest": -e.treasury * 0.06 / 365.0 if e.treasury < 0.0 else 0.0,
			"foreign": affairs.cost(side) if affairs != null else 0.0}
	for s: Dictionary in data.spending:
		e.costs[s.id] = e.gdp * e.spending[s.id] if s.id != "rnd" else research.spending(side)
	e.revenue_total = 0.0
	for v: float in e.revenue.values():
		e.revenue_total += v
	e.net = e.revenue_total
	for v: float in e.costs.values():
		e.net -= v


## How many times its normal upkeep a unit costs on an alert level (the list in
## the data file starts with None, which is level -1).
func alert_upkeep(level: Alerts.Level) -> float:
	return float(data.alert_upkeep[level - Alerts.Level.NONE])


## Change a tax rate or a spending level (`id` as in the data file, `rate` as
## a fraction: 0.14 = 14%), kept between the lowest and highest allowed.
func set_rate(side: int, id: String, rate: float) -> void:
	var e := of(side)
	for t: Dictionary in data.taxes:
		if t.id == id:
			e.taxes[id] = clampf(rate, t.min / 100.0, t.max / 100.0)
	for s: Dictionary in data.spending:
		if s.id == id:
			e.spending[id] = clampf(rate, s.min / 100.0, s.max / 100.0)
	work_out_budget(side)


## What pushes a country's approval up or down: Array of [reason, points].
## The numbers are the prototype's, measured against 1900 spending levels.
func approval_factors(side: int) -> Array:
	var e := of(side)
	var tx := e.taxes
	var sp := e.spending
	var pc := func(v: float) -> float: return v * 100.0
	return [
		["Income tax above 20%", -maxf(0.0, pc.call(tx.inc) - 20.0)],
		["Corporate tax above 20%", -maxf(0.0, pc.call(tx.corp) - 20.0) * 0.3],
		["Sales tax above 8%", -maxf(0.0, pc.call(tx.sales) - 8.0) * 0.8],
		["Import tariffs", -pc.call(tx.tariff) * 0.15],
		["Health care", (pc.call(sp.health) - _usual.health) * 1.6],
		["Education", (pc.call(sp.edu) - _usual.edu) * 0.6],
		["Social assistance", (pc.call(sp.welfare) - _usual.welfare) * 1.2],
		["Environment", (pc.call(sp.env) - _usual.env) * 0.8],
		["Culture", (pc.call(sp.culture) - _usual.culture) * 1.5],
		["Unemployment (softened by social assistance)",
				-e.unemployment * 120.0 * (1.0 - minf(0.6, sp.welfare * 6.0))],
		["Shortage of food", -e.shortage_of("agri") * 30.0],
		["Shortage of consumer goods", -e.shortage_of("cons") * 10.0],
		["Shortage of electricity", -e.shortage_of("elec") * 12.0],
		["Shortage of coal", -e.shortage_of("coal") * 12.0],
		["Progress (technology)", of(side).bonuses.get("approval", 0.0)],
		["Government and leader", governments.bonus(side, "approval") if governments != null else 0.0],
		["The promise of the last election", governments.promise_points(side) if governments != null else 0.0],
		["Long military service", -maxf(0.0, e.service - float(people.data.reserve.popular_up_to)) * 150.0],
		["War weariness", -_politics.countries[side].weariness],
	]


## What a country of 1900 spends on something, in % of GDP (see approval_factors).
func usual_rate(id: String) -> float:
	return float(_usual.get(id, 0.0))


## Where approval is heading with today's policies and conditions.
func approval_target(side: int) -> float:
	var target := APPROVAL_BASE
	for factor: Array in approval_factors(side):
		target += factor[1]
	# Law enforcement limits how far approval can fall.
	return clampf(target, minf(45.0, 10.0 + of(side).spending.police * 400.0), 100.0)


## How skilled the workers become in the long run with today's education
## spending, 0 to 100. (The 1.5% of GDP of 1900 gives 40.)
func skill_target(side: int) -> float:
	return clampf(16.0 + of(side).spending.edu * 1600.0, 5.0, 98.0)


## Skilled workers make more: 1.0 at the 1900 level of 40.
func skill_factor(side: int) -> float:
	return 1.0 + (of(side).skill - 40.0) * 0.006


func _daily() -> void:
	var together := _politics.country_list()  # (on the Earth each has its own moment in the day)
	if MapPlan.is_earth():
		together = []
	for c in together:
		production.day_passed(c.id, hour / 24)
	research.look_at_world()
	for c in together:
		research.day_passed(c.id, hour / 24)
	for c in _politics.country_list():
		var e := of(c.id)
		e.trade = e.trade_today
		e.imports = e.imports_today
		e.trade_today = 0.0
		e.imports_today = 0.0
		e.day += 1
	for k in commodities:
		var base: float = base_prices[k]
		prices[k] = clampf(prices[k] * (1.0 + _rng.randf_range(-0.012, 0.012)) + (base - prices[k]) * 0.02,
				base * 0.5, base * 2.0)
	for c in together:
		_mend_shortage(c)


## What a computer country of the Earth decides once a day.
func _own_day(c: Country, day: int) -> void:
	production.day_passed(c.id, day)
	research.day_passed(c.id, day)
	_mend_shortage(c)


## Computer countries build for their worst shortage, every 6 days.
func _mend_shortage(c: Country) -> void:
	var e := of(c.id)
	if c.id == _army.player or c.surrendered or (e.day + c.id) % 6 != 0 or e.treasury < 800.0 or _army.cheats.has("still", c.id):
		return
	var worst := ""
	var worst_gap := 0.0
	for k in ["agri", "elec", "oil", "coal", "ore", "ind", "mil", "cons"]:
		var gap: float = e.used.get(k, 0.0) - e.produced.get(k, 0.0)
		if gap > worst_gap:
			worst_gap = gap
			worst = k
	var kind := producer_of(c.id, worst) if worst != "" else ""
	if kind != "":
		build_somewhere(c.id, kind)


# ---------------------------------------------------------------- war

func _on_hex_changed(h: int) -> void:
	_rows.clear()
	var f: Facility = _by_hex.get(h)
	if f != null:
		var was := f.owner
		f.owner = _politics.owner[h]
		buildings_changed()
		research.buildings_changed()
		production.captured(f, was)
		facility_captured.emit(f, was)
		if was == _army.player or f.owner == _army.player:
			message.emit("%s captured by %s." % [f.name, _politics.countries[f.owner].name],
					"good" if f.owner == _army.player else "bad")


func _on_territory_changed() -> void:
	_rows.clear()
	for f in facilities:
		if f.owner != _politics.owner[f.hex]:
			var was := f.owner
			f.owner = _politics.owner[f.hex]
			buildings_changed()
			research.buildings_changed()
			production.captured(f, was)
			facility_captured.emit(f, was)


## A country surrendered: its money (if any) and goods go to the winner.
func on_surrender(loser: int, winner: int) -> void:
	var a := of(loser)
	var b := of(winner)
	b.treasury += maxf(0.0, a.treasury)
	a.treasury = 0.0
	for k in commodities:
		b.stock[k] += a.stock[k]
		a.stock[k] = 0.0
