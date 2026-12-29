## SaveGame: writes a whole game to a file, and brings it back.
##
## How it works: instead of listing every number of the game here, this script
## walks through the objects of the simulation (countries, units, buildings...)
## and writes down all their variables by itself. So a variable that is added
## to the game later is saved without any change here. What is NOT saved is
## listed in SKIP: things that never change (the land, the data files) and
## things that can be worked out again (tables for route finding).
##
## Objects point at each other: a unit at its target, a village at its
## buildings. Each object is written once and gets a number, and wherever it is
## used only that number is written.
##
## Loading: Main sets up a fresh game first (about a second), and then unpack()
## replaces everything that has changed since.
##
## A file is a header (country, date... see Main) that the list of saved games
## can read quickly, and then the game itself, compressed.
class_name SaveGame
extends RefCounted

## Raise this when old files can no longer be read.
const VERSION := 1
const MAGIC := "EMPIRE SAVE"
const EXTENSION := ".save"
const AUTOSAVES := 3
const AUTOSAVE_NAME := "Autosave"

## Kinds of objects that a save file can hold, made anew when it is loaded.
static var KINDS := {"Unit": Unit, "City": City, "Facility": Facility,
		"CountryEconomy": CountryEconomy, "Place": Population.Place,
		"Link": RoadNetwork.Link, "Project": RoadWorks.Project}

## Variables that are not saved, by the part of the game they belong to
## ("*": none of them are).
const SKIP := {
	"world": ["*"], "types": ["*"], "grid": ["*"], "pathfinder": ["*"],
	"politics": ["people_on_land", "people_at_start", "_towns", "_towns_version", "_island", "_island_size", "_island_middle", "_living"],
	"country": ["name", "code", "wealth", "technology", "area", "colour", "bloc", "island", "flag", "town_names", "birth"],
	"army": ["_cost_tables", "_paces", "_road_bonus", "_rail_paces", "_links", "_ways", "_changed_cells", "field",
			"_by_side", "_by_side_count", "_told_units", "_told_wars", "_told_cities",
			"_aircraft", "_aircraft_count", "_aircraft_by_side", "_ships", "_ships_count", "_ships_by_side", "_late_cells"],
	"works": ["at_once", "_new_towns"],
	"roads": ["data", "_noise", "_river_pieces", "_costs", "_costs_of", "_by_terrain", "_even", "_closed"],
	"sea_lanes": ["links", "lanes", "_tasks"],
	"combat": ["effects", "_pocket_task", "_pocket_result", "_pocket_known"],
	"diplomacy": ["data"],
	"affairs": ["_data"],
	"governments": ["data", "_bonuses"],
	"alliances": ["_data"],
	"new_countries": ["_data", "_parts"],
	"army_ai": ["_sent",
			"_goals_known", "_goal_units", "_goal_units_at", "_goal_cities", "_goal_zones", "_zone_units", "_zone_units_at", "_zone_cities", "_spearheads"],
	"economy": ["speaker", "data", "commodities", "names", "base_prices", "untradeable", "kinds", "_open_sea", "_standing", "_standing_at", "_rows", "_usual", "_by_side", "_by_side_count", "_upkeeps"],
	"people": ["data", "_by_side", "_by_side_at", "_names", "_real_names", "_squares", "_hexes"],
	"research": ["data", "techs", "_brought_by", "_tab_of", "_chains", "open_techs"],
	"waters": ["_coast", "_band"],
	"theaters": ["zone_of_hex", "zones", "theaters", "_field", "_piece", "_piece_size", "_today"],
	"supply": ["_tasks"],
	"air": ["_rules", "_shown", "_whole"],
	"missiles": ["_rules", "_close"],
	"navy": ["_rules", "_arms", "_open", "_ocean", "_rivers", "_rivers_known", "_nothing", "_powers", "_powers_at"],
}

