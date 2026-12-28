## Checks what UnitPainter puts on the map: which units become one picture, that
## every picture is on its hex at any zoom, that nothing hidden is drawn, and
## that thousands of units take next to no time. Also the pictures of towns. (How it looks: tests/shots.gd.)
##   godot --headless --path . --script res://tests/test_drawing.gd
extends SceneTree

const MIDDLE := Vector2(2300, 1100)

var world := WorldMap.new()
var politics := PoliticalMap.new()
var army := Army.new()
var rating: Rating
var painter := UnitPainter.new()
var rng := RandomNumberGenerator.new()
var _failed := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	_failed += int(not ok)


func _initialize() -> void:
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	rating = Rating.new(army)
	painter.setup(army.field, rating.native)
	rng.seed = 3
	_test_sheet()
	_test_stacks()
	_test_hidden()
	_test_join_of_map()
	_test_places()
	_test_towns()
	_test_crowd()
	_test_effects()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


## One frame. `delta`: seconds since the last one; long ones let pictures arrive
## where they glide to.
func _layout(zoom := 2.0, at := MIDDLE, delta := 10.0) -> void:
	army.sync()
	rating.refresh()
	painter.layout({"middle": at, "half": Vector2(800, 450), "zoom": zoom,
			"delta": delta, "share": 1.0, "now": army.time, "player": army.player})


func _paint(effects := []) -> PackedFloat32Array:
	return painter.paint({"origin": Vector2.ZERO, "stretch": 1.0, "pulse": 0.5}, effects)


func _clear() -> void:
	army.units.clear()
	army.units_changed()


func _put(kind: String, side: int, at: Vector2) -> Unit:
	var u := army.types.make(kind, side, "%s %d" % [kind, army.units.size()], at)
	u.previous_position = at
	u.id = army.units.size() + 1
	army.units.append(u)
	army.units_changed()
	return u


## The middle of the hex a point is in.
func _hex_of(p: Vector2) -> Vector2:
	return HexGrid.center(HexGrid.hex_at(p.x, p.y))


## How many different pictures the player's drawn units are in, and how many
## units these hold.
func _stacks_of(units: Array) -> Dictionary:
	var out := {}
	for u: Unit in units:
		if painter.is_drawn(u):
			var at := painter.drawn_at(u)
			out[at] = out.get(at, 0) + 1
	return out


func _test_sheet() -> void:
	var kinds := {}
	for kind: String in army.types.kinds:
		kinds[army.types.kinds[kind].get("picture", kind)] = true
	# (Not by its name: that would load UnitLayer before the autoloads.)
	var sheet: SubViewport = load("res://scripts/map/unit_sheet.gd").new(politics.country_list(), kinds.keys() + ["troop_ship"])
	var missing := []
	for kind: String in kinds:
		for bloc in ["west", "east"]:
			if not sheet.cells.has("%s %s" % [kind, bloc]):
				missing.append(kind)
	for c in politics.country_list():
		if not sheet.cells.has("flag %d" % c.id):
			missing.append(c.name)
	_check(missing.is_empty(), "every unit and every flag is on the sheet (%d pictures, %s)" % [sheet.cells.size(), sheet.size])
	_check(_is_tidy(sheet), "and none covers another")
	painter.set_sheet(sheet.cells)
	var colours := PackedColorArray()
	colours.resize(politics.countries.size())
	colours.fill(Color.WHITE)
	var blocs := PackedByteArray()
	blocs.resize(politics.countries.size())
	painter.set_countries(colours, colours, blocs)
	sheet.free()


## No picture covers another, and all of the sheet fits on a graphics card.
func _is_tidy(sheet: SubViewport) -> bool:
	var names: Array = sheet.cells.keys()
	var right := sheet.size.y <= 4096
	for i in names.size():
		var a: Rect2 = sheet.cells[names[i]][0]
		right = right and Rect2(0, 0, 1, 1).encloses(a)
		for k in range(i + 1, names.size()):
			right = right and not a.intersects(sheet.cells[names[k]][0])
	return right


