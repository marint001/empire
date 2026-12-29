## Checks the maps of data/maps.json that differ from the usual one in size, in
## the size of the hexes and in the number of countries: does the whole game
## work on them, and does the usual map come back unharmed?
##   godot --headless --path . --script res://tests/test_maps.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0


func _initialize() -> void:
	_check(MapPlan.current.id == MapPlan.USUAL, "without being asked, the game plays the usual map")
	var usual := [WorldMap.WIDTH_KM, WorldMap.IMAGE_WIDTH, WorldMap.IMAGE_HEIGHT, HexGrid.COLS, HexGrid.ROWS, HexGrid.COUNT,
			HexGrid.RADIUS, MovementGrid.COLS, MovementGrid.ROWS, MovementGrid.COUNT, Globe.WIDTH, Globe.HALF]
	for plan: Dictionary in MapPlan.list():
		_check(MapPlan.what_is_wrong(plan) == "", "%s: the numbers fit together" % plan.name)
	_check(MapPlan.what_is_wrong({"width_km": 5120, "hex_km": 9, "cell_km": 20, "pixels_per_km": 0.35, "repeat": 1}) != "",
			"a map whose ends do not meet is refused")
	# How big the armies of the first eight are on the usual map.
	var world := WorldMap.new()
	world.generate_now(true)
	var here := Game.new(world)
	var armies := _armies(here)
	print("      armies on the usual map: %s" % [armies])
	var headers := [_test_map("three", 24, 4.0, armies), _test_map("coarse", 8, 6.0, armies)]
	_check(MapPlan.use(MapPlan.USUAL), "back to the usual map")
	for header: Dictionary in headers:
		_check(SaveGame.why_not(header, here.parts) == "", "%s: a game saved there is offered here too" % header.map_id)
		var changed := header.duplicate()
		changed.map_id = MapPlan.USUAL
		_check(SaveGame.why_not(changed, here.parts) != "", "%s: but not as a game of this map" % header.map_id)
	here.finish()
	_check(usual == [WorldMap.WIDTH_KM, WorldMap.IMAGE_WIDTH, WorldMap.IMAGE_HEIGHT, HexGrid.COLS, HexGrid.ROWS, HexGrid.COUNT,
			HexGrid.RADIUS, MovementGrid.COLS, MovementGrid.ROWS, MovementGrid.COUNT, Globe.WIDTH, Globe.HALF],
			"all sizes are what the scripts say they are")
	print("%s" % ["All good." if _failed == 0 else "%d FAILED" % _failed])
	quit(mini(_failed, 1))


