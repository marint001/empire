## PoliticalMap: the countries, who owns each hex, and the cities.
##
## How the land is divided at the start:
## - The main continent: for every country we work out how far each hex is
##   from its capital "on foot": crossing hills, mountains and big rivers
##   counts as much further than open plains. Like the prototype, each
##   country also gets its own slow noise added (up to about 200 km either
##   way), so borders wander instead of running straight. Each hex goes to
##   the country it is "closest" to. Borders therefore tend to settle on
##   mountain crests and along rivers, like real borders.
## - Islands: each island goes to the country whose capital is nearest to
##   the island's middle. Island nations count as closer (as in the prototype).
##
## Ownership is stored as one number per hex: 0 = nobody (sea), 1 and up = a
## country's id.
##
## On the map of the Earth the countries, borders and towns are the real ones of
## the start date instead (see Nations).
class_name PoliticalMap
extends RefCounted

## Emitted when a hex changes hands (captured), so the map can redraw it.
signal hex_changed(hex: int)
## Many hexes changed at once (a surrender): redraw everything.
signal territory_changed
## A town was founded or given up.
signal cities_changed

## The owner of a hex is stored in one byte.
const MOST := 255
const DATA_PATH := "res://data/countries.json"
## A piece of land of an empire gets a name of its own if it has so many hexes.
const LABEL_HEXES := 250
## Towns are at least this far apart (prototype value).
const MIN_TOWN_SPACING := 150.0

## All countries; countries[0] is a blank "nobody", so that
## countries[id] works for ids 1 to 8.
var countries: Array[Country] = []
## Owner (country id) of every hex.
var owner := PackedByteArray()
## For each country id: the ids of the countries it shares a land border with.
var neighbours: Array[PackedInt32Array] = []
## All cities of all countries.
var cities: Array[City] = []
## Pairs of countries at war, as Vector2i(smaller id, larger id).
## Everyone starts at peace; diplomacy (step 5) declares wars.
var wars := {}
## On the Earth: people in the countryside of each hex at the start (Population
## takes this over).
var people_on_land := PackedFloat32Array()
## On the Earth: millions of people in each country at the start.
var people_at_start := PackedFloat64Array()
## Whose sea it is. (Set up by Army, which has the fast searches.)
var waters := Waters.new()

var _world: WorldMap
## Island number of each land hex (-1 for sea), and the size and middle of each island.
var _island := PackedInt32Array()
## Whose each hex was at the start of the game (0: sea), or since a new country
## became independent there.
var home := PackedByteArray()
# at_war() is asked very often, so the answer is kept in a small table:
# entry a * war_columns + b is 1 when countries a and b are at war.
var _war_table := PackedByteArray()
var war_columns := 1
## Allies who let each other's troops through: Vector2i(lower id, higher id) -> true.
var open_borders := {}
## These go up when a war starts or ends, or a city comes, goes or changes hands.
var wars_version := 0
var cities_version := 0
# The countries that exist (or did): all but the unborn.
var _living: Array[Country] = []
# The cities of each country now, and for which version that is.
var _towns := {}
var _towns_version := -1
var _island_size := PackedInt32Array()
var _island_middle := PackedVector2Array()


## Read the countries and divide the land. Takes a moment; call once.
func setup(world: WorldMap) -> void:
	_world = world
	if MapPlan.is_earth():
		_load_nations()
	else:
		_load_countries()
	war_columns = countries.size()
	_war_table.resize(war_columns * war_columns)
	_war_table.fill(0)
	_find_islands()
	if MapPlan.is_earth():
		owner = Nations.owners()
		_count_land()
		_find_neighbours()
		_place_real_towns()
	else:
		for c in country_list():
			c.capital_hex = land_hex_near(c.capital_position)
			c.capital_position = HexGrid.center(c.capital_hex)
		_divide_land()
		_count_land()
		_find_neighbours()
		_place_cities()
	home = owner.duplicate()
	var earth := MapPlan.is_earth()
	var hexes := MapTables.by_owner(owner, countries.size())
	if earth:
		_find_labels()
	var areas := MapTables.areas(owner, HexGrid.SIZE, Earth.row_areas(), countries.size()) if MapPlan.is_earth() else PackedFloat64Array()
	for c in country_list():
		if not areas.is_empty():
			c.area = areas[c.id]
		c.start_land = c.land
		if not earth:
			c.label_position = _label_position(c, hexes[c.id])


