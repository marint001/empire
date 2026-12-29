## UnitLayer: draws units and installations, their routes, and the selection.
##
## Units are small pictures (see UnitArt): riflemen for infantry, a horse and
## rider for cavalry, a field gun for artillery, a star fort, and a tethered
## balloon. Each flies its country's flag and stands on an oval that says whose
## side it is on: blue for the player's, red for a country at war with the
## player, grey for the others.
##
## Units that stand still are drawn on their hex, at any zoom; nothing pushes
## them aside. Units of one country in the same hex are one picture (a stack);
## when others are in the hex too, each has its own place in it. Close by, the
## picture fills the hex, with a label under it: the flag and a strength bar for
## each unit. Zoomed out it shrinks with the map, until only a plate with the
## flag is left, thicker when more units stand there.
##
## Aircraft at their airfield are a stack of their own; in the air each group is
## drawn a little above its oval, with a shadow. The ring around the airfield of
## selected aircraft shows how far they can work.
##
## Other countries' units show only while the player's sensors see them, and
## faded where they were last seen. Installations are always known.
##
## Late in a game there are thousands of units. So this script does not draw
## them one by one: UnitPainter (C++, native/src/unit_painter.h) works out which
## pictures there are and what they are made of, all of it parts of one big
## picture (UnitSheet), and the graphics card draws them with one command.
class_name UnitLayer
extends Node2D

const SELECT := Color(1, 1, 1, 0.95)
const ROUTE := Color(0.5, 0.85, 1.0, 0.85)
const OUTLINE := Color(0.06, 0.06, 0.07, 0.9)
const TEXT := Color(0.95, 0.95, 0.92)
const OWN := Color(0.3, 0.78, 1.0)
const ENEMY := Color(1.0, 0.25, 0.2)
const NEUTRAL := Color(0.82, 0.82, 0.78)
## Zoomed in further than this, every picture has its name under it; before
## that only those of selected units, for a name is wider than a hex.
const NAME_ZOOM := 9.0
const MOST_NAMES := 150
## A click finds a picture this close to it: about half a hex, in km, but when
## zoomed out at least so many screen pixels.
const REACH_KM := 4.5
const REACH_PIXELS := 12.0
## At most so many selected units show how long their march takes, and at most
## so many the range of their guns or missiles.
const MOST_MARCHES := 30
const MOST_SKIES := 60
## How many numbers UnitPainter gives for each piece.
const PIECE := 16

var army: Army:
	set(value):
		army = value
		painter.setup(army.field)
var politics: PoliticalMap
## For the effects of combat (rifle fire, shells, explosions).
var combat: Combat
## Knows where the buildings are.
var economy: Economy
## The selected units. (Always give it a new list, never change the old one.)
var selected: Array[Unit] = []:
	set(value):
		selected = value
		painter.set_chosen(value)
		_find_ranges()
## Works out what to draw, and answers where things are drawn.
var painter := UnitPainter.new()

var _zoom := 1.0
var _sheet: UnitSheet
var _pieces := MultiMeshInstance2D.new()
# The texts, on top of the pictures.
var _words := Node2D.new()
# Which wars and which player the colours of the ovals are for.
var _told_wars := -1
var _told_player := -1
# Real seconds until the buildings and ranges are looked up again.
var _look_timer := 0.0
# Selected air-defence units, and for the airfields of selected aircraft how
# far these can work: Facility -> km.
var _skies: Array[Unit] = []
var _ranges := {}
# Selected launchers and radar stations: their reach is shown too.
var _reaches: Array[Unit] = []
# Selected ships: how far their guns or missiles reach.
var _guns: Array[Unit] = []


