## Atlas: what the start screen shows of a map and its countries, without making
## the map. For the Earth it is read from data/earth; for the continent from
## data/continent.json, which tools/make_atlas.gd writes. It takes some
## hundredths of a second, while setting up a game takes seconds.
class_name Atlas
extends RefCounted

const CONTINENT := "res://data/continent.json"

## By number, like PoliticalMap.countries (the first is nobody).
var countries: Array[Country] = [Country.new()]
## Whose each hex is.
var owner := PackedByteArray()
## Millions of people in each country.
var people := PackedFloat64Array()
var neighbours: Array = []
## Country id -> names of its towns, the capital first; and where they are.
var towns := {}
var places := {}
## Country id -> what it has much or some of (only for the continent).
var resources := {}


## Read what there is about a map (an id from data/maps.json) at a date. The sizes
## of this map are in use from then on (see MapPlan).
static func open(map: String, start: Dictionary) -> Atlas:
	if MapPlan.current.id != map:
		MapPlan.use(map)
	var out := Atlas.new()
	if MapPlan.is_earth():
		out._read_earth(start.id)
	else:
		out._read_continent(start)
	return out


## Country number `id` of a map at a date: its name, flag and colour.
static func who(map: String, date: String, id: int) -> Country:
	if MapPlan.find(map).get("land", "") == "earth":
		if not Nations.has_date(date):
			return Country.new()
		var entries: Array = Nations.at(date).countries
		if id > entries.size():  # it was born during the game
			var later := Nations.later(date)
			return Nations.make(later[id - entries.size() - 1][0], id) if id <= entries.size() + later.size() else Country.new()
		return Nations.make(entries[id - 1], id)
	var list: Array = JSON.parse_string(FileAccess.get_file_as_string(PoliticalMap.DATA_PATH)).countries
	return Country.from_data(list[(id - 1) % list.size()], id)


func country_list() -> Array[Country]:
	return countries.slice(1)


func _read_earth(date: String) -> void:
	Nations.date = date
	for entry: Dictionary in Nations.at_date().countries:
		var c := Nations.make(entry, countries.size())
		countries.append(c)
		var names := PackedStringArray()
		var at := PackedVector2Array()
		for town: Array in entry.towns:
			names.append(town[0])
			at.append(Earth.place(town[1], town[2]))
		towns[c.id] = names
		places[c.id] = at
	owner = Nations.owners()
	var count := countries.size()
	for i in count:
		neighbours.append(PackedInt32Array())
	var pairs := MapTables.neighbours(owner, HexGrid.SIZE)
	for i in range(0, pairs.size(), 2):
		neighbours[pairs[i]].append(pairs[i + 1])
		neighbours[pairs[i + 1]].append(pairs[i])
	people = MapTables.add_up(owner, Nations.people_on_land(), count)
	var areas := MapTables.areas(owner, HexGrid.SIZE, Earth.row_areas(), count)
	var entries: Array = Nations.at_date().countries
	for c in country_list():
		c.area = areas[c.id]
		for town: Array in entries[c.id - 1].towns:
			people[c.id] += float(town[3])
		people[c.id] /= 1.0e6


func _read_continent(start: Dictionary) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONTINENT))
	var growth := Starts.growth_at(start)
	people = [0.0]
	neighbours = [PackedInt32Array()]
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(PoliticalMap.DATA_PATH)).countries
	for i in entries.size():
		var c := Country.from_data(entries[i], i + 1)
		var more: Dictionary = data.countries[i]
		countries.append(c)
		c.area = more.area
		c.island = more.island
		people.append(float(more.country_people) * growth[0] + float(more.town_people) * growth[1])
		neighbours.append(PackedInt32Array(more.neighbours))
		towns[c.id] = PackedStringArray(more.towns)
		var at := PackedVector2Array()
		for place: Array in more.places:
			at.append(Vector2(place[0], place[1]))
		places[c.id] = at
		c.capital_position = at[0]
		resources[c.id] = more.resources
	owner = Marshalls.base64_to_raw(data.owners).decompress(int(data.hexes), FileAccess.COMPRESSION_DEFLATE)


## The colours of the countries, one pixel each.
func palette() -> Image:
	var out := Image.create(256, 1, false, Image.FORMAT_RGB8)
	for c in country_list():
		out.set_pixel(c.id, 0, c.colour)
	return out