## How many countries a map has ("start": on the Earth, at which date).
static func how_many(plan: Dictionary, start: String) -> int:
	if plan.get("land", "") == "earth":
		return Nations.count(start)
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return parsed.countries.size() * int(plan.repeat)


## The real countries (without the blank "nobody" at index 0,
## and those that are not born yet).
func country_list() -> Array[Country]:
	return _living.duplicate()


func _find_living() -> void:
	_living.clear()
	for c: Country in countries.slice(1):
		if not c.unborn:
			_living.append(c)


## Work that goes around the countries takes turns 1 to turns().
func turns() -> int:
	return _living.size()


## Whose turn that is.
func on_turn(turn: int) -> int:
	return _living[mini(turn, _living.size()) - 1].id


## A country is born, or back: these hexes are its land.
func found(id: int, hexes: PackedInt32Array, first: bool) -> void:
	var c := countries[id]
	c.unborn = false
	_find_living()
	var mine := {}
	for h in hexes:
		mine[h] = true
		countries[owner[h]].land -= 1
		owner[h] = id
		if first:
			# Nobody has to hold what has become another country by right.
			countries[home[h]].start_land = maxi(1, countries[home[h]].start_land - 1)
			home[h] = id
	c.land += hexes.size()
	c.start_land = c.land
	for city in cities:
		if mine.has(city.hex):
			city.owner = id
	cities_version += 1
	if MapPlan.is_earth():
		c.area = MapTables.areas(owner, HexGrid.SIZE, Earth.row_areas(), countries.size())[id]
	territory_changed.emit()


## Who owns the hex (0 = nobody).
func owner_of(hex: int) -> int:
	return owner[hex] if hex >= 0 else 0


## The country that owns the hex, or null.
func country_at(hex: int) -> Country:
	var id := owner_of(hex)
	return countries[id] if id > 0 else null


## The hexes that a country holds, in the order of their numbers.
func hexes_of(side: int) -> PackedInt32Array:
	return MapTables.of_owner(owner, side)


## The hexes it holds that belong to somebody else.
func abroad_of(side: int) -> PackedInt32Array:
	return MapTables.abroad(owner, home, side)


## Its hexes next to a country whose entry in `beside` (one for each country,
## the first is the sea) is not 0.
func border_of(side: int, beside: PackedByteArray) -> PackedInt32Array:
	return MapTables.border(owner, side, beside, HexGrid.SIZE)


## The number of the land mass (continent or island) a hex is on, or -1 in the sea.
func island_of(hex: int) -> int:
	return _island[hex] if hex >= 0 else -1


## Is the capital on an island (less than 2% of all land), as in Britain and Japan?
## Colonies on the mainland do not change that.
func is_sea_nation(side: int) -> bool:
	var number := island_of(countries[side].capital_hex)
	if number < 0:
		return false
	var land := 0
	for size in _island_size:
		land += size
	return _island_size[number] < land * 0.02


func at_war(a: int, b: int) -> bool:
	return _war_table[a * war_columns + b] == 1


## May troops (and supplies) of a country go to land of `holder`? Their own,
## the enemy's, and that of an ally in the same war.
func may_enter(side: int, holder: int) -> bool:
	return holder <= 0 or holder == side or _war_table[side * war_columns + holder] != 0


