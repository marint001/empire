## Population: where the people live, how their numbers grow, and how villages
## become towns and cities.
##
## Every land hex has its own country people. On top of that there are places:
## the old cities, and settlements that spring up beside mines, factories,
## farms and harbours. A place grows towards the number of people its work can
## feed. Railways, harbours and rivers help. The newcomers come from the
## countryside around it, so nobody appears out of nothing: only births do that.
##
## With 5,000 people a place is a village, with 20,000 a town. A town is a real
## City on the map: it sees, supplies armies, allows factories around it, and
## can be captured. With 100,000 it is a city. If its work disappears it
## shrinks again.
##
## The numbers are in data/population.json. To keep this cheap, each hex is
## worked out once a month and each place every 10 days, spread over the hours.
class_name Population
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A village has become a town.
signal town_founded(city: City)

const DATA_PATH := "res://data/population.json"
## A building's workers live in the nearest place within this many km.
const CITY_REACH := 40.0
const PLACE_REACH := 35.0
## Newcomers to a place come from this far around it.
const HINTERLAND := 45.0
const CITY_HINTERLAND := 100.0
## People on the land in an average hex (the prototype's figure), and how many
## always stay.
const AVERAGE_PER_HEX := 1500.0
const LEAST_PER_HEX := 400.0
## The share of the people who can work (the rest are children and the old).
const CAN_WORK := 0.45
const HOURS_PER_MONTH := 720
const HOURS_BETWEEN_VISITS := 240
const TERRAIN_KEYS := UnitTypes.TERRAIN_KEYS


## A place where people live close together.
class Place:
	var name := ""
	var hex := -1
	var position := Vector2.ZERO
	## The town or city on the map, or null while it is only a village.
	var city: City = null
	## One of the cities the country started with.
	var old := false
	var harbour := false
	## Villagers; from town size on, city.population counts instead.
	var villagers := 0.0
	## The number of people its work and position can feed (new places only).
	var room := 0.0
	## Growth now, per year (0.02 = 2%).
	var growth := 0.0
	var facilities: Array[Facility] = []

	func people() -> float:
		return city.population * 1.0e6 if city != null else villagers


var data := {}
## Country people on every hex.
var countryside := PackedFloat32Array()
var places: Array[Place] = []

var _world: WorldMap
var _politics: PoliticalMap
var _army: Army
var _economy: Economy
var _rng := RandomNumberGenerator.new()
var _by_hex := {}  # hex -> Place
# Worked out again when needed: the places of each country, the names that are
# taken, and the places in each square of the map (their numbers in `places`).
var _by_side := {}
var _by_side_at := -1
var _names := {}
var _squares := {}
var _hexes := PackedInt32Array()  # hexes(), made again when a place is added
# On the Earth: names of real towns, by square: [name, position].
var _real_names := {}
const SQUARE_KM := 50.0
## A real town so near gives its name to a new settlement.
const HERE_KM := 45.0
var _home_of := {}  # Facility -> Place (or null)
# Country people of each country, and who we counted each hex for.
var _totals := PackedFloat64Array()
var _counted := PackedByteArray()
var _hours := 0
var _cursor := 0
# Soldiers killed since the month began, by country.
var _dead := {}
var _month_growth := PackedFloat64Array()


