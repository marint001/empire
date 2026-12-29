## Starts: a new game that begins later than 1900, for example in 1939.
##
## Main always sets up the continent of 1 January 1900 first. Then apply()
## brings every country up to the chosen date in one go: it learns what was in
## general use by then, more people live in the towns, there are more mines and
## factories, the railways are newer, and the army has the weapons of the time.
## Some starts are a moment in history: the blocs are at war, or the treasuries
## are empty.
##
## Not every country is equally far. Each has its own history ("history" in the
## data file): years of peace bring it ahead, years of war set it back, and some
## made a great discovery before the rest of the world.
##
## The starts themselves are in data/starts.json.
class_name Starts
extends RefCounted

const DATA_PATH := "res://data/starts.json"

static var _data := {}

## The game to begin as soon as the map is there, for when that needs another map
## or other countries than now: { "start": an id, "country": its number, "sandbox" }.
## Without a country: the start screen for that date.
static var wanted := {}


## The data file, as read.
static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
			return {"starts": []}
		_data = parsed
	return _data


## The start with this id ({} if there is none).
static func find(id: String) -> Dictionary:
	for start: Dictionary in data().starts:
		if start.id == id:
			return start
	return {}


## What to say about it on the start screen.
static func text_of(start: Dictionary) -> String:
	return start.get("earth_text", start.text) if MapPlan.is_earth() else start.text


## The date as a number: 1914.58 is 1 August 1914.
static func year_of(start: Dictionary) -> float:
	return float(start.date[0]) + (float(start.date[1]) - 1.0) / 12.0 + (float(start.date[2]) - 1.0) / 365.0


## Seconds since 1 January 1970, as Godot counts dates (negative before that).
static func unix_time(start: Dictionary) -> int:
	return Time.get_unix_time_from_datetime_dict({"year": int(start.date[0]), "month": int(start.date[1]),
			"day": int(start.date[2]), "hour": 0, "minute": 0, "second": 0})


## What a country knows at that date: technology -> true. Without a country:
## what is in general use in the world.
static func known_at(start: Dictionary, research: Research, c: Country = null) -> Dictionary:
	var out := {}
	var year := year_of(start)
	var ahead := years_ahead(start, c) if c != null else 0.0
	for id: String in research.techs:
		if float(research.techs[id].year) <= year + ahead and not research.is_soon(id):
			out[id] = true
	if c != null:
		for id: String in breakthroughs(start, research, c):
			_with_needs(id, research, out)
	return out


## A technology and everything it needs.
static func _with_needs(id: String, research: Research, out: Dictionary) -> void:
	if out.has(id):
		return
	for need: String in research.techs[id].needs:
		_with_needs(need, research, out)
	out[id] = true


## How many years a country is ahead of the world (or behind: below 0).
static func years_ahead(start: Dictionary, c: Country) -> float:
	var history: Dictionary = data().history
	if year_of(start) < 1901.0:
		return 0.0
	if MapPlan.is_earth():
		return float(history.most_ahead) - float(history.earth_behind) * (1.0 - c.technology)
	return maxf(-float(history.most_behind), float(history.most_ahead) - float(history.per_war_year) * war_years(start, c))


## Years of war that a country still feels at that date.
static func war_years(start: Dictionary, c: Country) -> float:
	var now := year_of(start)
	var years := 0.0
	for war: Dictionary in wars_before(start, c):
		years += minf(now, float(war.to)) - maxf(now - float(data().history.remembered), float(war.from))
	return years


## The wars a country fought in the years it still remembers.
static func wars_before(start: Dictionary, c: Country) -> Array:
	var now := year_of(start)
	return (data().history.wars as Array).filter(func(war: Dictionary) -> bool:
			return c.name in war.countries and float(war.from) + 1.0 <= now and float(war.to) > now - float(data().history.remembered))


## What a country discovered before the rest of the world, at that date.
static func breakthroughs(start: Dictionary, research: Research, c: Country) -> Array[String]:
	var out: Array[String] = []
	var own: Dictionary = data().history.breakthroughs.get(c.name, {})
	for id: String in own:
		if float(own[id]) <= year_of(start) and float(research.techs[id].year) > year_of(start):
			out.append(id)
	return out