## The pairs of allies who let each other through (see Alliances). Returns the
## pairs that no longer do.
func set_open_borders(open: Dictionary) -> Array[Vector2i]:
	var closed: Array[Vector2i] = []
	for pair: Vector2i in open_borders:
		if not open.has(pair):
			closed.append(pair)
	if closed.is_empty() and open.size() == open_borders.size():
		return closed
	open_borders = open
	_write_open_borders()
	return closed


## The allies whose land this country may use.
func lets_through(side: int) -> Array[int]:
	var out: Array[int] = []
	for pair: Vector2i in open_borders:
		if side == pair.x or side == pair.y:
			out.append(pair.x + pair.y - side)
	return out


# In the table 2 means: open borders.
func _write_open_borders() -> void:
	for i in _war_table.size():
		if _war_table[i] == 2:
			_war_table[i] = 0
	for pair: Vector2i in open_borders:
		if _war_table[pair.x * war_columns + pair.y] == 0:
			_war_table[pair.x * war_columns + pair.y] = 2
			_war_table[pair.y * war_columns + pair.x] = 2
	wars_version += 1


## Is this country at war with anyone?
func is_at_war(id: int) -> bool:
	for pair: Vector2i in wars:
		if pair.x == id or pair.y == id:
			return true
	return false


## Start or end a war between two countries.
func set_war(a: int, b: int, on: bool) -> void:
	var key := Vector2i(mini(a, b), maxi(a, b))
	if on:
		wars[key] = true
	else:
		wars.erase(key)
	_war_table[a * war_columns + b] = 1 if on else 0
	_war_table[b * war_columns + a] = 1 if on else 0
	wars_version += 1


## A village has grown into a town, or a new town shrunk to a village again.
func add_city(city: City) -> void:
	cities.append(city)
	cities_version += 1
	cities_changed.emit()


func remove_city(city: City) -> void:
	cities.erase(city)
	cities_version += 1
	cities_changed.emit()


## The cities that a country holds now, in the order of `cities`. (Do not change it.)
func towns_of(side: int) -> Array[City]:
	if _towns_version != cities_version or _towns.is_empty():
		_towns_version = cities_version
		_towns = {}
		for city in cities:
			if not _towns.has(city.owner):
				_towns[city.owner] = [] as Array[City]
			(_towns[city.owner] as Array[City]).append(city)
	if _towns.has(side):
		return _towns[side]
	var none: Array[City] = []
	return none


## After loading a game: the list has to be made again.
func forget_towns() -> void:
	_towns = {}
	_find_living()


