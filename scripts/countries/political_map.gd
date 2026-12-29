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
## Ownership is stored as one number per hex: 0 = nobody (sea), 1 to 8 = a
## country's id.
class_name PoliticalMap
extends RefCounted

## Emitted when a hex changes hands (captured), so the map can redraw it.
signal hex_changed(hex: int)
## Many hexes changed at once (a surrender): redraw everything.
signal territory_changed
## A town was founded or given up.
signal cities_changed

const DATA_PATH := "res://data/countries.json"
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

var _world: WorldMap
## Island number of each land hex (-1 for sea), and the size and middle of each island.
var _island := PackedInt32Array()
# at_war() is asked very often, so the answer is kept in a small table:
# entry a * 16 + b is 1 when countries a and b are at war.
var _war_table := PackedByteArray()
const WAR_COLUMNS := 16
## These go up when a war starts or ends, or a city comes, goes or changes hands.
var wars_version := 0
var cities_version := 0
var _island_size := PackedInt32Array()
var _island_middle := PackedVector2Array()


## Read the countries and divide the land. Takes a moment; call once.
func setup(world: WorldMap) -> void:
	_war_table.resize(256)
	_war_table.fill(0)
	_world = world
	_load_countries()
	_find_islands()
	for c in country_list():
		c.capital_hex = land_hex_near(c.capital_position)
		c.capital_position = HexGrid.center(c.capital_hex)
	_divide_land()
	_count_land()
	_find_neighbours()
	_place_cities()
	for c in country_list():
		c.start_land = c.land
		c.label_position = _label_position(c)


## The real countries (without the blank "nobody" at index 0).
func country_list() -> Array[Country]:
	return countries.slice(1)


## Who owns the hex (0 = nobody).
func owner_of(hex: int) -> int:
	return owner[hex] if hex >= 0 else 0


## The country that owns the hex, or null.
func country_at(hex: int) -> Country:
	var id := owner_of(hex)
	return countries[id] if id > 0 else null


## The number of the land mass (continent or island) a hex is on, or -1 in the sea.
func island_of(hex: int) -> int:
	return _island[hex] if hex >= 0 else -1


func at_war(a: int, b: int) -> bool:
	return _war_table[a * 16 + b] == 1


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
	_war_table[a * 16 + b] = 1 if on else 0
	_war_table[b * 16 + a] = 1 if on else 0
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
	for h in HexGrid.COUNT:
		if owner[h] == from:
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
	var best := countries[side].capital_position
	var best_d := INF
	for h in HexGrid.COUNT:
		if owner[h] == side:
			var d := Globe.distance_squared(HexGrid.center(h), at)
			if d < best_d:
				best_d = d
				best = HexGrid.center(h)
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
	var held := {}
	for id: int in sources:
		var reached := PackedByteArray()
		reached.resize(HexGrid.COUNT)
		var queue := PackedInt32Array()
		for h in sources[id]:
			if h >= 0 and owner_now[h] == id and not reached[h]:
				reached[h] = 1
				queue.append(h)
		_flood(owner_now, queue, reached, id)
		held[id] = reached
	var out := []
	for id: int in sources:
		var reached: PackedByteArray = (held[id] as PackedByteArray).duplicate()
		for start in HexGrid.COUNT:
			if owner_now[start] != id or reached[start]:
				continue
			# A new pocket: collect it, counting which enemies hold the land around it.
			var pocket := PackedInt32Array([start])
			reached[start] = 1
			var around := {}
			var i := 0
			while i < pocket.size():
				var h := pocket[i]
				i += 1
				for dir in 6:
					var n := HexGrid.neighbour(h, dir)
					if n < 0:
						continue
					var o := owner_now[n]
					if o == id:
						if not reached[n]:
							reached[n] = 1
							pocket.append(n)
					elif o > 0 and war_table[o * 16 + id] == 1 and held.has(o) and held[o][n]:
						around[o] = around.get(o, 0) + 1
			if not around.is_empty():
				var best := 0
				for o: int in around:
					if best == 0 or around[o] > around[best]:
						best = o
				out.append([id, pocket, best])
	return out