## Where the files are (the tests use another folder). On Windows this is
## %APPDATA%\Godot\app_userdata\Empire (working title)\saves
static var folder := "user://saves"
## The game that Main loads when it starts next: { "header", "state" }.
static var to_load := {}
static var _variables_of := {}

## What went wrong in pack() or unpack(), for the tests and the log.
var problems := PackedStringArray()

# Name -> object, for the parts of the game that always exist, and back.
var _parts := {}
var _name_of := {}
# While packing: object -> number, and the objects still to write down.
var _numbers := {}
var _waiting: Array = []
# While unpacking: the objects made anew, by number.
var _objects: Array = []


## parts: "world", "politics", "army", "combat", "diplomacy", "army_ai",
## "economy", "supply" and "works", all set up.
func _init(parts: Dictionary) -> void:
	_parts = parts.duplicate()
	var army: Army = parts.army
	var economy: Economy = parts.economy
	_parts.merge({"types": army.types, "grid": army.grid, "pathfinder": army.pathfinder,
			"roads": army.roads, "sea_lanes": army.sea_lanes, "alerts": (parts.army_ai as ArmyAI).alerts,
			"cheats": army.cheats, "theaters": (parts.army_ai as ArmyAI).alerts.theaters,
			"people": economy.people, "production": economy.production, "affairs": (parts.diplomacy as Diplomacy).affairs,
			"governments": (parts.diplomacy as Diplomacy).governments, "alliances": (parts.diplomacy as Diplomacy).alliances,
			"new_countries": (parts.diplomacy as Diplomacy).new_countries,
			"waters": (parts.politics as PoliticalMap).waters,
			"personnel": economy.personnel, "research": economy.research, "air": army.air, "navy": army.navy,
			"missiles": (parts.combat as Combat).missiles})
	for c: Country in (parts.politics as PoliticalMap).countries:
		_parts["country %d" % c.id] = c
	for part: String in _parts:
		_name_of[_parts[part]] = part


# ---------------------------------------------------------------- the whole game

## Everything that has to be saved, as plain data.
func pack() -> Dictionary:
	# Let the work on other threads finish, so that nothing is half done.
	(_parts.army_ai as ArmyAI).finish_thinking()
	(_parts.combat as Combat).finish()
	(_parts.supply as Supply).finish()
	(_parts.army as Army).take_new_ports(true)
	(_parts.army as Army).pathfinder.wait_all()
	(_parts.army as Army).collect_routes()
	(_parts.combat as Combat).before_saving()
	problems.clear()
	_numbers = {}
	_waiting = []
	var parts := {}
	for part: String in _parts:
		parts[part] = _write_object(_parts[part], part.get_slice(" ", 0))
	# Writing one object can bring up others, until there are no new ones.
	var objects: Array = []
	while objects.size() < _waiting.size():
		var object: Object = _waiting[objects.size()]
		var kind := _kind_of(object)
		objects.append([kind, _write_object(object, kind)])
	_numbers = {}
	_waiting = []
	return {"parts": parts, "objects": objects}


## Put a saved game into the parts, which must have been set up just before.
func unpack(state: Dictionary) -> void:
	problems.clear()
	var economy: Economy = _parts.economy
	var fresh := economy.countries
	var fresh_prices := economy.prices
	_objects = []
	for entry: Array in state.objects:
		_objects.append(KINDS[entry[0]].new())
	for i in _objects.size():
		_read_object(_objects[i], state.objects[i][1], state.objects[i][0])
		if _objects[i] is Facility:
			# In older files "repeat" belonged to the building, not to each unit.
			var f: Facility = _objects[i]
			while f.repeats.size() < f.queue.size():
				f.repeats.append(state.objects[i][1].get("repeat", false))
				f.only_here.append(false)
		if _objects[i] is CountryEconomy and state.objects[i][1].get("research_auto", false):
			# In older files auto research was one switch, with a preference.
			var focus: String = state.objects[i][1].get("research_focus", "balanced")
			_objects[i].auto_research = {"technology": focus != "army", "units": focus != "economy"}
	for part: String in state.parts:
		if _parts.has(part):
			_read_object(_parts[part], state.parts[part], part.get_slice(" ", 0))
	_objects = []
	_work_out_the_rest()
	# Goods and taxes that did not exist yet when the game was saved.
	economy.prices.merge(fresh_prices)
	for id: int in economy.countries:
		var e: CountryEconomy = economy.countries[id]
		if not fresh.has(id):
			continue  # born since the start
		e.stock.merge(fresh[id].stock)
		e.taxes.merge(fresh[id].taxes)
		e.spending.merge(fresh[id].spending)