func town_places(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for city in towns_of(side):
		out.append(city.position)
	return out


## island_of() for every hex.
func island_numbers() -> PackedInt32Array:
	return _island


## The city on this hex, or null.
func city_at(hex: int) -> City:
	for city in cities:
		if city.hex == hex:
			return city
	return null


## Give a hex to another country (used when troops capture it, step 4 and 5).
## A city on the hex changes hands with it.
func set_owner(hex: int, new_owner: int) -> void:
	var old := owner[hex]
	if old == new_owner or old == 0:
		return
	owner[hex] = new_owner
	countries[old].land -= 1
	countries[new_owner].land += 1
	countries[old].last_lost_to = new_owner
	for city in cities:
		if city.hex == hex:
			city.owner = new_owner
			cities_version += 1
	hex_changed.emit(hex)


## Give everything a country holds to another (when it surrenders).
func transfer_all(from: int, to: int) -> void:
	for h in hexes_of(from):
		owner[h] = to
	countries[to].land += countries[from].land
	countries[from].land = 0
	for city in cities:
		if city.owner == from:
			city.owner = to
	cities_version += 1
	# Its neighbours now border the winner instead.
	for c in country_list():
		if c.id == from:
			continue
		var list := PackedInt32Array()
		for n in neighbours[c.id]:
			if n != from and not list.has(n):
				list.append(n)
		var touched_loser := neighbours[c.id].has(from)
		if c.id == to:
			for n in neighbours[from]:
				if n != to and not list.has(n):
					list.append(n)
		elif touched_loser and not list.has(to):
			list.append(to)
		neighbours[c.id] = list
	neighbours[from] = PackedInt32Array()
	territory_changed.emit()


## The land of a country nearest to a place, `inside` km further in than its edge.
func own_land_near(side: int, at: Vector2, inside := 0.0) -> Vector2:
	var nearest := MapTables.nearest(owner, side, at, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING)
	var best := HexGrid.center(nearest) if nearest >= 0 else countries[side].capital_position
	if inside <= 0.0:
		return best
	var way := Globe.delta(best, countries[side].capital_position)
	return Globe.wrap(best + way.limit_length(inside))


## The capital city of a country (it may now be held by someone else).
func capital_of(country_id: int) -> City:
	var c := countries[country_id]
	return c.cities[0] if not c.cities.is_empty() else null


## Land cut off behind enemy lines, for every country in `sources`
## (country id -> PackedInt32Array of the hexes of its cities and field
## units). A country holds the land it can reach over its own land from
## those hexes. Land it does not hold falls to the enemy at war that holds
## most of the land around it; land with no such enemy around it (islands,
## exclaves, or land the enemy captured but does not hold either) is left
## alone. Returns Array of [loser id, hexes (PackedInt32Array), winner id].
##
## Static and given copies of the data, so it can run on a worker thread.
static func find_pockets(owner_now: PackedByteArray, war_table: PackedByteArray, sources: Dictionary) -> Array:
	return MapTables.pockets(owner_now, war_table, sources, HexGrid.SIZE)


## A copy of the war table, for work on other threads.
func war_table() -> PackedByteArray:
	return _war_table.duplicate()


## A small picture with one pixel per hex, holding the owner's id.
## The map shaders use it to colour territory and draw borders.
func owner_image() -> Image:
	return Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_R8, owner)


## The nearest land hex to a point, optionally only hexes where
## `accept.call(hex)` is true. Searches in growing circles, like the prototype.
func land_hex_near(p: Vector2, accept := Callable()) -> int:
	var h := HexGrid.hex_at(p.x, p.y)
	if h >= 0 and _world.hex_land[h] and (not accept.is_valid() or accept.call(h)):
		return h
	for r in range(1, 60):
		var best := -1
		var best_distance := INF
		var steps := r * 8
		for a in steps:
			var t := float(a) / steps * TAU
			var hh := HexGrid.hex_at(p.x + cos(t) * r * 9.0, p.y + sin(t) * r * 9.0)
			if hh >= 0 and _world.hex_land[hh] and (not accept.is_valid() or accept.call(hh)):
				var d := Globe.distance(HexGrid.center(hh), p)
				if d < best_distance:
					best_distance = d
					best = hh
		if best >= 0:
			return best
	return -1


# ---------------------------------------------------------------- setting up

## The countries of the Earth at Nations.date.
func _load_nations() -> void:
	countries = [Country.new()]  # index 0: nobody
	neighbours = [PackedInt32Array()]
	for entry: Dictionary in Nations.at_date().countries:
		countries.append(Nations.make(entry, countries.size()))
		neighbours.append(PackedInt32Array())
	for pair: Array in Nations.later(Nations.date):
		var c := Nations.make(pair[0], countries.size())
		c.unborn = true
		c.surrendered = true
		c.birth = pair[1]
		countries.append(c)
		neighbours.append(PackedInt32Array())
	_find_living()


