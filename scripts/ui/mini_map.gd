## MiniMap: the whole world in the corner of the screen. Each country has its
## colour; the dots are your units (blue), the enemies you can see (red), others
## (grey) and fighting (yellow). The white frame is what is on the screen.
## Click or drag on it to go there.
class_name MiniMap
extends Control

signal moved(to: Vector2)

const WIDE := 302
## How often the dots are brought up to date (seconds).
const EVERY := 0.4

var army: Army
## Its size on the screen: as high as the shape of the map asks for.
var size_on_screen := Vector2i(WIDE, clampi(ceili(WIDE * WorldMap.HEIGHT_KM / WorldMap.WIDTH_KM), 90, 152))

var _ground := ColorRect.new()
var _dots := TextureRect.new()
var _frame := Control.new()
var _picture: ImageTexture
var _material := ShaderMaterial.new()
var _timer := 0.0
var _dragging := false
# What is on the screen, in km: the middle and the size.
var _view := Rect2()


func _init() -> void:
	custom_minimum_size = size_on_screen
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	tooltip_text = "Click or drag to go there. Blue: your units. Red: enemies you can see. Yellow: fighting."
	_material.shader = load("res://shaders/mini_map.gdshader")
	_material.set_shader_parameter("pixel", Vector2(WorldMap.WIDTH_KM / size_on_screen.x, WorldMap.HEIGHT_KM / size_on_screen.y))
	_ground.material = _material
	for part: Control in [_ground, _dots, _frame]:
		part.set_anchors_preset(Control.PRESET_FULL_RECT)
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(part)
	_dots.stretch_mode = TextureRect.STRETCH_SCALE
	_dots.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_frame.draw.connect(_draw_frame)


## The pictures it is made of (they are kept up to date by MapView).
func setup(the_army: Army, ground: Texture2D, owners: Texture2D, palette: Texture2D) -> void:
	army = the_army
	_material.set_shader_parameter("ground", ground)
	_material.set_shader_parameter("owners", owners)
	_material.set_shader_parameter("palette", palette)


func set_areas(areas: Texture2D) -> void:
	_material.set_shader_parameter("areas", areas)


func show_theaters(on: bool) -> void:
	_material.set_shader_parameter("show_theaters", on)


## What the camera shows: the middle and the size, in km.
func set_view(middle: Vector2, across: Vector2) -> void:
	var view := Rect2(middle, across)
	if view != _view:
		_view = view
		_frame.queue_redraw()


func _process(delta: float) -> void:
	_timer -= delta
	if army == null or _timer > 0.0 or not is_visible_in_tree():
		return
	_timer = EVERY
	refresh()


func refresh() -> void:
	var image := Image.create_from_data(size_on_screen.x, size_on_screen.y, false, Image.FORMAT_RGBA8,
			army.sync().mini_map(size_on_screen, army.player, army.time))
	if _picture == null:
		_picture = ImageTexture.create_from_image(image)
		_dots.texture = _picture
	else:
		_picture.update(image)


func _draw_frame() -> void:
	var scaling := size / Vector2(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM)
	var box := Rect2((_view.position - _view.size / 2.0) * scaling, _view.size * scaling)
	if box.size.x < 10.0:
		box = box.grow_individual((10.0 - box.size.x) / 2.0, 0, (10.0 - box.size.x) / 2.0, 0)
	if box.size.y < 6.0:
		box = box.grow_individual(0, (6.0 - box.size.y) / 2.0, 0, (6.0 - box.size.y) / 2.0)
	# The world goes round: the frame can stick out on one side and in on the other.
	for shift: float in [-size.x, 0.0, size.x]:
		var one := Rect2(box.position + Vector2(shift, 0.0), box.size)
		_frame.draw_rect(one.grow(1.0), Color(0, 0, 0, 0.7), false, 1.0)
		_frame.draw_rect(one, Color.WHITE, false, 1.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if _dragging:
			_go(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_go(event.position)
		accept_event()


func _go(at: Vector2) -> void:
	moved.emit(Vector2(fposmod(at.x / size.x, 1.0) * WorldMap.WIDTH_KM, clampf(at.y / size.y, 0.0, 1.0) * WorldMap.HEIGHT_KM))
