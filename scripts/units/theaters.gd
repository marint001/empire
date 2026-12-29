## Theaters: the world in named parts, so that a country can say where its army
## matters most, and leave the marching to its generals.
##
## - A theater is a big piece of land in one part of the world: a country as it was
##   at the start, a half or quarter of a big one ("Northern Valdoria"), or a
##   colony of it. Small islands go with the nearest big piece.
## - A battle zone is a small piece of a theater, about 160 km across, named
##   after its biggest town.
##
## For each of them a country sets how important it is (Priority). The generals
## (see Alerts) then spread the units that follow the alert level: the more
## important a place, the closer together they stand there. For a battle zone:
## - Focus. BALANCED: the units do what the alert level says. DEFENSIVE: they
##   guard its towns as well as the border, and never march out to attack.
##   OFFENSIVE: they gather at the border near it, and in a war march in and take it.
## - Garrisons. MOST: units in every town, whatever the alert level. CLEARED:
##   nobody stands or rests in its towns.
## - Whether bombed buildings in it are repaired.
## Setting one of these for a theater sets it for all of its zones. A theater
## also has a diplomatic focus and an espionage priority: see ForeignAffairs.
## Units on the player's own orders are left alone.
##
## Without any settings everything is as important as everything else, and the
## generals spread the army evenly.
class_name Theaters
extends RefCounted

enum Priority { NONE, LOW, MEDIUM, HIGH }
enum Focus { BALANCED, OFFENSIVE, DEFENSIVE }
enum Garrison { CLEARED = -1, USUAL, MOST }

const PRIORITY_NAMES := ["None", "Low", "Medium", "High"]
## How many times as close together units stand.
const WEIGHTS := [0.0, 0.5, 1.0, 4.0]
## Units in each town of a zone with the most garrisons.
const GARRISON_UNITS := 2
## About so many hexes in a theater and in a battle zone.
const THEATER_HEXES := 3500
const ZONE_HEXES := 250
## The same on the Earth, where a hex is two and a half times as big: otherwise
## there would be thousands.
const EARTH_THEATER_HEXES := 5600
const EARTH_ZONE_HEXES := 400
## Land that hangs together and is at least this big (km²) is a theater of its own;
## smaller pieces go with one that is not further away than this.
const OWN_THEATER_KM2 := 65000.0
const NEAR_KM := 800.0
## A zone to attack draws units to the border this near to it (km from its middle).
const ATTACK_KM := 170.0

## The battle zone of each hex (-1: sea).
var zone_of_hex := PackedInt32Array()
## Each { "name", "theater", "middle", "hexes" }, and each { "name", "country"
## (whose land it was at the start), "middle", "zones" }.
var zones: Array[Dictionary] = []
var theaters: Array[Dictionary] = []

## What countries have set: country id -> { theater or zone: value }. What is
## not in it is as usual: MEDIUM, BALANCED, USUAL garrisons, repairs, and no
## envoys or spies.
var theater_priority := {}
var zone_priority := {}
var zone_focus := {}
var zone_garrison := {}
var zone_no_repair := {}
var theater_envoys := {}
var theater_spies := {}

const TODAY := "2020"

var _politics: PoliticalMap
var _field: WarField
var _piece := PackedInt32Array()
var _piece_size := PackedInt32Array()
var _today := PackedByteArray()


func setup(politics: PoliticalMap, field: WarField) -> void:
	_politics = politics
	zone_of_hex.resize(HexGrid.COUNT)
	zone_of_hex.fill(-1)
	var land := MapTables.by_owner(politics.owner, politics.countries.size())
	_field = field
	_find_pieces()
	for c in politics.country_list():
		if not (land[c.id] as PackedInt32Array).is_empty():
			_divide(c, land[c.id])
	_name_zones()


