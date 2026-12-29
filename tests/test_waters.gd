## Tests for whose sea it is: territorial waters and economic zones with their
## real distances, waters that go with the coast, taking control of them, and
## ports that an enemy closes. Run with:
##   godot --headless --path . --script res://tests/test_waters.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0
var _said: Array[String] = []


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var army: Army = game.parts.army
	var waters := politics.waters
	army.message.connect(func(text: String, _tone: String) -> void: _said.append(text))
	_test_bands(world, politics, waters)
	_test_coast(politics, waters)
	_test_ports(game, politics, army, waters)
	game.finish()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _test_bands(world: WorldMap, politics: PoliticalMap, waters: Waters) -> void:
	_check(is_equal_approx(Waters.TERRITORIAL_KM, 22.224) and is_equal_approx(Waters.ECONOMIC_KM, 370.4),
			"12 and 200 nautical miles are %.1f and %.1f km" % [Waters.TERRITORIAL_KM, Waters.ECONOMIC_KM])
	# Compare some places at sea with a slow and simple search.
	var land := PackedInt32Array()
	for h in HexGrid.COUNT:
		if world.hex_land[h]:
			land.append(h)
	var wrong := 0
	var bands := {}
	for h in range(17, HexGrid.COUNT, 397):
		if world.hex_land[h]:
			wrong += int(waters.band(h) != Waters.Band.NONE or waters.holder(h) != 0)
			continue
		var best := INF
		for l in land:
			best = minf(best, Globe.distance(HexGrid.center(h), HexGrid.center(l)))
		var band := Waters.Band.TERRITORIAL if best <= Waters.TERRITORIAL_KM \
				else Waters.Band.ECONOMIC if best <= Waters.ECONOMIC_KM else Waters.Band.NONE
		bands[band] = bands.get(band, 0) + 1
		wrong += int(waters.band(h) != band)
		if band != Waters.Band.NONE:
			wrong += int(not is_equal_approx(Globe.distance(HexGrid.center(h), HexGrid.center(waters._coast[h])), best))
			wrong += int(waters.holder(h) != politics.owner[waters._coast[h]])
	_check(wrong == 0 and bands.size() >= 2, "every place at sea goes with its nearest coast: %s" % bands)
	for c in politics.country_list():
		var area := waters.area(c.id)
		_check(area[1] > area[0], "%s: %d km² of territorial waters, %d km² of economic zone" % [c.name, area[0], area[1]])


func _test_coast(politics: PoliticalMap, waters: Waters) -> void:
	var coast: int = Array(politics.hexes_of(1)).filter(func(h: int) -> bool: return not waters.before(h).is_empty())[0]
	var sea := waters.before(coast)
	var alike := range(HexGrid.COUNT).filter(func(h: int) -> bool: return waters._coast[h] == coast)
	_check(Array(sea) == alike, "all the sea that goes with a coast is found, and nothing else")
	politics.set_owner(coast, 2)
	_check(waters.holder(sea[0]) == 2, "whoever captures a coast has the waters in front of it")
	politics.set_owner(coast, 1)
	_check(waters.holder(sea[0]) == 1, "and loses them with it")


func _test_ports(game: Game, politics: PoliticalMap, army: Army, waters: Waters) -> void:
	# A country with two ports: can troops sail between them?
	var side := 0
	for c in politics.country_list():
		if army._lanes_for(c.id).values().any(func(l: Array) -> bool: return not l.is_empty()):
			side = c.id
			break
	army.player = side
	var foe := side % 8 + 1
	var port: Dictionary = army.sea_lanes.ports.filter(func(p: Dictionary) -> bool: return SeaLanes.holder(p) == side)[0]
	var near := waters.near(MovementGrid.centre(port.dock), Army.PORT_WATERS_KM)
	_check(near.size() > 3 and army.port_open(port), "a port with %d hexes of its own waters is open" % near.size())
	_check(waters.claim(foe, near) == near.size() and waters.holder(near[0]) == foe, "someone else takes these waters")
	_check("held by" in waters.describe(near[0]), "the map says so: %s" % waters.describe(near[0]))
	_check(army.port_open(port), "in peace the port stays open")
	(game.parts.diplomacy as Diplomacy).declare_war(foe, side)
	_check(not army.port_open(port) and not army._lanes_for(side).has(port.cell), "in a war the port is closed: no troops can sail")
	_check(_said.any(func(t: String) -> bool: return "no troops can sail" in t), "and the player is told")
	_check(waters.claim(side, PackedInt32Array([near[0]])) == 1 and army._lanes_for(side).has(port.cell),
			"a gap in the ring opens it again")
	_check(not waters.held.has(near[0]), "own waters are not 'held' but simply one's own")
	waters.claim(foe, near)
	# Saved games keep it.
	var saver := SaveGame.new(game.parts)
	var state := saver.pack()
	waters.held.clear()
	army.closed_ports.clear()
	saver.unpack(state)
	_check(waters.holder(near[0]) == foe and army.closed_ports.has(port.cell), "a saved game remembers it")
	(game.parts.diplomacy as Diplomacy).make_peace(foe, side)
	_check(waters.holder(near[0]) == side and army.port_open(port), "after the peace the waters are given back")
	_check(waters.claim(foe, PackedInt32Array([politics.capital_of(side).hex])) == 0, "land cannot be claimed as sea")


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failed += 1