## The towns of the Earth at Nations.date, each on the land of its country.
func _place_real_towns() -> void:
	cities = []
	var taken := {}
	var entries: Array = Nations.at_date().countries
	for c in country_list():
		c.island = neighbours[c.id].is_empty()
		for town: Array in entries[c.id - 1].towns:
			var h := land_hex_near(Earth.place(town[1], town[2]), func(hex: int) -> bool:
					return owner[hex] == c.id and not taken.has(hex))
			if h < 0:
				continue
			taken[h] = true
			var city := City.new()
			city.name = town[0]
			city.hex = h
			city.position = HexGrid.center(h)
			city.owner = c.id
			city.is_capital = c.cities.is_empty()
			city.population = float(town[3]) / 1.0e6
			c.cities.append(city)
			cities.append(city)
		if c.cities.is_empty():
			push_error("%s has no land for its capital" % c.name)
			continue
		c.capital_hex = c.cities[0].hex
		c.capital_position = c.cities[0].position
	people_on_land = Nations.people_on_land()
	people_at_start = MapTables.add_up(owner, people_on_land, countries.size())
	for c in country_list():
		people_at_start[c.id] /= 1.0e6
		for city in c.cities:
			people_at_start[c.id] += city.population

func _load_countries() -> void:
	countries = [Country.new()]  # index 0: nobody
	neighbours = [PackedInt32Array()]
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	for i in WorldMap.REPEAT:
		for entry: Dictionary in data.countries:
			var c := Country.from_data(entry, countries.size())
			if i > 0:
				# The same continent again, further round the world.
				c.name = "%s %s" % [c.name, "I".repeat(i + 1)]
				c.capital_position.x += WorldMap.CONTINENT_KM * i
				c.colour = Color.from_hsv(fposmod(c.colour.h + 0.045 * i, 1.0), c.colour.s, c.colour.v * (1.0 - 0.12 * i))
			countries.append(c)
			neighbours.append(PackedInt32Array())
	_find_living()
	if countries.size() > MOST + 1:
		push_error("%d countries: more than %d are not possible" % [countries.size() - 1, MOST])


## Number every separate piece of land (the continent and each island) by
## spreading out from each land hex to its land neighbours ("flood fill").
func _find_islands() -> void:
	var found := MapTables.islands(_world.hex_land, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING)
	_island = found[0]
	_island_size = found[1]
	_island_middle = found[2]


func _divide_land() -> void:
	# Dividing the land takes a few seconds, so the result is saved next to
	# the map cache. Editing countries.json changes the file name, so the
	# land is divided again.
	var text := FileAccess.get_file_as_string(DATA_PATH)
	var path := _world.cache_path("territory_%x.bin" % (text.hash() & 0xFFFFFFFF))
	var saved := FileAccess.get_file_as_bytes(path)
	if saved.size() == HexGrid.COUNT:
		owner = saved
		return
	owner.resize(HexGrid.COUNT)
	owner.fill(0)
	# The main continent is the piece of land the first country's capital is on.
	var per_continent := country_list().size() / WorldMap.REPEAT
	var mains := {}
	for i in WorldMap.REPEAT:
		var main := _island[countries[1 + i * per_continent].capital_hex]
		mains[main] = true
		_grow_from_capitals(main)
	# Every other piece of land goes whole to the nearest capital.
	var island_owner := PackedInt32Array()
	island_owner.resize(_island_size.size())
	for number in _island_size.size():
		var best := 0
		var best_distance := INF
		for c in country_list():
			# (Not measured around the world, or the Lumaran Islands would own
			# islands off the west coast.)
			var d := _island_middle[number].distance_to(c.capital_position) * (0.6 if c.island else 1.0)
			if d < best_distance:
				best_distance = d
				best = c.id
		island_owner[number] = best
	for h in HexGrid.COUNT:
		if _island[h] >= 0 and not mains.has(_island[h]):
			owner[h] = island_owner[_island[h]]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(owner)