func _ready() -> void:
	# A piece is a square from (0, 0) to (1, 1), stretched to where it belongs.
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_TEX_UV] = corners
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var square := ArrayMesh.new()
	square.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_2D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = square
	# Godot need not look at every piece to see where they are: all over the map.
	many.custom_aabb = AABB(Vector3.ZERO, Vector3(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM, 1.0))
	_pieces.multimesh = many
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/pieces.gdshader")
	_pieces.material = look
	_pieces.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_pieces)
	add_child(_words)
	_words.draw.connect(_draw_words)


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _process(delta: float) -> void:
	if army == null:
		return
	if _sheet == null:
		_make_sheet()
	if combat != null and not GameClock.paused:
		UnitPainter.age_effects(combat.effects, delta)
	layout(delta)
	queue_redraw()  # units move every frame
	_words.queue_redraw()  # (after it, for it needs what that works out)


## Blue for the player's side, red for its enemies, grey for the rest.
func side_colour(side: int) -> Color:
	if side == army.player:
		return OWN
	return ENEMY if politics.at_war(army.player, side) else NEUTRAL


## Work out what is drawn as one picture, and where.
func layout(delta: float) -> void:
	army.sync()
	if _told_wars != politics.wars_version or _told_player != army.player:
		_told_wars = politics.wars_version
		_told_player = army.player
		_tell_colours()
	_look_timer -= delta
	if _look_timer <= 0.0:
		_look_timer = 0.5
		_find_ranges()
		if economy != null:  # units leave buildings and towns free to be seen
			var at := PackedVector2Array()
			for f in economy.facilities:
				at.append(f.position)
			for city in politics.cities:
				at.append(city.position)
			painter.set_buildings(at)
	var half := get_viewport_rect().size / 2.0
	painter.layout({"middle": get_viewport().get_canvas_transform().affine_inverse() * half, "half": half,
			"zoom": _zoom, "delta": delta, "turning": _turning(delta), "share": army.tick_share(), "now": army.time, "player": army.player})


## How far aircraft that hold or fight fly round, in seconds. This is only drawn,
## in real time: at 100x they do not whirl about, just a little quicker.
func _turning(delta: float) -> float:
	return 0.0 if GameClock.paused else delta * minf(pow(GameClock.speed, 0.3), 2.2)


func _tell_colours() -> void:
	var colours := PackedColorArray()
	var sides := PackedColorArray()
	var blocs := PackedByteArray()
	for side in politics.countries.size():
		var c := politics.countries[side]
		colours.append(c.colour if c != null else Color.WHITE)
		sides.append(side_colour(side) if c != null else NEUTRAL)
		blocs.append(int(c != null and c.bloc == "east"))
	painter.set_countries(colours, sides, blocs)


func _make_sheet() -> void:
	var kinds := {"troop_ship": true}
	for kind: String in army.types.kinds:
		kinds[army.types.kinds[kind].get("picture", kind)] = true
	_sheet = UnitSheet.new(politics.countries.slice(1), kinds.keys())
	_sheet.finished.connect(func() -> void: _pieces.texture = _sheet.texture)
	painter.set_sheet(_sheet.cells)
	add_child(_sheet)


## How far the selected aircraft can work from their airfields, and which
## selected units defend the sky.
func _find_ranges() -> void:
	_skies = []
	_ranges = {}
	_reaches = []
	_guns = []
	for u in selected:
		if u.domain == "sea" and _guns.size() < MOST_SKIES:
			_guns.append(u)
		if (u.strike_km > 0.0 or u.radar_km > 0.0) and _reaches.size() < MOST_SKIES:
			_reaches.append(u)
		if u.range_air_km > 0.0 and _skies.size() < MOST_SKIES:
			_skies.append(u)
		if u.domain == "air" and u.side == army.player and u.base != null:
			_ranges[u.base] = maxf(_ranges.get(u.base, 0.0), army.air.radius_km(u))