func _divide(c: Country, land: PackedInt32Array) -> void:
	var theater_hexes := EARTH_THEATER_HEXES if MapPlan.is_earth() else THEATER_HEXES
	var zone_hexes := EARTH_ZONE_HEXES if MapPlan.is_earth() else ZONE_HEXES
	var parts := []
	for group: PackedInt32Array in _groups(c, land):
		parts.append_array(_split(group, theater_hexes, _field))
	var middle := _middle_of(land)
	var taken := {}
	var names := _names_today(c, parts)
	for i in parts.size():
		var part: PackedInt32Array = parts[i]
		var at := _middle_of(part)
		var title := c.name
		if names[i] != "":
			title = names[i]
		elif parts.size() > 1:
			title = "%s %s" % [_compass(middle, at, 60.0, ["Northern", "North-eastern", "Eastern", "South-eastern",
					"Southern", "South-western", "Western", "North-western", "Central"]), c.name]
		taken[title] = taken.get(title, 0) + 1
		if taken[title] > 1:
			title += " " + ["", "", "II", "III", "IV", "V"][mini(taken[title], 5)]
		var number := theaters.size()
		theaters.append({"name": title, "country": c.id, "middle": at, "zones": [] as Array[int]})
		for piece: PackedInt32Array in _split(part, zone_hexes, _field):
			for h in piece:
				zone_of_hex[h] = zones.size()
			theaters[number].zones.append(zones.size())
			zones.append({"name": "", "theater": number, "middle": _middle_of(piece), "hexes": piece})


# Which piece of land of one country each hex is on, and how many hexes that has.
func _find_pieces() -> void:
	var found := MapTables.islands(_politics.owner, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING)
	_piece = found[0]
	_piece_size = found[1]


## The land of a country by parts of the world: Array of PackedInt32Array.
func _groups(c: Country, land: PackedInt32Array) -> Array:
	if _piece_size[_piece[land[0]]] == land.size():
		return [land]
	var pieces := {}
	for piece: PackedInt32Array in MapTables.grouped(land, MapTables.taken(_piece, land)):
		pieces[_piece[piece[0]]] = piece
	var order: Array = pieces.keys()
	var home := _piece[c.capital_hex] if c.capital_hex >= 0 else -1
	order.sort_custom(func(a: int, b: int) -> bool:
			if (a == home) != (b == home):
				return a == home
			return pieces[a].size() > pieces[b].size() if pieces[a].size() != pieces[b].size() else a < b)
	var hex_area := HexGrid.WIDTH * HexGrid.ROW_SPACING
	var out := []
	var middles := []
	var reaches := []
	for number: int in order:
		var piece: PackedInt32Array = pieces[number]
		var at := _middle_of(piece)
		var best := -1
		var best_km := NEAR_KM
		if piece.size() * hex_area < OWN_THEATER_KM2:
			for i in out.size():
				var km: float = Globe.distance(at, middles[i]) - reaches[i]
				if km < best_km:
					best_km = km
					best = i
		if best >= 0:
			out[best].append_array(piece)
		else:
			out.append(piece)
			middles.append(at)
			reaches.append(sqrt(piece.size() * hex_area / PI))
	return out


## On the Earth, parts of an empire that are other countries today are called after
## those: "Nigeria", "Sudan and Kenya". "" for the other parts.
func _names_today(c: Country, parts: Array) -> PackedStringArray:
	var out := PackedStringArray()
	out.resize(parts.size())
	if not MapPlan.is_earth() or parts.size() < 2 or Nations.date == TODAY:
		return out
	if _today.is_empty():
		_today = Nations.owners(TODAY)
	var list: Array = Nations.at(TODAY).countries
	var own := PackedInt32Array()
	for i in parts.size():
		var part: PackedInt32Array = parts[i]
		var counts := {}
		var step := maxi(1, part.size() / 400)
		var all := 0
		for k in range(0, part.size(), step):
			var id := _today[part[k]]
			if id > 0:
				counts[id] = counts.get(id, 0) + 1
				all += 1
		var order: Array = counts.keys()
		order.sort_custom(func(a: int, b: int) -> bool: return counts[a] > counts[b])
		if order.is_empty():
			continue
		if int(list[order[0] - 1].code) == c.code:
			own.append(i)
			continue
		out[i] = list[order[0] - 1].name
		if order.size() > 1 and counts[order[1]] > all * 0.2 and int(list[order[1] - 1].code) != c.code:
			out[i] += " and " + String(list[order[1] - 1].name)
	if own.size() == 1 and own.size() < parts.size():
		for entry: Dictionary in list:
			if int(entry.code) == c.code:
				out[own[0]] = entry.name
	return out