## What was left out of the file because it follows from the rest.
func _work_out_the_rest() -> void:
	var army: Army = _parts.army
	# The units' numbers come from data/units.json as it is now, so that
	# changes to it also count in games saved before.
	army.forget_told()
	(_parts.politics as PoliticalMap).forget_towns()
	(_parts.economy as Economy).people.forget_worked_out()
	(_parts.economy as Economy).buildings_changed()
	(_parts.combat as Combat).after_loading()
	(_parts.diplomacy as Diplomacy).governments.refresh()
	(_parts.diplomacy as Diplomacy).new_countries.after_loading()
	for u in army.units:
		army.types.equip(u, u.kind)
		u.look_at_base()
	army._paces.clear()
	army._road_bonus.clear()
	army.navy.after_loading()
	army.sea_lanes.reopen(army.grid, army.types.ship_speed_kmh)
	army._all_borders_changed()
	army.roads_built()
	army.take_new_ports(true)
	army.look_again()
	army.update_visibility()


## Take the parts of a finished game apart. They hold on to each other, and
## Godot only frees objects that nobody holds on to any more.
func let_go() -> void:
	for u: Unit in (_parts.army as Army).units:
		u.target = null
		u.old_target = null
		u.firing_at = null
		u.helping = null
		u.base = null
		if u.deck != null:
			u.deck.ship = null
			u.deck = null
		u.target_building = null
	for part: String in _parts:
		var object: Object = _parts[part]
		for property in object.get_property_list():
			if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.type == TYPE_OBJECT:
				object.set(property.name, null)
	_parts.clear()
	_name_of.clear()


# ---------------------------------------------------------------- objects and values

## The names of what is saved of an object. (Asking Godot takes a while, so for
## units and other things there are many of, this happens once for each kind.)
static func _variables(object: Object, kind: String) -> PackedStringArray:
	if KINDS.has(kind):
		if not _variables_of.has(kind):
			_variables_of[kind] = _find_variables(object, kind)
		return _variables_of[kind]
	return _find_variables(object, kind)


static func _find_variables(object: Object, kind: String) -> PackedStringArray:
	var out := PackedStringArray()
	var skip: Array = SKIP.get(kind, [])
	if "*" in skip:
		return out
	for property in object.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name not in skip:
			out.append(property.name)
	if object is UnitData:  # the part of a unit that is written in C++
		for property in ClassDB.class_get_property_list("UnitData", true):
			if property.usage & PROPERTY_USAGE_STORAGE and property.name not in skip:
				out.append(property.name)
	return out


func _write_object(object: Object, kind: String) -> Dictionary:
	var out := {}
	for variable in _variables(object, kind):
		var value: Variant = object.get(variable)
		var type := typeof(value)
		# (A number, a text, a place: most of what there is.)
		out[variable] = value if type < TYPE_RID or type > TYPE_ARRAY else _write(value, variable)
	return out


func _read_object(object: Object, saved: Dictionary, kind: String) -> void:
	for variable in _variables(object, kind):
		if not saved.has(variable):
			continue  # it did not exist yet: keep the value of a new game
		var value: Variant = _read(saved[variable])
		var now: Variant = object.get(variable)
		if now is Array and (now as Array).is_typed():
			# A list of units must become a list of units, not of just anything.
			var list := Array([], now.get_typed_builtin(), now.get_typed_class_name(), now.get_typed_script())
			list.assign(value)
			value = list
		object.set(variable, value)