## Divide the main continent between the countries whose capital is on it.
func _grow_from_capitals(main: int) -> void:
	var cost := _crossing_costs()
	var growers: Array[Country] = []
	for c in country_list():
		if _island[c.capital_hex] == main:
			growers.append(c)
	# Work out each country's distances at the same time on different CPU
	# cores. Each task writes only its own slot of `distances`.
	var distances := []
	distances.resize(growers.size())
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
			distances[i] = _distances_from(growers[i], cost, main), growers.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for h in HexGrid.COUNT:
		if _island[h] != main:
			continue
		var best := INF
		for i in growers.size():
			var d: float = distances[i][h]
			if d < best:
				best = d
				owner[h] = growers[i].id


## How far every hex of the main continent is from the country's capital,
## travelling over land (Dijkstra's algorithm: always continue from the
## nearest hex not yet finished), plus the country's own border noise.
func _distances_from(c: Country, cost: PackedFloat32Array, main: int) -> PackedFloat32Array:
	var best := PackedFloat32Array()
	best.resize(HexGrid.COUNT)
	best.fill(INF)
	best[c.capital_hex] = 0.0
	var queue := MinHeap.new()
	queue.push(c.capital_hex, 0.0)
	while not queue.is_empty():
		var so_far := queue.top_cost()
		var h := queue.pop()
		if so_far > best[h]:
			continue  # an old entry: this hex was already reached more cheaply
		for dir in 6:
			var n := HexGrid.neighbour(h, dir)
			if n < 0 or _island[n] != main:
				continue
			var total := so_far + cost[n]
			if total < best[n]:
				best[n] = total
				queue.push(n, total)
	# The prototype's border noise: each country has its own, so the borders wander.
	for h in HexGrid.COUNT:
		if best[h] < INF:
			var p := HexGrid.center(h)
			best[h] += (MapNoise.fbm(WorldMap.prototype_x(p.x) / 300.0 + c.id * 13.0, p.y / 300.0, 3) - 0.5) * 420.0
	return best


## How far each hex counts as, to cross it. Plain ground is its width in
## km (10), changed a little by a noise so borders wiggle on a small scale.
## Rough ground and big rivers count as much further, so borders stop at them.
func _crossing_costs() -> PackedFloat32Array:
	var cost := PackedFloat32Array()
	cost.resize(HexGrid.COUNT)
	for h in HexGrid.COUNT:
		if not _world.hex_land[h]:
			continue
		var p := HexGrid.center(h)
		var c := HexGrid.WIDTH * (0.6 + 0.8 * MapNoise.fbm(WorldMap.prototype_x(p.x) / 70.0 + 70.0, p.y / 70.0 - 30.0, 2))
		match _world.terrain_at(p.x, p.y):
			WorldMap.Terrain.HILLS:
				c *= 1.6
			WorldMap.Terrain.MOUNTAINS:
				c *= 4.0
			WorldMap.Terrain.PEAKS:
				c *= 7.0
			WorldMap.Terrain.FOREST:
				c *= 1.2
		if _world.hex_has_river(h) and _world.hex_flow[h] > 400.0:
			c += 25.0  # big rivers are natural borders
		cost[h] = c
	return cost


func _count_land() -> void:
	var hexes := MapTables.by_owner(owner, countries.size())
	for c in countries:
		c.land = (hexes[c.id] as PackedInt32Array).size()


## Who borders on whom, after land was given away (sandbox mode).
func find_neighbours_again() -> void:
	for id in neighbours.size():
		neighbours[id] = PackedInt32Array()
	_find_neighbours()


func _find_neighbours() -> void:
	var pairs := MapTables.neighbours(owner, HexGrid.SIZE)
	for i in range(0, pairs.size(), 2):
		neighbours[pairs[i]].append(pairs[i + 1])
		neighbours[pairs[i + 1]].append(pairs[i])


## Towns are placed like in the prototype: the capital first, then each
## next town on the country's land as far as possible from the towns so far
## (avoiding hills and mountains), until no spot is at least 150 km away.
## Towns can be on islands, as in the prototype; troops reach them by ship.
## Towns are kept at least this far from the edges of the prototype's map, in
## km (so not on the last bits of coast out in the ocean).
const EDGE_KM := 60.0


