## FacilityLayer: draws the economy's buildings on the map, and the green
## hexes where a building may go while the player is placing one.
##
## Each building is a small badge drawn in code: a dark square with a border
## in its owner's colour and a symbol for its kind (wheat for a farm, a pit
## head for a mine, a derrick for an oil well, a chimney and lightning bolt
## for a power station...). Badges keep the same size on screen at any zoom.
## A building under construction is drawn faded, with a yellow progress bar; one
## that is training a unit for the player has a blue bar.
## Zoomed far out, buildings are just small dots, so the map stays readable;
## up close they are little pictures (BuildingArt) with their owner's flag.
class_name FacilityLayer
extends Node2D

## Badge size in screen pixels.
const SIZE := 15.0
## Below this zoom, buildings are dots.
const ICON_ZOOM := 0.7
## From this zoom on, buildings are pictures.
const PICTURE_ZOOM := 1.5
const GOOD := Color(0.5, 1.0, 0.5, 0.95)
const BAD := Color(1.0, 0.4, 0.35, 0.95)

var economy: Economy
var politics: PoliticalMap
var player := 1
## The kind being placed (a key of the economy's kinds), or "" when not placing.
var placing := ""
## The hex under the mouse while placing.
var hover_hex := -1

var _zoom := 1.0
var _redraw_timer := 0.0
# Draws the green hexes under the badges (see _ready).
var _highlight := HighlightHexes.new()


## The green hexes of placing mode, drawn once when placing starts (there can
## be thousands, so they are not redrawn every frame).
class HighlightHexes extends Node2D:
	var hexes := PackedInt32Array()
	var colour := Color(0.35, 0.9, 0.35, 0.32)

	func _draw() -> void:
		for h in hexes:
			draw_colored_polygon(HexGrid.corners(h), colour)


func _ready() -> void:
	_highlight.show_behind_parent = true
	add_child(_highlight)


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


## Start placing a building of this kind: show where it can go.
func start_placing(kind: String) -> void:
	placing = kind
	hover_hex = -1
	_highlight.hexes = economy.buildable_hexes(kind, player)
	_highlight.queue_redraw()
	queue_redraw()


func stop_placing() -> void:
	placing = ""
	_highlight.hexes = PackedInt32Array()
	_highlight.queue_redraw()
	queue_redraw()


## After a building is placed, its hex is taken: show the rest.
func refresh_placing() -> void:
	if placing != "":
		start_placing(placing)


func set_hover(at: Vector2) -> void:
	var h := HexGrid.hex_at(at.x, at.y)
	if h != hover_hex:
		hover_hex = h
		queue_redraw()


## The building drawn nearest this map point, if it is close enough to click.
func facility_near(at: Vector2) -> Facility:
	if economy == null:
		return null
	var best: Facility = null
	var best_d := (SIZE * 0.8 if _zoom < PICTURE_ZOOM else 20.0 * _picture_scale()) / _zoom
	for f in economy.facilities:
		var d := Globe.distance(f.position, at)
		if d < best_d:
			best_d = d
			best = f
	return best


func _picture_scale() -> float:
	return remap(clampf(_zoom, PICTURE_ZOOM, 4.0), PICTURE_ZOOM, 4.0, 0.62, 1.3)


## A building up close: its picture, and its owner's flag beside it.
func _picture(f: Facility, screen: float) -> void:
	var alpha := 1.0 if f.done else 0.5
	draw_set_transform(f.position, 0.0, Vector2.ONE * screen * _picture_scale())
	BuildingArt.draw(self, f.kind, alpha)
	draw_rect(Rect2(20.4, -8.6, 11.7, 8.2), Color(0.06, 0.06, 0.07, 0.9 * alpha))
	draw_texture_rect(Flags.of(politics.countries[f.owner]), Rect2(21, -8, 10.5, 7), false, Color(1, 1, 1, alpha))


func _process(delta: float) -> void:
	# Construction progress and captures change slowly: a few redraws a second.
	_redraw_timer -= delta
	if _redraw_timer <= 0.0:
		_redraw_timer = 0.5
		queue_redraw()