static func _kind_of(object: Object) -> String:
	for kind: String in KINDS:
		if object.get_script() == KINDS[kind]:
			return kind
	return ""


## A value as plain data. Dictionaries in the result always stand for something
## else: {"part": name} and {"object": number} for objects, {"pairs": [key,
## value, key, value...]} for a dictionary, {"list": [kind, items]} for a list
## of one kind of object, {"dice": [seed, state]} for a random number generator.
func _write(value: Variant, where: String) -> Variant:
	var type := typeof(value)
	if type != TYPE_OBJECT and type < TYPE_RID or type > TYPE_ARRAY:
		return value  # a number, a text, a place: most of what there is
	match type:
		TYPE_OBJECT:
			if value == null:
				return null
			if _name_of.has(value):
				return {"part": _name_of[value]}
			if value is RandomNumberGenerator:
				return {"dice": [value.seed, value.state]}
			if _numbers.has(value):
				return {"object": _numbers[value]}
			if _kind_of(value) == "":
				_problem("%s holds something that cannot be saved: %s" % [where, value])
				return null
			_numbers[value] = _waiting.size()
			_waiting.append(value)
			return {"object": _numbers[value]}
		TYPE_DICTIONARY:
			var pairs: Array = []
			for key: Variant in value:
				pairs.append(_write(key, where))
				pairs.append(_write(value[key], where))
			return {"pairs": pairs}
		TYPE_ARRAY:
			var items: Array = []
			for item: Variant in value:
				items.append(_write(item, where))
			var script: Variant = (value as Array).get_typed_script()
			for kind: String in KINDS:
				if script != null and script == KINDS[kind]:
					return {"list": [kind, items]}
			return items
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			_problem("%s cannot be saved" % where)
			return null
	return value


func _read(value: Variant) -> Variant:
	if value is Array:
		return (value as Array).map(_read)
	if value is not Dictionary:
		return value
	if value.has("part"):
		return _parts.get(value.part)
	if value.has("object"):
		return _objects[value.object]
	if value.has("dice"):
		var dice := RandomNumberGenerator.new()
		dice.seed = value.dice[0]
		dice.state = value.dice[1]
		return dice
	if value.has("list"):
		var list := Array([], TYPE_OBJECT, &"RefCounted", KINDS[value.list[0]])
		list.assign((value.list[1] as Array).map(_read))
		return list
	var out := {}
	var pairs: Array = value.pairs
	for i in range(0, pairs.size(), 2):
		out[_read(pairs[i])] = _read(pairs[i + 1])
	return out


func _problem(text: String) -> void:
	if text not in problems:
		problems.append(text)
		push_error("Saving: " + text)


# ---------------------------------------------------------------- files

