## MapPlan: which map is played, and how big it is.
##
## The maps are listed in data/maps.json. use() must be called before a WorldMap
## is made: it sets the size of every grid (WorldMap, HexGrid, MovementGrid,
## Globe) and of the shaders. Without it the game plays the first map, the
## continent, which is also what the sizes in those scripts say.
##
## The sizes are written in capitals like constants, because that is what they
## are during a game: only this script changes them.
class_name MapPlan

const DATA_PATH := "res://data/maps.json"
const USUAL := "continent"

static var _list := []

## The map in use: its entry in data/maps.json.
static var current: Dictionary = find(USUAL)


static func list() -> Array:
	if _list.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
			return []
		_list = parsed.maps
	return _list


## The map with this id ({} if there is none).
static func find(id: String) -> Dictionary:
	for each: Dictionary in list():
		if each.id == id:
			return each
	return {}


## Is it the real Earth (see Earth), not the made-up continent?
static func is_earth() -> bool:
	return current.get("land", "") == "earth"


## Play on this map from now on. False if there is no such map.
static func use(id: String) -> bool:
	var plan := find(id)
	var wrong := "there is no such map" if plan.is_empty() else what_is_wrong(plan)
	if wrong != "":
		push_error("Map \"%s\" in %s: %s" % [id, DATA_PATH, wrong])
		return false
	current = plan
	WorldMap.set_size(plan.width_km, plan.height_km, plan.pixels_per_km, int(plan.get("repeat", 1)))
	Globe.set_size(plan.width_km)
	HexGrid.set_size(plan.width_km, plan.height_km, plan.hex_km)
	MovementGrid.set_size(plan.width_km, plan.height_km, plan.cell_km)
	tell_shaders()
	return true


## Which map to set up when the game's scene starts ("": stay on this one).
static var wanted := ""


## Called by Main before anything else is made. "--map=three" on the command
## line begins on another map than the usual one.
static func use_wanted() -> bool:
	if wanted == "" and not _asked:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--map="):
				wanted = arg.trim_prefix("--map=")
		# The map that was played last time (but the tests always take the usual one).
		if wanted == "" and Engine.get_main_loop().get_script() == null and not find(GameSettings.last_map()).is_empty():
			wanted = GameSettings.last_map()
	_asked = true
	var id := wanted if wanted != "" else String(current.id)
	wanted = ""
	return use(id)


static var _asked := false


## Why a map cannot be played ("" if it can).
static func what_is_wrong(plan: Dictionary) -> String:
	for step: float in [plan.hex_km, plan.cell_km, 1.0 / float(plan.pixels_per_km)]:
		var many := float(plan.width_km) / step
		if absf(many - roundf(many)) > 0.0001:
			return "%s km around is not a whole number of steps of %s km" % [plan.width_km, step]
	if not plan.has("land") and float(plan.width_km) != WorldMap.CONTINENT_KM * int(plan.repeat):
		return "%d continents are %d km wide" % [plan.repeat, WorldMap.CONTINENT_KM * int(plan.repeat)]
	return ""


## The shaders that draw the hexes know the size too (shaders/hex.gdshaderinc).
static func tell_shaders() -> void:
	RenderingServer.global_shader_parameter_set("map_km", Vector2(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM))
	RenderingServer.global_shader_parameter_set("hex_grid", Vector2i(HexGrid.COLS, HexGrid.ROWS))
	RenderingServer.global_shader_parameter_set("hex_km", HexGrid.WIDTH)