func _place_cities() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = MapNoise.SEED
	cities = []
	for c in country_list():
		var spots := PackedInt32Array()
		for h in range(0, HexGrid.COUNT, 2):  # every other hex is plenty
			if owner[h] == c.id:
				var p := HexGrid.center(h)
				# Low land, and not right at the edge.
				var x := WorldMap.prototype_x(p.x)
				var inside := x > EDGE_KM and p.y > EDGE_KM \
						and x < WorldMap.PROTOTYPE_WIDTH_KM - EDGE_KM and p.y < WorldMap.HEIGHT_KM - EDGE_KM
				if inside and _world.height_at(p.x, p.y) <= TerrainShaper.HILLS_FROM:
					spots.append(h)
		var places: Array[Vector2] = [c.capital_position]
		var place_hexes := PackedInt32Array([c.capital_hex])
		for t in range(1, c.town_names.size()):
			var best := -1
			var best_distance := 0.0
			for h in spots:
				var p := HexGrid.center(h)
				var nearest := INF
				for q in places:
					nearest = minf(nearest, Globe.distance(p, q))
				if nearest > best_distance:
					best_distance = nearest
					best = h
			if best < 0 or best_distance < MIN_TOWN_SPACING:
				break
			places.append(HexGrid.center(best))
			place_hexes.append(best)
		for i in places.size():
			var city := City.new()
			city.name = c.town_names[i]
			city.hex = place_hexes[i]
			city.position = places[i]
			city.owner = c.id
			city.is_capital = i == 0
			# The prototype's 1965 sizes, scaled to about 1900 levels.
			city.population = 0.45 * ((3.0 + rng.randf() * 1.5) if i == 0 else (0.8 + rng.randf() * 1.4))
			c.cities.append(city)
			cities.append(city)


## The number of the land mass that most of these hexes are on.
## On the Earth: where to write the names of the countries now. Takes a moment, so
## while playing MapView lets another thread do the first part.
func _find_labels() -> void:
	use_labels(MapTables.land_parts(owner, HexGrid.SIZE, countries.size(), LABEL_HEXES))


## `parts`: from MapTables.land_parts().
func use_labels(parts: Array) -> void:
	for c in country_list():
		c.labels = []
		var pieces: PackedInt32Array = parts[c.id]
		for i in range(0, pieces.size(), 2):
			c.labels.append([HexGrid.center(pieces[i]), pieces[i + 1]])
		if not c.labels.is_empty():
			c.label_position = c.labels[0][0]


## Work the labels out on another thread; then call use_labels(). The land it
## looks at is as it was now.
func labels_task(into: Array) -> int:
	var land := owner
	return WorkerThreadPool.add_task(func() -> void:
			into.append_array(MapTables.land_parts(land, HexGrid.SIZE, countries.size(), LABEL_HEXES)))


## Where to write the country's name: near the middle of its land, on its
## own land, and away from its cities so the names do not overlap.
func _label_position(c: Country, hexes: PackedInt32Array) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for h in hexes:
		if h % 3 == 0:
			sum += HexGrid.center(h)
			n += 1
	if n == 0:
		return c.capital_position
	var clear_spot := func(h: int) -> bool:
		if owner[h] != c.id:
			return false
		# The name is written 40 km above the spot and is about 25 km wide
		# per letter when zoomed out; keep cities out of that box.
		var half_width := 25.0 * c.name.length() + 40.0
		for city in c.cities:
			if absf(HexGrid.center(h).y - 40.0 - city.position.y) < 85.0 \
					and absf(HexGrid.center(h).x - city.position.x) < half_width:
				return false
		return true
	var spot := land_hex_near(sum / n, clear_spot)
	if spot < 0:
		spot = land_hex_near(sum / n, func(h: int) -> bool: return owner[h] == c.id)
	return HexGrid.center(spot)