## How many times as many people as in 1900 live [in the countryside, in the old cities].
static func growth_at(start: Dictionary) -> Array[float]:
	if MapPlan.is_earth():
		return [1.0, 1.0]  # the map has the people of the date already (see Nations)
	var year := year_of(start)
	var years: Array = data().growth.keys()
	var last: Array = data().growth[years[0]]
	for i in range(1, years.size()):
		var from := float(years[i - 1])
		var next: Array = data().growth[years[i]]
		if year < float(years[i]):
			var share := maxf(0.0, (year - from) / (float(years[i]) - from))
			return [lerpf(last[0], next[0], share), lerpf(last[1], next[1], share)]
		last = next
	return [float(last[0]), float(last[1])]


## The army of a country at that date, for the start screen: line of units ->
## [newest model, how many]. Installations are under their own kind.
static func army_at(start: Dictionary, side: int, army: Army, economy: Economy, politics: PoliticalMap) -> Dictionary:
	var known := known_at(start, economy.research, politics.countries[side])
	var out := {}
	for u in army.units:
		if u.side == side and (u.kind != "balloon" or _balloons(start)):
			var line := u.line if u.mobile or u.fixed else u.kind
			if not out.has(line):
				out[line] = [u.kind if not u.mobile else _newest(line, known, economy), 0]
			out[line][1] += 1
	for line: String in _extra(out.get("infantry", ["", 0])[1]):
		var model := _newest(line, known, economy)
		if model != "":
			out[line] = [model, _extra(out.infantry[1])[line]]
	var newest := func(line: String) -> String: return _newest(line, known, economy)
	var fleet := army.navy.fleet_at_start(side)
	for line: String in fleet:
		var model := _newest(line, known, economy)
		if model == "" or fleet[line] == 0:
			continue
		out[line] = [model, fleet[line]]
		for aircraft in army.navy.deck_crew(model, newest):
			var sort := economy.production.line_of(aircraft)
			out[sort] = [aircraft, out.get(sort, ["", 0])[1] + fleet[line]]
	return out


## Units that come on top of the army of 1900, if the country can make them.
static func _extra(infantry: int) -> Dictionary:
	var out := {"tank": maxi(1, ceili(infantry * float(data().tanks)))}
	for line: String in data().aircraft:
		out[line] = int(data().aircraft[line])
	out["airdef"] = int(data().airdef)
	return out


static func _balloons(start: Dictionary) -> bool:
	return year_of(start) < float(data().balloons_until)


static func _newest(line: String, known: Dictionary, economy: Economy) -> String:
	var best := ""
	for kind: String in economy.production.unit_kinds("land") + economy.production.unit_kinds("air") + economy.production.unit_kinds("sea"):
		var needs := economy.research.needed_for("unit", kind)
		if economy.production.line_of(kind) == line and (needs == "" or known.has(needs)) \
				and (best == "" or economy.production.era_of(kind) > economy.production.era_of(best)):
			best = kind
	return best


## The buildings a country has at least in a year.
static func buildings_at(year: float) -> Dictionary:
	var out := {}
	for from: String in data().buildings:
		if float(from) <= year:
			out.merge(data().buildings[from], true)
	return out


