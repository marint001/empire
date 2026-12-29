## AtlasView: the map on the start screen. It draws what Atlas knows, so it is
## there at once, whichever map and date are picked. Wheel: zoom; drag: move;
## click: pick a country.
class_name AtlasView
extends Control

signal picked(country_id: int)

const NAME_OUTLINE := Color(0.04, 0.05, 0.06, 0.9)
const MOST_ZOOM := 1.6

var atlas: Atlas
var pick := 0

var _ground := ColorRect.new()
var _names := Control.new()
var _material := ShaderMaterial.new()
var _middle := Vector2.ZERO
var _zoom := 0.1
var _hovered := 0
# Dragging: how far the mouse has gone since the button went down (-1: not).
var _dragged := -1.0


func _init() -> void:
	clip_contents = true
	_material.shader = load("res://shaders/atlas.gdshader")
	_ground.material = _material
	for part: Control in [_ground, _names]:
		part.set_anchors_preset(Control.PRESET_FULL_RECT)
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(part)
	_names.draw.connect(_draw_names)
	resized.connect(func() -> void: _look(_middle, _zoom))


func show_atlas(what: Atlas) -> void:
	atlas = what
	_hovered = 0
	_material.set_shader_parameter("owners", ImageTexture.create_from_image(
			Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_R8, atlas.owner)))
	_material.set_shader_parameter("palette", ImageTexture.create_from_image(atlas.palette()))
	_look(_middle, _zoom)


## Mark a country, and with `go_there` show all of it.
func choose(country_id: int, go_there: bool) -> void:
	pick = country_id
	_material.set_shader_parameter("picked", pick)
	if go_there and pick > 0:
		var c := atlas.countries[pick]
		_look(c.capital_position, clampf(minf(size.x, size.y) * 0.4 / maxf(60.0, sqrt(c.area * 1.0e6)), _least(), MOST_ZOOM))
	_names.queue_redraw()


## So far out that the whole map fits.
func _least() -> float:
	return maxf(0.01, minf(size.x / WorldMap.WIDTH_KM, size.y / WorldMap.HEIGHT_KM))


func _look(at: Vector2, zoom: float) -> void:
	_zoom = clampf(zoom, _least(), MOST_ZOOM)
	var room := maxf(0.0, WorldMap.HEIGHT_KM / 2.0 - size.y / _zoom / 2.0)
	_middle = Vector2(fposmod(at.x, WorldMap.WIDTH_KM), clampf(at.y, WorldMap.HEIGHT_KM / 2.0 - room, WorldMap.HEIGHT_KM / 2.0 + room))
	_material.set_shader_parameter("size", size)
	_material.set_shader_parameter("middle", _middle)
	_material.set_shader_parameter("zoom", _zoom)
	_names.queue_redraw()


func _place(on_screen: Vector2) -> Vector2:
	return _middle + (on_screen - size / 2.0) / _zoom


## The country at a point of the control (0: none).
func country_at(on_screen: Vector2) -> int:
	var at := _place(on_screen)
	var hex := HexGrid.hex_at(fposmod(at.x, WorldMap.WIDTH_KM), at.y)
	return atlas.owner[hex] if atlas != null and hex >= 0 else 0


func _gui_input(event: InputEvent) -> void:
	if atlas == null:
		return
	if event is InputEventMouseButton:
		var factor: float = {MOUSE_BUTTON_WHEEL_UP: 1.2, MOUSE_BUTTON_WHEEL_DOWN: 1.0 / 1.2}.get(event.button_index, 0.0)
		if factor > 0.0 and event.pressed:
			var under := _place(event.position)
			_zoom = clampf(_zoom * factor, _least(), MOST_ZOOM)
			_look(under - (event.position - size / 2.0) / _zoom, _zoom)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragged = 0.0
			else:
				if _dragged >= 0.0 and _dragged < 5.0 and country_at(event.position) > 0:
					picked.emit(country_at(event.position))
				_dragged = -1.0
			accept_event()
	elif event is InputEventMouseMotion:
		if _dragged >= 0.0:
			_dragged += event.relative.length()
			if _dragged >= 5.0:
				_look(_middle - event.relative / _zoom, _zoom)
		elif country_at(event.position) != _hovered:
			_hovered = country_at(event.position)
			_material.set_shader_parameter("hovered", _hovered)
			_names.queue_redraw()


## The names of the countries there is room for, and always of the one picked and
## the one under the mouse.
func _draw_names() -> void:
	if atlas == null:
		return
	var font := ThemeDB.fallback_font
	for c in atlas.country_list():
		var special := c.id == pick or c.id == _hovered
		var letters := 15 if special else 12
		var wide := font.get_string_size(c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x
		if not special and sqrt(c.area * 1.0e6) * _zoom < wide * 0.9:
			continue
		var way := c.capital_position - _middle
		way.x = wrapf(way.x, -WorldMap.WIDTH_KM / 2.0, WorldMap.WIDTH_KM / 2.0)
		var at := size / 2.0 + way * _zoom
		if not Rect2(Vector2(-80, -20), size + Vector2(160, 40)).has_point(at):
			continue
		_names.draw_circle(at, 4.5 if special else 3.0, NAME_OUTLINE)
		_names.draw_circle(at, 3.0 if special else 1.8, Color(1, 0.87, 0.5) if special else Color.WHITE)
		at += Vector2(-wide / 2.0, -8.0)
		_names.draw_string_outline(font, at, c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, letters, 5, NAME_OUTLINE)
		_names.draw_string(font, at, c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, letters, Color(1, 0.9, 0.6) if special else Color(0.92, 0.95, 0.96))
