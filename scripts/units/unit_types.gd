## UnitTypes: reads data/units.json, the kinds of units and their numbers.
class_name UnitTypes
extends RefCounted

const DATA_PATH := "res://data/units.json"

## kind -> the entry from the file (name, speed_kmh, sight_km, equipment...).
var kinds := {}
## Troop transports between ports, km/h.
var ship_speed_kmh := 22.0
## How far a city sees, km.
var city_sight_km := 15.0
## Terrain name -> speed factor (1 = plains).
var terrain_speed := {}
## Combat rules (see the "_help" notes in data/units.json).
var terrain_defence := {}
var dug_in := 0.85
var retreating := 1.5
var in_battle_speed := 0.2
var fall_back_below := 25.0
var fort_cover := 0.7
var fort_cover_km := 10.0
var capture_km := 10.0
var capture_blocked_km := 20.0
var repair_per_day := {"near_depot": 12.0, "in_supply": 3.0}
var repair_after_hours := 6.0
var depot_km := 40.0
## Supply (see Supply): speed of supply wagons, and hours from a depot.
var wagon_kmh := 4.0
var supply_full_hours := 12.0
var supply_none_hours := 72.0
var refill_hours := 12.0
## Giving a unit a newer model: share of the new model's price, and days.
var refit := {"cost_share": 0.5, "days": 10.0}
## Men in a unit, for kinds that do not say so themselves (from data/population.json;
## set by Economy).
var men := {}
## Rules for aircraft (see AirForce).
var air := {}
## Rules for missiles against targets on the ground (see Missiles).
var missiles := {}
## Rules for warships (see Navy).
var navy := {}

const TERRAIN_KEYS := ["deep_sea", "shallow_sea", "beach", "plains", "forest", "hills",
		"mountains", "peaks", "desert", "jungle", "tundra", "ice"]


func load_data() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	kinds = data.kinds
	ship_speed_kmh = data.ship_speed_kmh
	city_sight_km = data.city_sight_km
	terrain_speed = data.terrain_speed
	terrain_defence = data.get("terrain_defence", {})
	dug_in = data.get("dug_in", dug_in)
	retreating = data.get("retreating", retreating)
	in_battle_speed = data.get("in_battle_speed", in_battle_speed)
	fall_back_below = data.get("fall_back_below", fall_back_below)
	fort_cover = data.get("fort_cover", fort_cover)
	fort_cover_km = data.get("fort_cover_km", fort_cover_km)
	capture_km = data.get("capture_km", capture_km)
	capture_blocked_km = data.get("capture_blocked_km", capture_blocked_km)
	repair_per_day = data.get("repair_per_day", repair_per_day)
	repair_after_hours = data.get("repair_after_hours", repair_after_hours)
	depot_km = data.get("depot_km", depot_km)
	wagon_kmh = data.get("wagon_kmh", wagon_kmh)
	supply_full_hours = data.get("supply_full_hours", supply_full_hours)
	supply_none_hours = data.get("supply_none_hours", supply_none_hours)
	refill_hours = data.get("refill_hours", refill_hours)
	refit = data.get("refit", refit)
	air = data.air
	missiles = data.missiles
	navy = data.navy


## Speed factor for a terrain kind (a WorldMap.Terrain value).
func terrain_factor(terrain: int) -> float:
	return terrain_speed.get(TERRAIN_KEYS[terrain], 1.0)


## Damage factor for a unit standing in a terrain kind (1 = no cover).
func defence_factor(terrain: int) -> float:
	return terrain_defence.get(TERRAIN_KEYS[terrain], 1.0)


## The equipment of a kind for a bloc ("west" or "east"): { name, specs }.
func equipment(kind: String, bloc: String) -> Dictionary:
	return kinds[kind].equipment.get(bloc, {})


## Make a new unit of a kind, filled in from the data file.
func make(kind: String, side: int, unit_name: String, at: Vector2) -> Unit:
	var u := Unit.new()
	u.side = side
	u.name = unit_name
	u.position = at
	u.home = at
	u.garrison = at
	equip(u, kind)
	return u


## Fill in a unit's numbers from the data file: a new unit, or one that gets
## newer weapons.
func equip(u: Unit, kind: String) -> void:
	var entry: Dictionary = kinds[kind]
	u.kind = kind
	u.line = entry.get("line", kind)
	u.picture = entry.get("picture", kind)
	u.mobile = entry.get("mobile", false) and not u.fixed
	u.speed_kmh = entry.get("speed_kmh", 0.0)
	u.sight_km = entry.get("sight_km", 0.0)
	u.range_km = entry.get("range_km", 0.0)
	u.damage_per_day = entry.get("damage_per_day", 0.0)
	u.damage_hard = entry.get("damage_hard", 0.0)
	u.armour = entry.get("armour", 0.0)
	u.defence = entry.get("defence", 1.0)
	u.fire_seconds = entry.get("fire_seconds", 0.0)
	u.splash_km = entry.get("splash_km", 0.0)
	u.captures = entry.get("captures", false)
	u.damage_air = entry.get("damage_air", 0.0)
	u.bomb = entry.get("bomb", 0.0)
	u.range_air_km = entry.get("range_air_km", 0.0)
	u.missile_km = entry.get("missile_km", 0.0)
	u.strike_km = entry.get("strike_km", 0.0)
	u.radar_km = entry.get("radar_km", 0.0)
	u.domain = entry.get("domain", "land")
	u.ammo_days = entry.get("ammo_days", 0.0)
	u.ammo_goods = entry.get("ammo_goods", 0.0)
	u.fuel_km = entry.get("fuel_km", 0.0)
	u.fuel_goods = entry.get("fuel_goods", 0.0)
	u.men = entry.get("men", men.get(kind, 0.0))