func _draw() -> void:
	if economy == null:
		return
	var screen := 1.0 / _zoom
	# Pictures take more drawing, so only those on screen or a little outside it
	# (the map can move some way before the next redraw).
	var size := get_viewport_rect().size
	var middle := Globe.wrap(get_viewport().get_canvas_transform().affine_inverse() * (size / 2.0))
	var reach := (size / 2.0 + Vector2(500, 500)) / _zoom
	if _zoom < ICON_ZOOM:
		for f in economy.facilities:
			var colour: Color = politics.countries[f.owner].colour.lightened(0.25)
			colour.a = 1.0 if f.done else 0.5
			draw_circle(f.position, 2.2 * screen, Color(0, 0, 0, 0.7 * colour.a))
			draw_circle(f.position, 1.5 * screen, colour)
	else:
		for f in economy.facilities:
			var below := SIZE / 2.0 + 2.0
			if _zoom >= PICTURE_ZOOM:
				var off := Globe.delta(middle, f.position).abs()
				if off.x > reach.x or off.y > reach.y:
					continue
				_picture(f, screen)
				below = 16.0 * _picture_scale()
				draw_set_transform(f.position, 0.0, Vector2.ONE * screen)
			else:
				draw_set_transform(f.position, 0.0, Vector2.ONE * screen)
				_badge(f.kind, politics.countries[f.owner].colour, 1.0 if f.done else 0.5)
			if f.strength < 99.0:
				# Bombed: a red bar above it, as long as what is left.
				var plate := Rect2(-SIZE / 2.0, -below - 4.0, SIZE, 3.0)
				draw_rect(plate, Color(0, 0, 0, 0.8))
				draw_rect(Rect2(plate.position, Vector2(SIZE * f.strength / 100.0, 3.0)), Color(1.0, 0.35, 0.29))
			if not f.done:
				var share := clampf(f.progress / float(economy.kinds[f.kind].days), 0.0, 1.0)
				var bar := Rect2(-SIZE / 2.0, below, SIZE, 3.0)
				draw_rect(bar, Color(0, 0, 0, 0.8))
				draw_rect(Rect2(bar.position, Vector2(SIZE * share, 3.0)), Color(1.0, 0.8, 0.3))
			elif f.paid and f.owner == player:
				# A unit in training: a blue bar.
				var days: float = economy.production.days_of(f.queue[0])
				draw_rect(Rect2(-SIZE / 2.0, below, SIZE, 3.0), Color(0, 0, 0, 0.8))
				draw_rect(Rect2(-SIZE / 2.0, below, SIZE * clampf(f.training / days, 0.0, 1.0), 3.0), UnitLayer.OWN)
		draw_set_transform(Vector2.ZERO)
	if placing != "" and hover_hex >= 0:
		var ok := economy.can_build(placing, hover_hex, player)
		var corners := HexGrid.corners(hover_hex)
		corners.append(corners[0])
		draw_polyline(corners, GOOD if ok else BAD, 2.0 * screen)
		var at := HexGrid.center(hover_hex)
		var covers: float = economy.reach_of(placing, player)
		if covers > 0.0:
			draw_arc(at, covers, 0, TAU, 96, Color(GOOD if ok else BAD, 0.6), 1.5 * screen)
		draw_set_transform(at, 0.0, Vector2.ONE * screen)
		_badge(placing, politics.countries[player].colour, 0.8)
		var k: Dictionary = economy.kinds[placing]
		var text := "%s · %s · %d days" % [k.name, CountryEconomy.money(economy.price_of(player, placing)), k.days]
		if not ok:
			text = "Can't build here: needs " + economy.need_text(placing)
		var font := ThemeDB.fallback_font
		var pos := Vector2(SIZE * 0.8, -SIZE * 0.6)
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color.BLACK)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, GOOD if ok else BAD)
		draw_set_transform(Vector2.ZERO)


## One badge, centred on (0, 0), in screen pixels.
func _badge(kind: String, owner_colour: Color, alpha: float) -> void:
	var h := SIZE / 2.0
	var box := Rect2(-h, -h, SIZE, SIZE)
	draw_rect(box.grow(1.5), Color(owner_colour.lightened(0.2), alpha))
	draw_rect(box, Color(0.1, 0.11, 0.1, 0.92 * alpha))
	_symbol(kind, alpha)