## Bring the whole continent to this date. `parts` as in SaveGame.
static func apply(start: Dictionary, parts: Dictionary) -> void:
	var politics: PoliticalMap = parts.politics
	var economy: Economy = parts.economy
	var army: Army = parts.army
	var research := economy.research
	if year_of(start) < 1901.0:
		# The world as it was set up, and what a few countries know already.
		for c in politics.country_list():
			for id in breakthroughs(start, research, c):
				research.learn(c.id, id)
		research.look_at_world()
		army.navy.place_fleets(year_of(start))
	else:
		var before := {}
		for c in politics.country_list():
			before[c.id] = economy.of(c.id).gdp
			for id: String in known_at(start, research, c):
				# Oldest first, so that the needs of each are known already.
				for need in research.missing(c.id, id):
					research.learn(c.id, need)
				research.learn(c.id, id)
		research.look_at_world()
		var least := buildings_at(year_of(start))
		var growth := growth_at(start)
		economy.people.grow_to(growth[0], growth[1])
		for c in politics.country_list():
			economy.build_up(c.id, least)
		(parts.works as RoadWorks).at_once = MapPlan.is_earth()
		economy.people.fill_places()
		(parts.works as RoadWorks).bring_up_to_date()
		for c in politics.country_list():
			_arm(c, start, army, economy)
		army.navy.place_fleets(year_of(start))
		army.remove_dead()
		for c in politics.country_list():
			economy.personnel.fill_reserve(c.id)
			for i in 3:  # so that the numbers in the windows are right at once
				economy._tick(c.id)
			# As much money and goods for the size of the economy as in 1900.
			var bigger := maxf(1.0, economy.of(c.id).gdp / maxf(before[c.id], 1.0))
			var e := economy.of(c.id)
			e.treasury = float(economy.data.start.treasury) * bigger
			for k: String in economy.commodities:
				if k != "uran":
					e.stock[k] = float(economy.data.start.stock.get(k, economy.data.start.stock.default)) * bigger
	if parts.diplomacy.governments.data.size() > 0:
		(parts.diplomacy as Diplomacy).governments.begin(year_of(start))
	_set_mood(start, parts)


## The army of the time: new weapons, tanks, and an airfield with aircraft.
static func _arm(c: Country, start: Dictionary, army: Army, economy: Economy) -> void:
	var infantry: Array[Unit] = []
	for u in army.units:
		if u.side != c.id:
			continue
		if u.kind == "balloon" and not _balloons(start):
			u.alive = false
		elif u.mobile:
			army.types.equip(u, economy.production.newest(c.id, u.line))
			if u.line == "infantry":
				infantry.append(u)
	var fields := economy.production.places(c.id, "air")
	var extra := _extra(infantry.size())
	var towns := c.cities.duplicate()  # the capital first, then the biggest
	towns.sort_custom(func(a: City, b: City) -> bool: return a.population > b.population if a.is_capital == b.is_capital else a.is_capital)
	for line: String in extra:
		var model := economy.production.newest(c.id, line)
		if model == "":
			continue
		for i: int in extra[line]:
			if line == "tank":
				if not infantry.is_empty():
					army.add_beside(model, infantry[i % infantry.size()])
			elif line == "airdef":
				if i < towns.size():
					economy.place_installation(c.id, "aa_site", towns[i].position)
			elif not fields.is_empty():
				var field := fields[i % fields.size()]
				army.add_unit(model, c.id, field.position).base = field


## Friends and enemies, wars, money and prices of that moment.
static func _set_mood(start: Dictionary, parts: Dictionary) -> void:
	var politics: PoliticalMap = parts.politics
	var economy: Economy = parts.economy
	var diplomacy: Diplomacy = parts.diplomacy
	for c in politics.country_list():
		var e := economy.of(c.id)
		e.treasury *= float(start.get("treasury", 1.0))
		e.approval = float(start.get("approval", e.approval))
		for other in politics.country_list():
			if other.id > c.id and start.has("relations") and not MapPlan.is_earth():
				var wanted: float = start.relations[0 if other.bloc == c.bloc else 1]
				diplomacy.change_relations(c.id, other.id, wanted - diplomacy.relations(c.id, other.id))
	for k: String in economy.prices:
		economy.prices[k] *= float(start.get("prices", 1.0))
	if MapPlan.is_earth():
		for pair in Nations.pairs(politics, "wars"):
			diplomacy.is_already_at_war(pair.x, pair.y)
		diplomacy.wars_are_set()
	elif start.get("war", false):
		for a in politics.country_list():
			for b in politics.country_list():
				if a.bloc == "west" and b.bloc == "east":
					diplomacy.declare_war(a.id, b.id)
					var hatred: float = start.relations[1]
					diplomacy.change_relations(a.id, b.id, hatred - diplomacy.relations(a.id, b.id))
