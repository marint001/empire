## TheaterLayer: draws the theaters and battle zones over the map while the
## Theaters window is open (Z): the lines between them, their names, and in
## colour what the player set: blue is guarded more closely, dark is left
## alone, red is to be attacked. The numbers are the player's units and the
## enemies that can be seen in a zone.
class_name TheaterLayer
extends Node2D

const NAME_OUTLINE := Color(0.05, 0.06, 0.08, 0.9)
const COLOURS_WIDE := 64
## Zoomed in closer than this the zones have names, otherwise the theaters.
const ZONES_FROM_ZOOM := 0.8

## Which zone each hex is in, for the shaders (see theaters.gdshader).
var areas: ImageTexture
var picked := -1

var _theaters: Theaters
var _army: Army
var _names := Node2D.new()
var _material := ShaderMaterial.new()
var _colours: Image
var _colour_texture: ImageTexture
var _zoom := 1.0
var _counts := PackedInt32Array()


func setup(theaters: Theaters, army: Army) -> void:
	_theaters = theaters
	_army = army
	visible = false
	_material.shader = load("res://shaders/theaters.gdshader")
	look_again()
	material = _material
	add_child(_names)
	_names.draw.connect(_draw_names)


## The zones have changed (at the start, and when a country is born).
func look_again() -> void:
	var theaters := _theaters
	var of_zone := PackedInt32Array()
	for zone: Dictionary in theaters.zones:
		of_zone.append(zone.theater)
	var picture := Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_RGB8, MapTables.zone_picture(theaters.zone_of_hex, of_zone))
	if areas == null:
		areas = ImageTexture.create_from_image(picture)
	else:
		areas.update(picture)
	_colours = Image.create(COLOURS_WIDE, maxi(1, ceili(theaters.zones.size() / float(COLOURS_WIDE))), false, Image.FORMAT_RGBA8)
	_colour_texture = ImageTexture.create_from_image(_colours)
	_material.set_shader_parameter("areas", areas)
	_material.set_shader_parameter("colours", _colour_texture)


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	_material.set_shader_parameter("zoom", zoom)
	_names.queue_redraw()


## Show what is set now, and how many units are in each zone (Theaters.zones;
## see WarField.count_by_area).
func refresh(counts: PackedInt32Array) -> void:
	_counts = counts
	for zone in _theaters.zones.size():
		_colours.set_pixel(zone % COLOURS_WIDE, zone / COLOURS_WIDE, colour_of(zone))
	_colour_texture.update(_colours)
	_material.set_shader_parameter("picked", picked + 1)
	_names.queue_redraw()


func colour_of(zone: int) -> Color:
	var side := _army.player
	var weight := _theaters.weight_of(side, zone)
	if weight <= 0.0:
		return Color(0, 0, 0, 0.42)
	if _theaters.focus_of(side, zone) == Theaters.Focus.OFFENSIVE:
		return Color(1.0, 0.2, 0.12, clampf(0.2 + 0.05 * weight, 0.2, 0.5))
	if weight > 1.0:
		return Color(0.2, 0.55, 1.0, clampf(0.12 + 0.05 * weight, 0.12, 0.5))
	return Color(0, 0, 0, 0.2) if weight < 1.0 else Color(0, 0, 0, 0)


func _draw() -> void:
	draw_rect(Rect2(0, 0, WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM), Color.WHITE)


func _draw_names() -> void:
	var font := ThemeDB.fallback_font
	var to_screen := Vector2.ONE / _zoom
	if _zoom < ZONES_FROM_ZOOM:
		for t in _theaters.theaters:
			if t.zones.is_empty():
				continue  # its land is another country now
			_names.draw_set_transform(t.middle, 0.0, to_screen)
			_write(font, t.name, 0.0, 15, Color(1.0, 0.88, 0.55))
		return
	for i in _theaters.zones.size():
		var zone := _theaters.zones[i]
		if zone.hexes.is_empty():
			continue
		_names.draw_set_transform(zone.middle, 0.0, to_screen)
		_write(font, zone.name, 0.0, 13, Color(1.0, 0.88, 0.55))
		var words := PackedStringArray()
		if _counts.size() > i * 2 + 1:
			if _counts[i * 2] > 0:
				words.append("%d yours" % _counts[i * 2])
			if _counts[i * 2 + 1] > 0:
				words.append("%d enemy" % _counts[i * 2 + 1])
		if not words.is_empty():
			_write(font, " · ".join(words), 15.0, 12, Color(0.92, 0.95, 0.96))


func _write(font: Font, text: String, down: float, size: int, colour: Color) -> void:
	var at := Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2.0, down)
	_names.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, NAME_OUTLINE)
	_names.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