## A copy of the war table, for work on other threads.
func war_table() -> PackedByteArray:
	return _war_table.duplicate()


static func _flood(owner_now: PackedByteArray, queue: PackedInt32Array, reached: PackedByteArray, id: int) -> void:
	var i := 0
	while i < queue.size():
		var h := queue[i]
		i += 1
		for dir in 6:
			var n := HexGrid.neighbour(h, dir)
			if n >= 0 and not reached[n] and owner_now[n] == id:
				reached[n] = 1
				queue.append(n)


## A small picture with one pixel per hex, holding the owner's id (0 to 8).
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

func _load_countries() -> void:
	countries = [Country.new()]  # index 0: nobody
	neighbours = [PackedInt32Array()]
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	for entry: Dictionary in data.countries:
		countries.append(Country.from_data(entry, countries.size()))
		neighbours.append(PackedInt32Array())


## Number every separate piece of land (the continent and each island) by
## spreading out from each land hex to its land neighbours ("flood fill").
func _find_islands() -> void:
	_island.resize(HexGrid.COUNT)
	_island.fill(-1)
	var queue := PackedInt32Array()
	queue.resize(HexGrid.COUNT)
	for start in HexGrid.COUNT:
		if not _world.hex_land[start] or _island[start] >= 0:
			continue
		var number := _island_size.size()
		var head := 0
		var tail := 0
		queue[tail] = start
		tail += 1
		_island[start] = number
		var sum := Vector2.ZERO
		while head < tail:
			var h := queue[head]
			head += 1
			sum += HexGrid.center(h)
			for dir in 6:
				var n := HexGrid.neighbour(h, dir)
				if n >= 0 and _world.hex_land[n] and _island[n] < 0:
					_island[n] = number
					queue[tail] = n
					tail += 1
		_island_size.append(tail)
		_island_middle.append(sum / tail)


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
	var main := _island[countries[1].capital_hex]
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
		if _island[h] >= 0 and _island[h] != main:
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
			best[h] += (MapNoise.fbm((p.x - WorldMap.WEST_OCEAN_KM) / 300.0 + c.id * 13.0, p.y / 300.0, 3) - 0.5) * 420.0
	return best


## How far each hex counts as, to cross it. Plain ground is 10 (one hex is
## 10 km), changed a little by a noise so borders wiggle on a small scale.
## Rough ground and big rivers count as much further, so borders stop at them.
func _crossing_costs() -> PackedFloat32Array:
	var cost := PackedFloat32Array()
	cost.resize(HexGrid.COUNT)
	for h in HexGrid.COUNT:
		if not _world.hex_land[h]:
			continue
		var p := HexGrid.center(h)
		var c := 10.0 * (0.6 + 0.8 * MapNoise.fbm((p.x - WorldMap.WEST_OCEAN_KM) / 70.0 + 70.0, p.y / 70.0 - 30.0, 2))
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
	for c in countries:
		c.land = 0
	for h in HexGrid.COUNT:
		if owner[h] > 0:
			countries[owner[h]].land += 1


## Who borders on whom, after land was given away (sandbox mode).
func find_neighbours_again() -> void:
	for id in neighbours.size():
		neighbours[id] = PackedInt32Array()
	_find_neighbours()


func _find_neighbours() -> void:
	var pairs := {}
	for h in HexGrid.COUNT:
		var a := owner[h]
		if a == 0:
			continue
		for dir in 3:  # half the directions find every pair once
			var n := HexGrid.neighbour(h, dir)
			if n >= 0 and owner[n] > 0 and owner[n] != a:
				pairs[Vector2i(mini(a, owner[n]), maxi(a, owner[n]))] = true
	for pair: Vector2i in pairs:
		neighbours[pair.x].append(pair.y)
		neighbours[pair.y].append(pair.x)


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
				var x := p.x - WorldMap.WEST_OCEAN_KM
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


## Where to write the country's name: near the middle of its land, on its
## own land, and away from its cities so the names do not overlap.
func _label_position(c: Country) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for h in range(0, HexGrid.COUNT, 3):
		if owner[h] == c.id:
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