func _test_map(id: String, countries: int, hours: float, armies: PackedInt32Array) -> Dictionary:
	var began := Time.get_ticks_msec()
	_check(MapPlan.use(id), "%s: chosen" % id)
	_test_grids(id)
	var world := WorldMap.new()
	world.generate_now(true)
	var made := (Time.get_ticks_msec() - began) / 1000.0
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var army: Army = game.parts.army
	_check(world.heights.size() == WorldMap.IMAGE_WIDTH * WorldMap.IMAGE_HEIGHT and world.hex_land.size() == HexGrid.COUNT, "%s: the land is as big as the map" % id)
	_check(politics.country_list().size() == countries, "%s: %d countries" % [id, politics.country_list().size()])
	_check(politics.country_list().all(func(c: Country) -> bool: return c.land > 200 and politics.owner_of(c.capital_hex) == c.id),
			"%s: each has land, and its own capital" % id)
	_check(politics.country_list().all(func(c: Country) -> bool: return c.cities.size() >= 3), "%s: and towns" % id)
	var names := {}
	for c in politics.country_list():
		names[c.name] = true
	_check(names.size() == countries, "%s: no name is used twice" % id)
	var here := _armies(game)
	var good := true
	for i in here.size():
		good = good and absf(here[i] - armies[i % armies.size()]) <= 3 + armies[i % armies.size()] * 0.15
	_check(good, "%s: the armies are as big as on the usual map %s" % [id, here])
	_test_wars(id, politics)
	# The last two countries of the first continent that touch each other, and
	# the last two of all: where a table that is too small would mix them up.
	var pairs: Array[Vector2i] = []
	for a in politics.neighbours.size():
		for b in politics.neighbours[a]:
			if b > a:
				pairs.append(Vector2i(a, b))
	var last := pairs[-1]
	game.parts.diplomacy.declare_war(last.x, last.y)
	var soldiers := army.of_side(last.x).filter(func(u: Unit) -> bool: return u.mobile and u.domain == "land")
	var from: Vector2 = soldiers[0].position
	var goal: Vector2 = politics.countries[last.x].cities[1].position
	for u: Unit in soldiers:
		u.by_hand = true
	army.order_move(soldiers[0], goal)
	game.play(hours / 24.0)
	_check(Globe.distance(soldiers[0].position, from) > 1.0, "%s: units march (%.0f km in %d hours)" % [id,
			Globe.distance(soldiers[0].position, from), hours])
	_check(army.units.all(func(u: Unit) -> bool:
			return u.position.x >= 0.0 and u.position.x < WorldMap.WIDTH_KM), "%s: nobody has left the world" % id)
	# The library and the scripts must agree in which hex something is.
	var field := army.sync()
	_check(field != null and army.grid.owner.size() == MovementGrid.COUNT, "%s: the grid for routes has the right size" % id)
	var header := _test_save(id, game, world)
	game.finish()
	print("%s: map %.1f s, all %.1f s" % [id, made, (Time.get_ticks_msec() - began) / 1000.0])
	return header


func _armies(game: Object) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c: Country in game.parts.politics.country_list():
		out.append(game.parts.army.of_side(c.id).size())
	return out


func _test_grids(id: String) -> void:
	_check(is_equal_approx(HexGrid.COLS * HexGrid.WIDTH, WorldMap.WIDTH_KM) and is_equal_approx(MovementGrid.COLS * MovementGrid.CELL_KM, WorldMap.WIDTH_KM),
			"%s: hexes and cells go around the world exactly" % id)
	_check((HexGrid.ROWS - 1) * HexGrid.ROW_SPACING >= WorldMap.HEIGHT_KM and MovementGrid.ROWS * MovementGrid.CELL_KM >= WorldMap.HEIGHT_KM,
			"%s: and reach from north to south" % id)
	var good := true
	for h in range(0, HexGrid.COUNT, 997):
		var c := HexGrid.center(h)
		good = good and HexGrid.hex_at(c.x, c.y) == h
		for direction in 6:
			var n := HexGrid.neighbour(h, direction)
			good = good and (n < 0 or absf(Globe.distance(c, HexGrid.center(n)) - HexGrid.WIDTH) < 0.01)
	_check(good, "%s: each hex is where it should be, and its neighbours one hex away" % id)


func _test_wars(id: String, politics: PoliticalMap) -> void:
	var count := politics.countries.size()
	var good := true
	for a in range(1, count):
		for b in range(a + 1, count):
			politics.set_war(a, b, true)
			var at_war := 0
			for c in range(1, count):
				for d in range(1, count):
					at_war += 1 if politics.at_war(c, d) else 0
			good = good and at_war == 2 and politics.at_war(b, a)
			politics.set_war(a, b, false)
	_check(good, "%s: a war between two countries is between those two only" % id)


## A game saved on this map comes back.
func _test_save(id: String, game: Object, world: WorldMap) -> Dictionary:
	var header := {"version": SaveGame.VERSION}
	header.merge(SaveGame.contents(game.parts))
	_check(SaveGame.why_not(header, game.parts) == "", "%s: a game saved here can be loaded here" % id)
	var state := SaveGame.new(game.parts).pack()
	var other := Game.new(world)
	SaveGame.new(other.parts).unpack(state)
	_check(other.parts.politics.owner == game.parts.politics.owner and other.parts.army.units.size() == game.parts.army.units.size(),
			"%s: and is the same" % id)
	other.finish()
	return header


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1