func setup(world: WorldMap, politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_world = world
	_politics = politics
	_army = army
	_economy = economy
	_rng.seed = MapNoise.SEED + 23
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	data = parsed
	_settle_countryside()
	for city in politics.cities:
		var p := Place.new()
		p.name = city.name
		p.hex = city.hex
		p.position = city.position
		p.city = city
		p.old = true
		_add(p)
	for port: Dictionary in army.sea_lanes.ports:
		# Harbours away from their town are places too.
		var at: Vector2 = port.at
		if Globe.distance(at, port.city.position) > 1.0:
			var spot := politics.land_hex_near(at)
			if not _by_hex.has(spot):
				_settle(spot, _rng.randf_range(5000.0, 9000.0)).harbour = true
		else:
			(_by_hex[port.city.hex] as Place).harbour = true
	_house_workers(true)
	for p in places:
		p.room = _room(p)
	_refresh_growth()
	politics.hex_changed.connect(_on_hex_changed)
	politics.territory_changed.connect(func() -> void:
			_by_side_at = -1
			_recount())


## Called by Economy once a game hour.
func hour_passed() -> void:
	_hours += 1
	# A part of the countryside, all of it once a month.
	var end := mini(HexGrid.COUNT, _cursor + ceili(HexGrid.COUNT / float(HOURS_PER_MONTH)))
	for h in range(_cursor, end):
		var side := _counted[h]
		if side > 0:
			var born := countryside[h] * _month_growth[side]
			countryside[h] += born
			_totals[side] += born
	_cursor = end
	if _cursor >= HexGrid.COUNT:
		_cursor = 0
		_refresh_growth()
	if _hours % 24 == 0:
		_house_workers(false)
	for i in range(_hours % HOURS_BETWEEN_VISITS, places.size(), HOURS_BETWEEN_VISITS):
		_visit(places[i], HOURS_BETWEEN_VISITS / 24.0)


# ---------------------------------------------------------------- a later start

## So many times as many people in the countryside and in the old cities (a
## game that starts later than 1900: see Starts).
func grow_to(land: float, cities: float) -> void:
	var factors := PackedFloat64Array()
	factors.resize(_politics.countries.size())
	factors.fill(land)
	countryside = MapTables.times(countryside, _politics.owner, factors)
	for p in places:
		if p.old:
			p.city.population *= cities
	_recount()


## The same for one country, everywhere on its land (sandbox mode).
func grow_country(side: int, times: float) -> void:
	for h in _politics.hexes_of(side):
		countryside[h] *= times
	for p in places_of(side):
		var before := p.people()
		if p.city != null:
			p.city.population *= times
		else:
			p.villagers *= times
		_check_size(p, before, p.people())
	_recount()


## Every new place has the people that its work can feed: many villages have
## become towns by then.
func fill_places() -> void:
	_house_workers(true)
	for p in places:
		p.room = _room(p)
		if p.old:
			continue
		var before := p.people()
		if p.city != null:
			p.city.population = p.room / 1.0e6
		else:
			p.villagers = p.room
		_check_size(p, before, p.room)
	_refresh_growth()


# ---------------------------------------------------------------- questions

## The place on this hex, or null.
func place_at(h: int) -> Place:
	return _by_hex.get(h)


## A town that was founded as a capital (see NewCountries).
func add_town(city: City) -> void:
	if _by_hex.has(city.hex):
		_by_hex[city.hex].city = city
		_by_hex[city.hex].old = true
		city.population = maxf(city.population, _by_hex[city.hex].villagers / 1.0e6)
		return
	var p := Place.new()
	p.name = city.name
	p.hex = city.hex
	p.position = city.position
	p.city = city
	p.old = true
	_add(p)
	p.room = _room(p)


## The place that belongs to a town or city.
func place_of(city: City) -> Place:
	return _by_hex.get(city.hex)


## The places of a country, in the order of `places`. (Do not change the list.)
func places_of(side: int) -> Array[Place]:
	if _by_side_at != places.size():
		_by_side_at = places.size()
		_by_side = {}
		for p in places:
			var holder := _politics.owner[p.hex]
			if not _by_side.has(holder):
				_by_side[holder] = [] as Array[Place]
			(_by_side[holder] as Array[Place]).append(p)
	if _by_side.has(side):
		return _by_side[side]
	var none: Array[Place] = []
	return none


## The hexes with a place on them.
func hexes() -> PackedInt32Array:
	if _hexes.size() != _by_hex.size():
		_hexes = PackedInt32Array(_by_hex.keys())
	return _hexes


## After loading a game: what follows from the places.
func forget_worked_out() -> void:
	_by_side_at = -1
	_names = {}
	_squares = {}
	_hexes = PackedInt32Array()


## All people of a country, in millions.
func total(side: int) -> float:
	return _totals[side] / 1.0e6 + in_places(side, 0.0)


## Millions of people living in places with at least this many people.
func in_places(side: int, at_least: float) -> float:
	var sum := 0.0
	for p in places_of(side):
		if p.people() >= at_least:
			sum += p.people()
	return sum / 1.0e6


## Millions of soldiers in a country's units, and of men in training.
func under_arms(side: int) -> float:
	return _army.sync().men_under_arms(side) / 1.0e6 + _economy.production.men_in_training(side)


## Soldiers killed in battle: they are taken from the people on the land in
## the months that follow (see hour_passed).
func bury(side: int, men: float) -> void:
	_dead[side] = _dead.get(side, 0.0) + men


## Births minus deaths and emigration in a country, per year (0.009 = 0.9%).
func growth_rate(side: int) -> float:
	var e := _economy.of(side)
	var rate: float = data.growth_per_year + (e.spending.health - 0.01) * float(data.health_effect) \
			+ (e.approval - 50.0) / 50.0 * float(data.approval_effect) \
			- e.shortage_of("agri") * float(data.hunger_effect) \
			+ _economy.research.bonus(side, "growth")
	if _politics.is_at_war(side):
		rate -= 0.002
	return clampf(rate, -0.06, 0.04)


## "Capital", "City", "Town", "Village" or "Hamlet".
func size_name(p: Place) -> String:
	if p.city != null and p.city.is_capital:
		return "Capital city"
	var n := p.people()
	if n >= data.city:
		return "City"
	if p.city != null:
		return "Town"
	return "Village" if n >= data.village else "Hamlet"


## Years until a village becomes a town at the present pace, or INF.
func years_to_town(p: Place) -> float:
	if p.city != null:
		return 0.0
	if p.room <= data.town * 1.02:
		return INF
	return log((p.room - p.people()) / (p.room - data.town)) / float(data.settle_per_year)


## What a place lives on: "2 coal mines, railway, river".
func reasons(p: Place) -> String:
	var counts := {}
	for f in p.facilities:
		if f.owner == _politics.owner[p.hex]:
			var what := String(_economy.kinds[f.kind].name).to_lower()
			counts[what] = counts.get(what, 0) + 1
	var out := PackedStringArray()
	for what: String in counts:
		out.append(what if counts[what] == 1 else "%s ×%d" % [what, counts[what]])
	if has_railway(p):
		out.append("railway")
	if p.harbour:
		out.append("harbour")
	if _on_river(p.hex):
		out.append("river")
	return ", ".join(out) if not out.is_empty() else "farming"


func has_railway(p: Place) -> bool:
	return _rail_near(p.position)


## A number of people as text: "8,300", "124,000", "1.35 million".
static func text(people: float) -> String:
	if people >= 995000.0:
		return "%.2f million" % (people / 1.0e6)
	var n := roundi(people / 1000.0) * 1000 if people >= 20000.0 else roundi(people / 100.0) * 100
	return "%d,%03d" % [n / 1000, n % 1000] if n >= 1000 else str(n)


# ---------------------------------------------------------------- the countryside

## Spread each country's people over its land: many on plains and rivers and
## near the cities, few in the mountains.
func _settle_countryside() -> void:
	if MapPlan.is_earth():
		countryside = _politics.people_on_land
		_politics.people_on_land = PackedFloat32Array()
		_recount()
		return
	countryside.resize(HexGrid.COUNT)
	countryside.fill(0.0)
	var spread: Dictionary = data.countryside
	for h in HexGrid.COUNT:
		if _politics.owner[h] == 0:
			continue
		var at := HexGrid.center(h)
		var weight: float = spread.get(TERRAIN_KEYS[_world.terrain_at(at.x, at.y)], 1.0)
		if _world.hex_has_river(h):
			weight *= data.river
		countryside[h] = weight
	for city in _politics.cities:
		for h in _hexes_around(city.position, 80.0):
			countryside[h] *= 1.0 + 0.8 * (1.0 - Globe.distance(HexGrid.center(h), city.position) / 80.0)
	_recount()
	var scales := PackedFloat64Array([0.0])
	for c in _politics.country_list():
		scales.append(c.land * AVERAGE_PER_HEX / maxf(_totals[c.id], 1.0))
	countryside = MapTables.times(countryside, _counted, scales)
	_recount()


func _recount() -> void:
	_counted = _politics.owner.duplicate()
	_totals = MapTables.add_up(_counted, countryside, _politics.countries.size())


func _on_hex_changed(h: int) -> void:
	if _by_hex.has(h):
		_by_side_at = -1
	_totals[_counted[h]] -= countryside[h]
	_counted[h] = _politics.owner[h]
	_totals[_counted[h]] += countryside[h]


func _refresh_growth() -> void:
	_month_growth.resize(_politics.countries.size())
	for c in _politics.country_list():
		_month_growth[c.id] = growth_rate(c.id) * HOURS_PER_MONTH / 24.0 / 365.0 \
				- minf(_dead.get(c.id, 0.0) / maxf(_totals[c.id], 1.0), 0.5)
	_dead.clear()


## Every hex whose middle is within `km` of a point.
static func _hexes_around(p: Vector2, km: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var r0 := maxi(0, floori((p.y - km) / HexGrid.ROW_SPACING) - 1)
	var r1 := mini(HexGrid.ROWS - 1, ceili((p.y + km) / HexGrid.ROW_SPACING) + 1)
	for row in range(r0, r1 + 1):
		for col in range(floori((p.x - km) / HexGrid.WIDTH) - 1, ceili((p.x + km) / HexGrid.WIDTH) + 1):
			var h := row * HexGrid.COLS + posmod(col, HexGrid.COLS)
			if Globe.distance_squared(HexGrid.center(h), p) <= km * km:
				out.append(h)
	return out


## Take up to `wanted` people off the land around a place. Returns how many
## came: at most a twentieth of those who can be spared at a time.
func _gather(p: Place, km: float, wanted: float) -> float:
	if wanted <= 0.0:
		return 0.0
	var side := _politics.owner[p.hex]
	var around := PackedInt32Array()
	var spare := 0.0
	for h in _hexes_around(p.position, km):
		if _counted[h] == side and countryside[h] > LEAST_PER_HEX:
			around.append(h)
			spare += countryside[h] - LEAST_PER_HEX
	if spare <= 0.0:
		return 0.0
	var share := minf(wanted / spare, 0.05)
	for h in around:
		countryside[h] -= (countryside[h] - LEAST_PER_HEX) * share
	_totals[side] -= spare * share
	return spare * share


## People leave a place for the land around it.
func _scatter(p: Place, leaving: float) -> void:
	var side := _politics.owner[p.hex]
	var around := PackedInt32Array()
	for h in _hexes_around(p.position, HINTERLAND):
		if _counted[h] == side:
			around.append(h)
	for h in around:
		countryside[h] += leaving / around.size()
	_totals[side] += leaving if not around.is_empty() else 0.0


# ---------------------------------------------------------------- places

func _add(p: Place) -> void:
	var squares := _in_squares()
	var square := _square_of(p.position)
	if not squares.has(square):
		squares[square] = PackedInt32Array()
	squares[square].append(places.size())
	_taken_names()[p.name] = true
	places.append(p)
	_by_hex[p.hex] = p


static func _squares_around() -> int:
	return maxi(3, floori(WorldMap.WIDTH_KM / SQUARE_KM))


static func _square_of(at: Vector2) -> int:
	var km := WorldMap.WIDTH_KM / _squares_around()
	return floori(at.y / km) * _squares_around() + posmod(floori(at.x / km), _squares_around())


# The numbers of the places in each square.
func _in_squares() -> Dictionary:
	if _squares.is_empty():
		for i in places.size():
			var square := _square_of(places[i].position)
			if not _squares.has(square):
				_squares[square] = PackedInt32Array()
			_squares[square].append(i)
	return _squares


func _taken_names() -> Dictionary:
	if _names.is_empty():
		for p in places:
			_names[p.name] = true
	return _names


## A new settlement, with people from around it.
func _settle(h: int, people: float) -> Place:
	var p := Place.new()
	p.hex = h
	p.position = HexGrid.center(h)
	p.name = _real_name_near(p.position, _politics.owner[h]) if MapPlan.is_earth() else ""
	if p.name == "":
		p.name = _new_name(_politics.owner[h])
	p.villagers = _gather(p, HINTERLAND, people)
	_add(p)
	return p


func _new_name(side: int) -> String:
	var country := _politics.countries[side]
	var taken := _taken_names()
	var names: Array = data.names.get(country.name, [])
	for before: String in ["", "New ", "Upper ", "Lower "]:
		for name: String in names + (Array(country.town_names) if before != "" else []):
			if not taken.has(before + name):
				return before + name
	return "%s %d" % [country.name, places.size()]


## On the Earth: the name of a real town of this country that is right here and not
## taken yet; or else a name after the nearest one, such as "East Tula" ("" if there
## is none within some 300 km).
func _real_name_near(at: Vector2, side: int) -> String:
	if _real_names.is_empty():
		for each: Array in JSON.parse_string(FileAccess.get_file_as_string(Nations.FOLDER + "places.json")):
			var here := Earth.place(each[1], each[2])
			var square := _square_of(here)
			if not _real_names.has(square):
				_real_names[square] = []
			_real_names[square].append([each[0], here])
	var taken := _taken_names()
	var wide := _squares_around()
	var middle := _square_of(at)
	var best := ""
	var best_d := HERE_KM * HERE_KM
	var near := []  # the nearest town, taken or not
	var near_d := INF
	for ring in 7:
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				for each: Array in _real_names.get((middle / wide + y) * wide + posmod(middle % wide + x, wide), []):
					var d := Globe.distance_squared(each[1], at)
					if (d < best_d or d < near_d) and _politics.owner_of(HexGrid.hex_at(each[1].x, each[1].y)) == side:
						if d < best_d and not taken.has(each[0]):
							best_d = d
							best = each[0]
						if d < near_d:
							near_d = d
							near = each
		if best != "" or (near != [] and (ring + 1) * SQUARE_KM > HERE_KM):
			break
	if best != "" or near == []:
		return best
	# Which way it lies from that town: "East Tula", "New Tula", "New East Tula"...
	var way: String = ["East ", "South ", "West ", "North "][posmod(roundi(Globe.delta(near[1], at).angle() / (PI / 2.0)), 4)]
	for title: String in [way, "New ", "Upper ", "Lower ", "Great ", "Little ", "New " + way, "Upper " + way, "Lower " + way]:
		if not taken.has(title + near[0]):
			return title + near[0]
	return ""


## Find a home for the workers of buildings that have none yet: the nearest
## place, or a new settlement beside the building.
func _house_workers(at_start: bool) -> void:
	for f in _economy.facilities:
		if _home_of.has(f):
			continue
		var island := _politics.island_of(f.hex)
		var home: Place = null
		var best := INF
		var squares := _in_squares()
		var middle := _square_of(f.position)
		var wide := _squares_around()
		var first := places.size()
		for i in 9:  # (a square is wider than anybody walks to work)
			for number: int in squares.get((middle / wide + i / 3 - 1) * wide + posmod(middle % wide + i % 3 - 1, wide), PackedInt32Array()):
				var p := places[number]
				var d := Globe.distance(p.position, f.position)
				if (d < best or (d == best and number < first)) and d < (CITY_REACH if p.city != null else PLACE_REACH) \
						and _politics.owner[p.hex] == f.owner and _politics.island_of(p.hex) == island:
					best = d
					home = p
					first = number
		if home == null:
			var spot := _spot_beside(f)
			if spot >= 0:
				home = _settle(spot, _rng.randf_range(2500.0, 9000.0) if at_start else 1500.0)
		_home_of[f] = home
		if home != null:
			home.facilities.append(f)
			home.room = _room(home)


## The best free hex near a building for its workers to live: flat, near it,
## by a river or railway if there is one.
func _spot_beside(f: Facility) -> int:
	var best := -1
	var best_score := -INF
	for h in _hexes_around(f.position, 28.0):
		if h == f.hex or _politics.owner[h] != f.owner or not _economy.is_free(h):
			continue
		var at := HexGrid.center(h)
		# About 20 km off, so that both can be seen on the map.
		var score := -absf(Globe.distance(at, f.position) - 20.0) / 10.0
		match _world.terrain_at(at.x, at.y):
			WorldMap.Terrain.MOUNTAINS, WorldMap.Terrain.PEAKS:
				score -= 6.0
			WorldMap.Terrain.HILLS:
				score -= 1.0
		if _on_river(h):
			score += 1.5
		if _rail_near(at):
			score += 1.0
		if score > best_score:
			best_score = score
			best = h
	return best


func _on_river(h: int) -> bool:
	return _world.hex_has_river(h)


func _rail_near(at: Vector2) -> bool:
	var cell := MovementGrid.cell_at(at)
	return cell >= 0 and _army.roads.has_rail(cell)


## How many people the work around a place can feed.
func _room(p: Place) -> float:
	var side := _politics.owner[p.hex]
	var people := 1500.0
	for f in p.facilities:
		if f.owner != side:
			continue
		var k: Dictionary = _economy.kinds[f.kind]
		var in_fields: bool = f.kind in ["farm", "rubber", "lumber"]
		people += float(k.jobs) * 1000.0 * float(data.people_per_field_job if in_fields else data.people_per_job) \
				* (maxf(0.5, f.rate) if f.done else 0.4)
	if _on_river(p.hex):
		people += data.on_river
	if p.harbour:
		people += data.harbour
	if has_railway(p):
		people = people * 1.25 + float(data.railway)
	# A town has shops, schools and offices that feed people too.
	return people * (1.3 if p.city != null else 1.0)


## Every 10 days: births, deaths, and people moving in or out.
func _visit(p: Place, days: float) -> void:
	var side := _politics.owner[p.hex]
	if side == 0:
		return
	var years := days / 365.0
	var before := maxf(p.people(), 100.0)
	var people := before * (1.0 + growth_rate(side) * years)
	if p.old:
		# The big old cities always draw people, more so when there is work.
		var jobs := 0.0
		for f in p.facilities:
			if f.owner == side and f.done:
				jobs += float(_economy.kinds[f.kind].jobs) * 1000.0
		var pull := 0.003 + 0.02 * clampf(jobs * 2.0 / before, 0.0, 1.0)
		pull *= 1.0 - clampf(_economy.of(side).unemployment * 8.0, 0.0, 1.0)
		people += _gather(p, CITY_HINTERLAND, before * pull * years)
	else:
		p.room = _room(p)
		var gap := p.room - people
		if gap > 0.0:
			people += _gather(p, HINTERLAND, gap * (1.0 - exp(-float(data.settle_per_year) * years)))
		else:
			var leaving := -gap * 0.15 * years
			people -= leaving
			_scatter(p, leaving)
	p.growth = (people / before - 1.0) / years
	if p.city != null:
		p.city.population = people / 1.0e6
	else:
		p.villagers = people
	_check_size(p, before, people)


## Has a village become a town, a town a city, or a town a village again?
func _check_size(p: Place, before: float, people: float) -> void:
	var ours := _politics.owner[p.hex] == _army.player
	if p.city == null and people >= data.town:
		var city := City.new()
		city.name = p.name
		city.hex = p.hex
		city.position = p.position
		city.owner = _politics.owner[p.hex]
		city.population = people / 1.0e6
		city.founded = true
		p.city = city
		_politics.add_city(city)
		if ours:
			message.emit("%s has grown into a town of %s people." % [p.name, text(people)], "good")
		town_founded.emit(city)
	elif p.city != null and not p.old and people < data.town_lost:
		p.villagers = people
		_politics.remove_city(p.city)
		p.city = null
		if ours:
			message.emit("%s has shrunk to a village: too little work there." % p.name, "warn")
	elif not p.old and before < data.city and people >= data.city and ours:
		message.emit("%s is now a city of %s people." % [p.name, text(people)], "good")