## A country is born: its land becomes theaters of its own.
func add_country(id: int, hexes: PackedInt32Array) -> void:
	_find_pieces()
	var mine := {}
	var touched := {}
	for h in hexes:
		mine[h] = true
		if zone_of_hex[h] >= 0:
			touched[zone_of_hex[h]] = true
	for zone: int in touched:
		var left := PackedInt32Array()
		for h: int in zones[zone].hexes:
			if not mine.has(h):
				left.append(h)
		zones[zone].hexes = left
		var theater: Dictionary = theaters[zones[zone].theater]
		if left.is_empty():
			theater.zones.erase(zone)
		else:
			zones[zone].middle = _middle_of(left)
		if not theater.zones.is_empty():
			var all := PackedInt32Array()
			for other: int in theater.zones:
				all.append_array(zones[other].hexes)
			theater.middle = _middle_of(all)
	var first := theaters.size()
	_divide(_politics.countries[id], hexes)
	for t in range(first, theaters.size()):
		for zone: int in theaters[t].zones:
			var biggest: City = null
			for city in _politics.towns_of(id):
				if zone_of_hex[city.hex] == zone and (biggest == null or city.population > biggest.population):
					biggest = city
			zones[zone].name = biggest.name if biggest != null else "%s (%d)" % [theaters[t].name, theaters[t].zones.find(zone) + 1]


## Divide land into pieces of about `size` hexes: Array of PackedInt32Array.
func _split(hexes: PackedInt32Array, size: int, field: WarField) -> Array:
	var count := maxi(1, roundi(hexes.size() / float(size)))
	if count == 1:
		return [hexes]
	return MapTables.grouped(hexes, field.divide(MapTables.middles(hexes, HexGrid.COLS, HexGrid.WIDTH, HexGrid.ROW_SPACING), count))


## The middle, measured from one of the hexes so that the join of the map does
## not matter.
static func _middle_of(hexes: PackedInt32Array) -> Vector2:
	var first := HexGrid.center(hexes[hexes.size() / 2])
	var sum := Vector2.ZERO
	var step := maxi(1, hexes.size() / 150)  # (so many are enough)
	var count := 0
	for i in range(0, hexes.size(), step):
		sum += Globe.delta(first, HexGrid.center(hexes[i]))
		count += 1
	return Globe.wrap(first + sum / count)


## In which direction something lies: one of eight words, or the ninth if it is
## nearer than `km`.
static func _compass(from: Vector2, to: Vector2, km: float, words: Array) -> String:
	var way := Globe.delta(from, to)
	if way.length() < km:
		return words[8]
	return words[posmod(roundi(atan2(way.x, -way.y) / (TAU / 8.0)), 8)]


## Give zones without a town the name of their biggest village (a list of
## Population.Place). Call once, when the villages are known.
func name_after_villages(villages: Array) -> void:
	_name_zones(villages)


func _name_zones(villages := []) -> void:
	var biggest := {}  # zone -> its biggest town
	for city in _politics.cities:
		var zone := zone_of_hex[city.hex]
		if zone >= 0 and (not biggest.has(zone) or city.population > biggest[zone].population):
			biggest[zone] = city
	for p: Population.Place in villages:
		var zone := zone_of_hex[p.hex]
		if zone >= 0 and not biggest.has(zone):
			biggest[zone] = p
		elif zone >= 0 and biggest[zone] is Population.Place and p.villagers > biggest[zone].villagers:
			biggest[zone] = p
	var taken := {}
	for i in zones.size():
		if biggest.has(i) and taken.has(_key(i, biggest[i].name)):
			biggest.erase(i)  # two villages of the same name
		if biggest.has(i):
			zones[i].name = biggest[i].name
			taken[_key(i, zones[i].name)] = true
	var towns := {}  # theater -> its towns
	for city in _politics.cities:
		if zone_of_hex[city.hex] >= 0:
			var theater: int = zones[zone_of_hex[city.hex]].theater
			if not towns.has(theater):
				towns[theater] = []
			towns[theater].append(city)
	for i in zones.size():
		if biggest.has(i):
			continue
		var nearest: City = null
		for city: City in towns.get(zones[i].theater, []):
			if (nearest == null or Globe.distance(city.position, zones[i].middle) < Globe.distance(nearest.position, zones[i].middle)):
				nearest = city
		var title: String = theaters[zones[i].theater].name if nearest == null else "%s of %s" % [
				_compass(nearest.position, zones[i].middle, 0.0, ["North", "North-east", "East", "South-east", "South",
				"South-west", "West", "North-west", "Middle"]), nearest.name]
		var number := 1
		while taken.has(_key(i, title if number == 1 else "%s (%d)" % [title, number])):
			number += 1
		zones[i].name = title if number == 1 else "%s (%d)" % [title, number]
		taken[_key(i, zones[i].name)] = true