func _test_stacks() -> void:
	_clear()
	var here := HexGrid.center(HexGrid.hex_at(MIDDLE.x, MIDDLE.y))
	var foot := _put("infantry", 1, here)
	var tank := _put("tank_main", 1, here + Vector2(2, 0))
	var plane := _put("fighter_jet", 1, here)
	var foe := _put("infantry", 2, here)
	foe.visible = true
	var fort := _put("fort", 1, here)
	_layout()
	_check(painter.stack_count() == 4, "in one hex: ground units, aircraft, an enemy and a fort are four pictures")
	_check(painter.stack_near(painter.drawn_at(foot), 2.0) == [foot, tank], "the two ground units are one picture")
	_check(painter.front_near(painter.drawn_at(foot), 2.0) == tank, "it shows the tank")
	var places := {}
	for u: Unit in [foot, plane, foe, fort]:
		places[painter.drawn_at(u)] = true
	_check(places.size() == 4 and places.keys().all(func(p: Vector2) -> bool: return HexGrid.hex_at(p.x, p.y) == HexGrid.hex_at(here.x, here.y)),
			"each has its own place, all inside the hex")
	_check(painter.units_in(Rect2(here - Vector2(100, 100), Vector2(200, 200)), 1).size() == 3, "a box around them holds the player's three field units")
	# Marching on together: over the edge of a hex they stay one picture.
	# (previous_position is where they were one tick ago.)
	foot.position.x += 6.0
	tank.position.x += 4.0
	_layout()
	_check(painter.drawn_at(foot) == painter.drawn_at(tank) and painter.drawn_at(foot) == foot.position,
			"on the march a stack stays together, and is drawn where it is")
	tank.position.x += 12.0
	_layout()
	_check(painter.drawn_at(foot) != painter.drawn_at(tank), "until they are too far apart")
	_paint()
	painter.set_chosen([foot])
	var names := painter.names(true, 100)
	_paint()
	var chosen := painter.names(false, 100)
	_check(names.size() == 2 * 5 and chosen.size() == 5 and chosen[0] == foot, "names where there is room for them, or only for the selected unit")
	painter.set_chosen([])


func _test_hidden() -> void:
	_clear()
	var foe := _put("infantry", 2, MIDDLE)
	var plane := _put("fighter_jet", 2, MIDDLE + Vector2(50, 0))
	var far := _put("infantry", 1, MIDDLE + Vector2(1000, 0))
	_layout()
	_check(painter.stack_count() == 0, "a foe that nobody sees is not drawn, nor what is far off the screen")
	foe.seen = true
	plane.seen = true
	foe.last_seen = MIDDLE + Vector2(-60, 0)
	_layout()
	_check(painter.stack_count() == 1 and painter.drawn_at(foe) == _hex_of(foe.last_seen), "once seen, it is drawn where that was (not an aircraft)")
	foe.visible = true
	_layout()
	_check(painter.drawn_at(foe) == _hex_of(foe.position) and not painter.is_drawn(far), "and where it is while somebody sees it")
	var other := UnitPainter.new()
	_check(not other.is_drawn(foe), "another painter has not drawn it")


func _test_join_of_map() -> void:
	_clear()
	var a := _put("infantry", 1, Vector2(5, 1000))
	var b := _put("infantry", 1, Vector2(Globe.WIDTH - 40, 1000))
	_layout(2.0, Vector2(Globe.WIDTH, 1000))
	_check(painter.is_drawn(a) and painter.is_drawn(b), "at the join of the map both sides are drawn")
	_check(painter.stack_near(Vector2(Globe.WIDTH - 1, 1000), 10.0) == [a], "and can be clicked across it")


## A front: every stack is on its hex, whatever the zoom, and nothing pushes it.
func _test_places() -> void:
	_clear()
	for i in 24:
		var at := _hex_of(MIDDLE + Vector2(10.0 * (i % 6), HexGrid.ROW_SPACING * (i / 6)))
		_put("infantry", 1 + (i / 6) % 2, at + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))).visible = true
	var right := true
	for zoom: float in [0.35, 1.0, 2.0, 6.0, 12.0]:
		_layout(zoom)
		for u in army.units:
			right = right and (not painter.is_drawn(u) or painter.drawn_at(u).distance_to(_hex_of(u.position)) < 0.01)
	_check(right, "units that stand are drawn in the middle of their hex, at any zoom")
	# Two enemies fight in one hex: side by side, the western one on the left.
	_clear()
	var here := _hex_of(MIDDLE)
	var mine := _put("infantry", 1, here + Vector2(1.5, 0))
	var foe := _put("infantry", 2, here - Vector2(1.5, 0))
	foe.visible = true
	_layout()
	_check(painter.drawn_at(foe).x < here.x - 2.0 and painter.drawn_at(mine).x > here.x + 2.0, "two enemies in one hex stand side by side")
	var before := painter.drawn_at(mine)
	_layout(5.0, MIDDLE + Vector2(20, 5), 0.0)
	_check(before.distance_to(painter.drawn_at(mine)) < 0.01, "moving the view and zooming moves nothing")
	# One leaves: the other glides to the middle, it does not jump.
	army.units.erase(foe)
	army.units_changed()
	_layout(5.0, MIDDLE, 0.02)
	var first := painter.drawn_at(mine).distance_to(before)
	_layout(5.0, MIDDLE, 10.0)
	_check(first > 0.0 and first < 1.5 and painter.drawn_at(mine).distance_to(here) < 0.01, "when one leaves, the other glides to the middle")
	# On a building or a town: on the lower half.
	painter.set_buildings(PackedVector2Array([here]))
	_layout()
	var beside := painter.drawn_at(mine)
	_check(beside.y > here.y + 1.0 and _hex_of(beside) == here, "a unit on a building leaves its upper half free")
	painter.set_buildings(PackedVector2Array())