## The picture inside the badge, about 11 x 11 pixels around (0, 0).
func _symbol(kind: String, a: float) -> void:
	var wheat := Color(0.95, 0.82, 0.35, a)
	var green := Color(0.4, 0.78, 0.35, a)
	var brown := Color(0.62, 0.43, 0.25, a)
	var grey := Color(0.72, 0.74, 0.74, a)
	var black := Color(0.02, 0.02, 0.02, a)
	var spark := Color(1.0, 0.9, 0.2, a)
	match kind:
		"farm":  # three ears of wheat
			for x: float in [-3.5, 0.0, 3.5]:
				draw_line(Vector2(x, 5), Vector2(x, -2), wheat, 1.2)
				draw_circle(Vector2(x, -3), 1.6, wheat)
		"rubber":  # a tree
			draw_line(Vector2(0, 5), Vector2(0, 0), brown, 2.0)
			draw_circle(Vector2(0, -2), 4.0, green)
		"lumber":  # a log and a saw blade
			draw_rect(Rect2(-5, 1, 10, 4), brown)
			draw_circle(Vector2(1, -2.5), 3.2, grey)
			draw_circle(Vector2(1, -2.5), 1.0, black)
		"coalmine", "oremine", "uranmine":  # a pit-head frame with its wheel
			var ore := {"coalmine": black, "oremine": Color(0.75, 0.4, 0.3, a),
					"uranmine": Color(0.5, 0.95, 0.4, a)}[kind] as Color
			draw_line(Vector2(-4, 5), Vector2(0, -3), grey, 1.3)
			draw_line(Vector2(4, 5), Vector2(0, -3), grey, 1.3)
			draw_arc(Vector2(0, -3), 2.3, 0.0, TAU, 10, grey, 1.2)
			draw_circle(Vector2(0, 4), 2.4, ore)
			draw_arc(Vector2(0, 4), 2.4, 0.0, TAU, 10, grey, 0.8)
		"oilwell":  # a derrick
			draw_line(Vector2(-4, 5), Vector2(0, -5), grey, 1.3)
			draw_line(Vector2(4, 5), Vector2(0, -5), grey, 1.3)
			draw_line(Vector2(-2.5, 1), Vector2(2.5, 1), grey, 1.0)
			draw_line(Vector2(-1.4, -2), Vector2(1.4, -2), grey, 1.0)
			draw_circle(Vector2(0, 4.5), 1.4, black)
		"power", "oilpower":  # a chimney and a lightning bolt
			draw_rect(Rect2(-5, -5, 3, 10), grey)
			draw_polyline(PackedVector2Array([Vector2(3, -5), Vector2(0, 0), Vector2(3, 0), Vector2(0, 5)]),
					spark, 1.6)
		"consf", "indf":  # a factory with a sawtooth roof
			var roof := Color(0.45, 0.7, 0.95, a) if kind == "consf" else Color(0.95, 0.6, 0.3, a)
			draw_rect(Rect2(-5, 0, 10, 5), grey)
			draw_colored_polygon(PackedVector2Array([Vector2(-5, 0), Vector2(-5, -4), Vector2(-1.7, 0),
					Vector2(-1.7, -4), Vector2(1.6, 0), Vector2(1.6, -4), Vector2(5, 0)]), roof)
		"milf":  # an artillery shell
			var brass := Color(0.85, 0.68, 0.3, a)
			draw_rect(Rect2(-2, -1, 4, 6), brass)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, -1), Vector2(0, -5.5), Vector2(2, -1)]),
					Color(0.55, 0.6, 0.45, a))
		"armybase":  # two tents and a flag
			draw_colored_polygon(PackedVector2Array([Vector2(-6, 5), Vector2(-2.5, -2), Vector2(1, 5)]), wheat)
			draw_colored_polygon(PackedVector2Array([Vector2(0, 5), Vector2(3, -1), Vector2(6, 5)]), wheat.darkened(0.2))
			draw_line(Vector2(-2.5, -2), Vector2(-2.5, -6), grey, 1.0)
			draw_rect(Rect2(-2.5, -6, 5, 3), Color(0.9, 0.3, 0.25, a))
		"lab":  # a flask
			draw_colored_polygon(PackedVector2Array([Vector2(-1.2, -5), Vector2(1.2, -5), Vector2(1.2, -1), Vector2(5, 5), Vector2(-5, 5), Vector2(-1.2, -1)]), grey)
			draw_colored_polygon(PackedVector2Array([Vector2(-2.6, 1.5), Vector2(2.6, 1.5), Vector2(4.4, 4.5), Vector2(-4.4, 4.5)]), Color(0.45, 0.8, 1.0, a))
		"nuclear":  # a cooling tower
			draw_colored_polygon(PackedVector2Array([Vector2(-2.5, -5), Vector2(2.5, -5), Vector2(2, 0), Vector2(4, 5), Vector2(-4, 5), Vector2(-2, 0)]), grey)
			draw_circle(Vector2(0, 2.5), 1.4, spark)
		"airfield":  # an aeroplane from above
			draw_line(Vector2(0, -5), Vector2(0, 5), grey, 1.8)
			draw_line(Vector2(-6, -1.5), Vector2(6, -1.5), grey, 2.2)
			draw_line(Vector2(-2.5, 4.5), Vector2(2.5, 4.5), grey, 1.6)
		"aa_site":  # a gun that points at the sky
			draw_line(Vector2(-4, 5), Vector2(4, 5), grey, 1.6)
			draw_line(Vector2(0, 5), Vector2(0, 1), grey, 1.8)
			draw_line(Vector2(-1.5, 2.5), Vector2(4, -5), grey, 1.8)
		"fort":  # a tower
			draw_rect(Rect2(-4, -2, 8, 7), grey)
			for x: float in [-4.0, -1.0, 2.0]:
				draw_rect(Rect2(x, -4.5, 2, 2.5), grey)
		"shipyard", "port":  # an anchor
			draw_arc(Vector2(0, -4.5), 1.4, 0.0, TAU, 8, grey, 1.0)
			draw_line(Vector2(0, -3), Vector2(0, 5), grey, 1.5)
			draw_line(Vector2(-3, -1.5), Vector2(3, -1.5), grey, 1.2)
			draw_arc(Vector2(0, 0.5), 4.6, 0.35, PI - 0.35, 10, grey, 1.4)
		_:
			draw_circle(Vector2.ZERO, 3.0, grey)