# (London in Ontario must not take the name of a zone in Britain.)
func _key(zone: int, title: String) -> String:
	return "%d %s" % [zones[zone].theater if MapPlan.is_earth() else 0, title]


# ---------------------------------------------------------------- what countries want

func zone_at(p: Vector2) -> int:
	var h := HexGrid.hex_at(p.x, p.y)
	return zone_of_hex[h] if h >= 0 else -1


func priority_of_theater(side: int, theater: int) -> Priority:
	return mini(theater_priority.get(side, {}).get(theater, Priority.MEDIUM), Priority.HIGH) as Priority


func priority_of_zone(side: int, zone: int) -> Priority:
	return mini(zone_priority.get(side, {}).get(zone, Priority.MEDIUM), Priority.HIGH) as Priority


func focus_of(side: int, zone: int) -> Focus:
	return zone_focus.get(side, {}).get(zone, Focus.BALANCED)


func garrison_of(side: int, zone: int) -> Garrison:
	return zone_garrison.get(side, {}).get(zone, Garrison.USUAL)


func repairs(side: int, zone: int) -> bool:
	return not zone_no_repair.get(side, {}).has(zone)


## How hard the ministers (0: not at all, to 3) work on friendship with the
## countries of a theater, and the spies in it.
func envoys_of(side: int, theater: int) -> int:
	return theater_envoys.get(side, {}).get(theater, 0)


func spies_of(side: int, theater: int) -> int:
	return theater_spies.get(side, {}).get(theater, 0)


func set_theater(side: int, theater: int, priority: Priority) -> void:
	_put(theater_priority, side, theater, priority, Priority.MEDIUM)


func set_envoys(side: int, theater: int, level: int) -> void:
	_put(theater_envoys, side, theater, level, 0)


func set_spies(side: int, theater: int, level: int) -> void:
	_put(theater_spies, side, theater, level, 0)


func set_zone(side: int, zone: int, priority: Priority, focus: Focus) -> void:
	_put(zone_priority, side, zone, priority, Priority.MEDIUM)
	set_focus(side, [zone], focus)


## These three for one zone, or for all of a theater.
func set_focus(side: int, which: Array, focus: Focus) -> void:
	for zone: int in which:
		_put(zone_focus, side, zone, focus, Focus.BALANCED)


func set_garrison(side: int, which: Array, garrison: Garrison) -> void:
	for zone: int in which:
		_put(zone_garrison, side, zone, garrison, Garrison.USUAL)


func set_repairs(side: int, which: Array, on: bool) -> void:
	for zone: int in which:
		_put(zone_no_repair, side, zone, int(not on), 0)


## Everything as important as everything else again.
func clear(side: int) -> void:
	for table: Dictionary in [theater_priority, zone_priority, zone_focus, zone_garrison, zone_no_repair,
			theater_envoys, theater_spies]:
		table.erase(side)


static func _put(table: Dictionary, side: int, key: int, value: int, usual: int) -> void:
	if not table.has(side):
		table[side] = {}
	if value == usual:
		table[side].erase(key)
		if table[side].is_empty():
			table.erase(side)
	else:
		table[side][key] = value