## Write a game to a file. Returns "" or what went wrong.
static func write(path: String, header: Dictionary, state: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# First to another file: if something goes wrong half-way (the power fails,
	# the disk is full), the older save is still there.
	var unfinished := path + ".part"
	var f := FileAccess.open(unfinished, FileAccess.WRITE)
	if f == null:
		return error_string(FileAccess.get_open_error())
	var bytes := var_to_bytes(state)
	var packed := bytes.compress(FileAccess.COMPRESSION_ZSTD)
	f.store_pascal_string(MAGIC)
	f.store_32(VERSION)
	f.store_var(header)
	f.store_64(bytes.size())
	f.store_64(packed.size())
	f.store_buffer(packed)
	var failed := f.get_error()
	f.close()
	if failed == OK:
		failed = DirAccess.rename_absolute(unfinished, path)
	return "" if failed == OK else error_string(failed)


## The header of a file, with its "path" and "version" ({} if it is not a
## saved game).
static func read_header(path: String) -> Dictionary:
	var f := _open(path)
	return _header_from(f, path) if f != null else {}


## The game in a file ({} if it is damaged).
static func read_state(path: String) -> Dictionary:
	var f := _open(path)
	if f == null or _header_from(f, path).is_empty():
		return {}
	var size := f.get_64()
	var packed_size := f.get_64()
	if size <= 0 or size > 1 << 30 or packed_size != f.get_length() - f.get_position():
		return {}  # part of the file is missing
	var bytes := f.get_buffer(packed_size).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if bytes.size() != size:
		return {}
	var state: Variant = bytes_to_var(bytes)
	return state if state is Dictionary and state.has("parts") and state.has("objects") else {}


static func _open(path: String) -> FileAccess:
	var f := FileAccess.open(path, FileAccess.READ)
	# The length of the first word is looked at first: any other file could
	# claim to start with a word of a billion letters.
	if f == null or f.get_length() < 32 or f.get_32() != MAGIC.length():
		return null
	f.seek(0)
	return f if f.get_pascal_string() == MAGIC else null


static func _header_from(f: FileAccess, path: String) -> Dictionary:
	var version := f.get_32()
	var header: Variant = f.get_var()
	if header is not Dictionary:
		return {}
	header.version = version
	header.path = path
	return header


## The headers of all saved games, the newest first.
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(folder):
		return out
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(EXTENSION):
			var header := read_header(folder.path_join(file))
			if not header.is_empty():
				out.append(header)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.saved_at > b.saved_at)
	return out


## The file for a name the player typed ("" if nothing is left of the name).
static func path_for(title: String) -> String:
	var file := title.strip_edges().validate_filename().strip_edges()
	return folder.path_join(file.left(80) + EXTENSION) if file != "" else ""


## The file for the next automatic save: a free one, or else the oldest.
static func autosave_path() -> String:
	var oldest := ""
	var oldest_at := INF
	for i in range(1, AUTOSAVES + 1):
		var path := path_for("%s %d" % [AUTOSAVE_NAME, i])
		var header := read_header(path)
		if header.is_empty():
			return path
		if header.saved_at < oldest_at:
			oldest_at = header.saved_at
			oldest = path
	return oldest


## Why this game cannot be loaded now ("" if it can): the game may have
## changed since. `parts` as for _init().
static func why_not(header: Dictionary, parts: Dictionary) -> String:
	if header.version > VERSION:
		return "It was saved by a newer version of the game."
	if header.version < VERSION:
		return "It was saved by a version of the game that is too old."
	var plan := MapPlan.find(header.get("map_id", MapPlan.USUAL))
	if plan.is_empty() or header.map != (parts.world as WorldMap).file_name(plan, ""):
		return "The map has changed since it was saved."
	if header.countries != PoliticalMap.how_many(plan, header.get("start", "1900")) + 1:
		return "The countries have changed since it was saved."
	for pair: Array in [[header.units, (parts.army as Army).types.kinds],
			[header.buildings, (parts.economy as Economy).kinds],
			[header.techs, (parts.economy as Economy).research.techs]]:
		for kind: String in pair[0]:
			if not pair[1].has(kind):
				return "It uses \"%s\", which the game no longer has." % kind
	return ""


## The part of the header that why_not() checks.
static func contents(parts: Dictionary) -> Dictionary:
	var units := {}
	for u in (parts.army as Army).units:
		units[u.kind] = true
		if u.refit_to != "":
			units[u.refit_to] = true
	var buildings := {}
	var economy: Economy = parts.economy
	for f in economy.facilities:
		buildings[f.kind] = true
		for kind in f.queue:
			units[kind] = true
	var techs := {}
	for id: int in economy.countries:
		var e: CountryEconomy = economy.countries[id]
		techs.merge(e.known)
		for tech in e.research_queue:
			techs[tech] = true
	return {"map": (parts.world as WorldMap).file_name(MapPlan.current, ""), "map_id": MapPlan.current.id, "start": Nations.date, "countries": (parts.politics as PoliticalMap).countries.size(),
			"units": units.keys(), "buildings": buildings.keys(), "techs": techs.keys()}