func _draw() -> void:
	if army == null:
		return
	for u in _skies:
		draw_arc(drawn_at(u), u.range_air_km, 0, TAU, 96, Color(1.0, 0.8, 0.35, 0.7), 1.5 / _zoom)
	for u in _reaches:
		if u.strike_km > 0.0:
			draw_arc(drawn_at(u), u.strike_km, 0, TAU, 160, Color(1.0, 0.5, 0.35, 0.75), 1.5 / _zoom)
		else:
			draw_arc(drawn_at(u), u.radar_km, 0, TAU, 160, Color(0.45, 0.9, 0.85, 0.7), 1.5 / _zoom)
	for u in _guns:
		var arms := army.navy.arms(u.kind)
		for km: float in [arms.guns_km, arms.sea_missile_km]:
			if km > 0.0:
				draw_arc(drawn_at(u), km, 0, TAU, 96, Color(1.0, 0.45, 0.35, 0.7), 1.5 / _zoom)
	for f: Facility in _ranges:
		draw_arc(f.position, _ranges[f], 0, TAU, 128, Color(ROUTE, 0.6), 1.5 / _zoom)
	# All pictures, routes and effects of combat, in one go.
	var numbers := painter.paint({"origin": get_viewport().get_canvas_transform().origin,
			"stretch": get_viewport().get_final_transform().get_scale().x,
			"pulse": 0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)}, combat.effects if combat != null else [])
	var many := _pieces.multimesh
	if many.instance_count != numbers.size() / PIECE:
		many.instance_count = numbers.size() / PIECE
	many.buffer = numbers
	many.visible_instance_count = painter.used()
	_pieces.visible = _pieces.texture != null and painter.used() > 0


## The names under the pictures, and the travel time at the end of the
## selected units' routes.
func _draw_words() -> void:
	if army == null:
		return
	var font := ThemeDB.fallback_font
	var screen := Vector2.ONE / _zoom
	var names := painter.names(_zoom > NAME_ZOOM, MOST_NAMES)
	for i in range(0, names.size(), 5):
		var u: Unit = names[i]
		var label := u.name if names[i + 1] == 1 else "%s + %d" % [u.name, names[i + 1] - 1]
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		_words.draw_set_transform(names[i + 2], 0.0, screen)
		var where := Vector2(-w / 2.0, names[i + 3] + 14.0)
		_words.draw_string_outline(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, OUTLINE)
		_words.draw_string(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SELECT if names[i + 4] else TEXT)
	var marches := 0
	for u in selected:
		if marches >= MOST_MARCHES:
			break
		if u.side != army.player:
			continue
		var path := u.path
		if path.is_empty():
			continue
		marches += 1
		var km := Globe.distance(u.position, path[0])
		for i in path.size() - 1:
			km += Globe.distance(path[i], path[i + 1])
		var text := "%d km · about %s" % [km, format_hours(army.hours_left(u))]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_words.draw_set_transform(path[-1], 0.0, screen)
		_words.draw_string_outline(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, OUTLINE)
		_words.draw_string(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ROUTE.lightened(0.5))


## Where a unit is drawn this frame: its place in its hex, or where it marches.
func drawn_at(u: Unit) -> Vector2:
	return painter.drawn_at(u)


## The units of the picture at a map point (empty if there is none). Field units
## win over installations beside them.
func stack_near(p: Vector2) -> Array[Unit]:
	var out: Array[Unit] = []
	out.assign(painter.stack_near(p, _reach()))
	return out


## The unit whose picture is at a map point, or null.
func unit_near(p: Vector2) -> Unit:
	return painter.front_near(p, _reach())


func _reach() -> float:
	return maxf(REACH_KM, REACH_PIXELS / _zoom)


## The player's field units drawn inside a rectangle of the map.
func own_units_in(area: Rect2) -> Array[Unit]:
	var out: Array[Unit] = []
	out.assign(painter.units_in(area, army.player))
	return out


## Game hours as "2 d 5 h", "5 h 20 min" or "40 min" (the prototype's fmtDur).
static func format_hours(hours: float) -> String:
	return Words.duration(hours)
