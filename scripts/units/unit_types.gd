## UnitTypes: reads data/units.json, the kinds of units and their numbers.
class_name UnitTypes
extends RefCounted

const DATA_PATH := "res://data/units.json"

## kind -> the entry from the file (name, speed_kmh, sight_km, equipment...).
var kinds := {}
## Speed of troop trains, km/h.
var rail_speed_kmh := 30.0
## Troop transports between ports, km/h.
var ship_speed_kmh := 22.0
## How far a city sees, km.
var city_sight_km := 15.0
## Marching on a road is this many times faster than across open plains.
var road_bonus := 1.25
## Terrain name -> speed factor (1 = plains).
var terrain_speed := {}
## Combat rules (see the "_help" notes in data/units.json).
var terrain_defence := {}
var dug_in := 0.85
var fort_cover := 0.7
var fort_cover_km := 10.0
var capture_km := 10.0
var capture_blocked_km := 20.0
var repair_per_day := {"near_depot": 12.0, "in_supply": 3.0}
var repair_after_hours := 6.0
var depot_km := 40.0
var supply_km := 150.0

const _TERRAIN_KEYS := ["deep_sea", "shallow_sea", "beach", "plains", "forest", "hills",
		"mountains", "peaks"]


func load_data() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	kinds = data.kinds
	rail_speed_kmh = data.rail_speed_kmh
	ship_speed_kmh = data.ship_speed_kmh
	city_sight_km = data.city_sight_km
	road_bonus = data.road_bonus
	terrain_speed = data.terrain_speed
	terrain_defence = data.get("terrain_defence", {})
	dug_in = data.get("dug_in", dug_in)
	fort_cover = data.get("fort_cover", fort_cover)
	fort_cover_km = data.get("fort_cover_km", fort_cover_km)
	capture_km = data.get("capture_km", capture_km)
	capture_blocked_km = data.get("capture_blocked_km", capture_blocked_km)
	repair_per_day = data.get("repair_per_day", repair_per_day)
	repair_after_hours = data.get("repair_after_hours", repair_after_hours)
	depot_km = data.get("depot_km", depot_km)
	supply_km = data.get("supply_km", supply_km)


## Speed factor for a terrain kind (a WorldMap.Terrain value).
func terrain_factor(terrain: int) -> float:
	return terrain_speed.get(_TERRAIN_KEYS[terrain], 1.0)


## Damage factor for a unit standing in a terrain kind (1 = no cover).
func defence_factor(terrain: int) -> float:
	return terrain_defence.get(_TERRAIN_KEYS[terrain], 1.0)


## The equipment of a kind for a bloc ("west" or "east"): { name, specs }.
func equipment(kind: String, bloc: String) -> Dictionary:
	return kinds[kind].equipment.get(bloc, {})


## Make a new unit of a kind, filled in from the data file.
func make(kind: String, side: int, unit_name: String, at: Vector2) -> Unit:
	var u := Unit.new()
	var entry: Dictionary = kinds[kind]
	u.kind = kind
	u.side = side
	u.name = unit_name
	u.position = at
	u.home = at
	u.mobile = entry.get("mobile", false)
	u.speed_kmh = entry.get("speed_kmh", 0.0)
	u.sight_km = entry.get("sight_km", 0.0)
	u.range_km = entry.get("range_km", 0.0)
	u.damage_per_day = entry.get("damage_per_day", 0.0)
	u.fire_seconds = entry.get("fire_seconds", 0.0)
	u.splash_km = entry.get("splash_km", 0.0)
	u.captures = entry.get("captures", false)
	return u
