## Nations: the real countries of the Earth at each start date.
##
## Which countries there are, their borders, names, flags, towns, friends and
## wars come ready-made for every date in data/starts.json: tools/import_nations.py
## makes the files in data/earth from open data (borders: CShapes 2.0, towns:
## Natural Earth). A colony belongs to its owner until the day it became
## independent.
##
## `date` says which of them a new PoliticalMap loads.
class_name Nations

const FOLDER := "res://data/earth/"
## The years of the three pictures in people.bin.
const PEOPLE_YEARS := [1900.0, 1950.0, 2020.0]

## Parts of a country that lost a war (West and East Germany) are not born by
## themselves.
const NEVER_BORN := [260, 265]

## The date in use (an id from data/starts.json).
static var date := "1900"

static var _data := {}


static func at_date() -> Dictionary:
	return at(date)


static func at(id: String) -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "nations.json"))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("Could not read %snations.json: run tools/import_nations.py" % FOLDER)
			return {"countries": []}
		_data = parsed.dates
	return _data.get(id, {"countries": []})


## How many countries there are at a date, with those that may still be born.
static func count(id: String) -> int:
	return _data[id].countries.size() + later(id).size() if has_date(id) else 0


## The countries that do not exist yet at a date, but did later: Array of
## [entry, birth (see Country.birth)].
static func later(id: String) -> Array:
	var out := []
	if not has_date(id):
		return out
	var seen := {}
	for entry: Dictionary in _data[id].countries:
		seen[int(entry.code)] = true
	var ids: Array = _data.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return a.to_int() < b.to_int())
	for i in range(ids.find(id) + 1, ids.size()):
		for entry: Dictionary in _data[ids[i]].countries:
			if seen.has(int(entry.code)) or int(entry.code) in NEVER_BORN:
				continue
			seen[int(entry.code)] = true
			out.append([entry, {"date": ids[i], "from": Starts.year_of(Starts.find(ids[i - 1])), "to": Starts.year_of(Starts.find(ids[i]))}])
	return out


## The land of a country at some date.
static func land_of(id: String, code: int) -> PackedInt32Array:
	return MapTables.of_owner(owners(id), _number(id, code))


## The hex of its land at that date nearest to a place.
static func hex_of(id: String, code: int, at: Vector2) -> int:
	return MapTables.nearest(owners(id), _number(id, code), at, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING)


static func _number(id: String, code: int) -> int:
	var list: Array = _data[id].countries
	for i in list.size():
		if int(list[i].code) == code:
			return i + 1
	return 0


## Are there countries for this date?
static func has_date(id: String) -> bool:
	at_date()
	return _data.has(id)


## Number `country_id` of this date.
static func make(entry: Dictionary, country_id: int) -> Country:
	var c := Country.new()
	c.id = country_id
	c.code = int(entry.code)
	c.name = entry.name
	c.colour = Color8(int(entry.colour[0]), int(entry.colour[1]), int(entry.colour[2]))
	c.bloc = entry.bloc
	c.wealth = entry.wealth
	c.technology = entry.technology
	c.flag = _flag(entry.flag)
	for town: Array in entry.towns:
		c.town_names.append(town[0])
	c.capital_position = Earth.place(entry.towns[0][1], entry.towns[0][2])
	return c


## "across b22234 ffffff b22234 star 3c3b6e" -> as in data/countries.json.
static func _flag(text: String) -> Dictionary:
	var words := text.split(" ", false)
	if words.is_empty():
		return {}
	var out := {"pattern": words[0], "colours": []}
	for i in range(1, words.size()):
		if words[i].is_valid_hex_number() and words[i].length() == 6:
			var colour := Color.html(words[i])
			var rgb := [colour.r8, colour.g8, colour.b8]
			if out.has("emblem"):
				out.emblem_colour = rgb
			else:
				out.colours.append(rgb)
		else:
			out.emblem = words[i]
	return out


## Who holds each hex: the number of the country in the list of this date.
static func owners(id := date) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FOLDER + "owners_%s.bin" % id).decompress(HexGrid.COUNT, FileAccess.COMPRESSION_DEFLATE)


## People in the countryside of each hex (those of the towns come on top).
static func people_on_land() -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(FOLDER + "people.bin").decompress(HexGrid.COUNT * 3, FileAccess.COMPRESSION_DEFLATE)
	var year := Starts.year_of(Starts.find(date))
	var i := 0 if year < PEOPLE_YEARS[1] else 1
	return MapTables.people(bytes.slice(i * HexGrid.COUNT, (i + 2) * HexGrid.COUNT),
			clampf((year - PEOPLE_YEARS[i]) / (PEOPLE_YEARS[i + 1] - PEOPLE_YEARS[i]), 0.0, 1.0))


## Lists of codes in the data as pairs of country numbers. "friends": everybody in
## a list with each other; "enemies" and "wars": the first list with the second.
## `politics`: a PoliticalMap or an Atlas.
static func pairs(politics: RefCounted, what: String, at := date) -> Array[Vector2i]:
	var by_code := {}
	for c: Country in politics.country_list():
		by_code[c.code] = c.id
	var out: Array[Vector2i] = []
	at_date()
	for entry: Array in _data[at].get(what, []) if _data.has(at) else []:
		var sides: Array = [entry, entry] if what == "friends" else entry
		for a: float in sides[0]:
			for b: float in sides[1]:
				if by_code.has(int(a)) and by_code.has(int(b)) and by_code[int(a)] != by_code[int(b)]:
					var pair := Vector2i(mini(by_code[int(a)], by_code[int(b)]), maxi(by_code[int(a)], by_code[int(b)]))
					if pair not in out:
						out.append(pair)
	return out
