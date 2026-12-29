## Writes data/continent.json: what the start screen shows of the continent
## (borders, towns, people, resources) without making the map. Run it again when
## the map, data/countries.json or the people at the start have changed
## (tests/test_starts.gd says so):
##   godot --headless --path . --script res://tools/make_atlas.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")


func _initialize() -> void:
	var out := contents()
	var file := FileAccess.open(Atlas.CONTINENT, FileAccess.WRITE)
	file.store_string(JSON.stringify(out, "\t") + "\n")
	file.close()
	print("%d countries, %d bytes" % [out.countries.size(), FileAccess.get_file_as_bytes(Atlas.CONTINENT).size()])
	quit()


static func contents() -> Dictionary:
	MapPlan.use(MapPlan.USUAL)
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var economy: Economy = game.parts.economy
	var out := {"_help": "Made by tools/make_atlas.gd: do not edit.", "hexes": HexGrid.COUNT,
			"owners": Marshalls.raw_to_base64(politics.owner.compress(FileAccess.COMPRESSION_DEFLATE)), "countries": []}
	var hexes := {}
	for h in HexGrid.COUNT:
		var side: int = politics.owner[h]
		for bit: int in [1, 2, 4, 16]:
			if side > 0 and world.hex_deposits[h] & bit:
				hexes[Vector2i(side, bit)] = hexes.get(Vector2i(side, bit), 0) + 1
	var list := politics.country_list()
	for c in list:
		var in_towns := 0.0
		var names := []
		var places := []
		for city in c.cities:
			in_towns += city.population
			names.append(city.name)
			places.append([snappedf(city.position.x, 0.1), snappedf(city.position.y, 0.1)])
		var rich := []
		for bit: int in [WorldMap.Deposit.COAL, WorldMap.Deposit.ORE, WorldMap.Deposit.OIL, WorldMap.Deposit.RUBBER]:
			var all := 0.0
			for other in list:
				all += hexes.get(Vector2i(other.id, bit), 0)
			var share: float = hexes.get(Vector2i(c.id, bit), 0) / maxf(1.0, all / list.size())
			if share > 0.0:
				rich.append("%s (%s)" % [String(WorldMap.DEPOSIT_NAMES[bit]).to_lower(), "rich" if share > 1.4 else "some" if share > 0.6 else "little"])
		out.countries.append({"area": snappedf(c.land * HexGrid.WIDTH * HexGrid.ROW_SPACING / 1.0e6, 0.0001), "island": c.island,
				"country_people": snappedf(economy.of(c.id).population - in_towns, 0.001), "town_people": snappedf(in_towns, 0.001),
				"neighbours": Array(politics.neighbours[c.id]), "towns": names, "places": places, "resources": rich})
	game.finish()
	return out