func _test_towns() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var sheet: SubViewport = load("res://scripts/map/map_sheet.gd").new(economy.facilities.keys())
	_check(economy.facilities.keys().all(func(kind: String) -> bool: return sheet.cells.has(kind)) and _is_tidy(sheet), "all buildings and towns are on one sheet (%d pictures, %s)" % [sheet.cells.size(), sheet.size])
	sheet.free()
	var art: GDScript = load("res://scripts/map/town_art.gd")
	_check(art.class_of(6000.0) == 0 and art.class_of(20000.0) == 1 and art.class_of(2.0e6) == 4, "more people, a larger town")


func _test_crowd() -> void:
	_clear()
	for i in 4000:
		_put(["infantry", "cavalry", "artillery"][i % 3], 1, MIDDLE + Vector2(rng.randf_range(-450, 450), rng.randf_range(-450, 450)))
	_layout(1.0)
	var on_screen := army.units.filter(func(u: Unit) -> bool: return absf(u.position.y - MIDDLE.y) < 400.0)
	var hexes := {}
	for u: Unit in on_screen:
		hexes[HexGrid.hex_at(u.position.x, u.position.y)] = true
	_check(on_screen.all(painter.is_drawn) and _stacks_of(on_screen).size() == hexes.size(),
			"%d units in %d hexes are %d pictures" % [on_screen.size(), hexes.size(), _stacks_of(on_screen).size()])
	var one: Array = painter.stack_near(painter.drawn_at(on_screen[0]), 4.5)
	_check(on_screen[0] in one and one.all(func(u: Unit) -> bool: return _hex_of(u.position) == _hex_of(one[0].position)), "a click finds the units of one hex (%d)" % one.size())
	_layout(6.0)
	var numbers := _paint()
	var pictures := painter.names(true, 10000).size() / 5
	_check(numbers.size() % 16 == 0 and numbers.size() / 16 >= painter.used() and painter.used() > pictures * 8, "close by, %d pieces for %d pictures on the screen" % [painter.used(), pictures])
	painter.set_chosen(army.units)
	for zoom: float in [0.35, 1.0, 2.0, 4.0]:
		_layout(zoom)
		var t0 := Time.get_ticks_usec()
		for i in 20:
			_layout(zoom, MIDDLE, 0.01)
			_paint()
		var ms := (Time.get_ticks_usec() - t0) / 20000.0
		_check(ms < 8.0, "4,000 selected units at zoom %.2f: %.2f ms a frame" % [zoom, ms])
	painter.set_chosen([])


func _test_effects() -> void:
	_clear()
	var u := _put("infantry", 1, MIDDLE)
	_layout()
	_paint()
	var without := painter.used()
	var effects: Array = [
		{"kind": "tracer", "from": MIDDLE, "to": MIDDLE + Vector2(20, 0), "age": 0.0, "life": 0.5, "own": true, "a": u, "b": null},
		{"kind": "boom", "at": MIDDLE, "age": 0.0, "life": 1.2, "radius": 3.0},
		{"kind": "shell", "from": MIDDLE, "to": MIDDLE + Vector2(20, 0), "age": 0.0, "life": 2.0}]
	_paint(effects)
	_check(painter.used() == without + 5, "a shot is two pieces, an explosion two, a shell one")
	UnitPainter.age_effects(effects, 0.6)
	_check(effects.size() == 2 and is_equal_approx(effects[0].age, 0.6), "effects get older, and go when they are over")