## Has this country set anything that matters to its army?
func in_use(side: int) -> bool:
	return theater_priority.has(side) or zone_priority.has(side) or zone_focus.has(side) or zone_garrison.has(side)


## Whose land a hex was at the start of the game (0: sea).
func home_of(hex: int) -> int:
	return _politics.home[hex]


## Hexes in these zones that a country holds but that were another's at the start.
func foreign_land(side: int, which: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for zone: int in which:
		if theaters[zones[zone].theater].country != side:
			for h: int in zones[zone].hexes:
				if _politics.owner[h] == side:
					out.append(h)
	return out


## How important a zone is to a country, with its theater: 1 is normal.
func weight_of(side: int, zone: int) -> float:
	if zone < 0:
		return 1.0
	return WEIGHTS[priority_of_theater(side, zones[zone].theater)] * WEIGHTS[priority_of_zone(side, zone)]


## The zones a country wants to attack, where an enemy still holds land.
func to_attack(side: int) -> Array[int]:
	var out: Array[int] = []
	for zone: int in zone_focus.get(side, {}):
		if zone_focus[side][zone] == Focus.OFFENSIVE and weight_of(side, zone) > 0.0 and enemy_land(side, zone) > 0:
			out.append(zone)
	return out


## Hexes of a zone held by countries at war with this one.
func enemy_land(side: int, zone: int) -> int:
	var count := 0
	for h: int in zones[zone].hexes:
		count += int(_politics.at_war(side, _politics.owner[h]))
	return count


## How closely each of these places must be guarded: 1 is normal.
func weights(side: int, places: PackedVector2Array) -> PackedFloat32Array:
	var attack := to_attack(side)
	var out := PackedFloat32Array()
	for p in places:
		var weight := weight_of(side, zone_at(p))
		for zone in attack:
			if Globe.distance(p, zones[zone].middle) < ATTACK_KM:
				weight = maxf(weight, 2.0 * weight_of(side, zone))
		out.append(weight)
	return out


## Places away from the border that a country wants guarded: the towns (or else
## the middle) of its own zones with a high priority or a defensive focus.
func inland(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var wanted := {}
	for zone: int in zone_priority.get(side, {}):
		wanted[zone] = priority_of_zone(side, zone) >= Priority.HIGH and focus_of(side, zone) != Focus.OFFENSIVE
	for zone: int in zone_focus.get(side, {}):
		wanted[zone] = wanted.get(zone, false) or focus_of(side, zone) == Focus.DEFENSIVE
	for zone: int in wanted:
		if not wanted[zone] or garrison_of(side, zone) != Garrison.USUAL:
			continue
		var before := out.size()
		for city in _politics.cities:
			if city.owner == side and zone_of_hex[city.hex] == zone:
				out.append(city.position)
		if out.size() == before and _politics.owner_of(HexGrid.hex_at(zones[zone].middle.x, zones[zone].middle.y)) == side:
			out.append(zones[zone].middle)
	return out


## The own towns in zones with the most garrisons.
func garrison_towns(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for city in _politics.cities:
		if city.owner == side and garrison_of(side, zone_of_hex[city.hex]) == Garrison.MOST:
			out.append(city.position)
	return out


## Is there nobody to be in the towns here?
func is_cleared(side: int, place: Vector2) -> bool:
	return zone_garrison.has(side) and garrison_of(side, zone_at(place)) == Garrison.CLEARED


## Do units that stand here belong to an attack?
func attacks_from(side: int, place: Vector2, attack: Array[int]) -> bool:
	return attack.any(func(zone: int) -> bool: return Globe.distance(place, zones[zone].middle) < ATTACK_KM)


## The enemy's hex in these zones nearest to a place (-1: none).
func nearest_to_take(side: int, from: Vector2, attack: Array[int]) -> int:
	var best := -1
	var best_d := INF
	for zone in attack:
		for h: int in zones[zone].hexes:
			if _politics.at_war(side, _politics.owner[h]):
				var d := Globe.distance_squared(HexGrid.center(h), from)
				if d < best_d:
					best_d = d
					best = h
	return best
