## MapCamera: pan and zoom around the map.
##
## - Mouse wheel zooms towards the mouse pointer.
## - Drag with the left or middle mouse button to pan. A left click that does
##   not move stays a click, so it can select things later (step 4).
## - W A S D or the arrow keys pan too.
## - Shift + dragging with the left button does not pan: Main draws a box
##   there to select units.
##
## The world wraps around east to west: panning past one edge brings you back
## at the other, for ever. North and south the view stops at the map's edge.
##
## Zoom means "screen pixels per km": 1.0 shows 1 km as 1 pixel.
class_name MapCamera
extends Camera2D

## Emitted when the zoom changes, so the grid and the scale bar can update.
signal zoom_changed(zoom: float)

## Closest zoom allowed: a hex is 120 pixels wide.
const MAX_ZOOM := 12.0
## How much one wheel step zooms.
const WHEEL_STEP := 1.15
## Keyboard panning speed, in screen pixels per second.
const KEY_PAN_SPEED := 900.0
## A left-button press must move this many pixels before it counts as a drag.
const DRAG_THRESHOLD := 4.0
## The view may go this many screen pixels past the north edge, so the top of
## the map is not stuck under the top bar.
const TOP_BAR := 45.0

## The same for the command bar along the bottom (it can be hidden).
var bottom_bar := 37.0

## Furthest zoom out: the map fills the screen (never more than once around
## the world). Set in _ready.
var fit_zoom := 0.35

## True while the menu is open: the keys that move the map are typed text there.
var frozen := false

## True while the left button paints on the map (sandbox mode): then it does not pan.
var left_is_busy := false

var _dragging_button := MOUSE_BUTTON_NONE
var _press_position := Vector2.ZERO
var _is_dragging := false
## True if the last mouse button release ended a drag (so it was not a click).
## The camera sees mouse input before Main, so Main can check this.
var last_release_was_drag := false


func _ready() -> void:
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	# Start like the prototype: the whole map, centred.
	position = Vector2(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM) / 2.0
	set_zoom_level(fit_zoom)


func _on_viewport_resized() -> void:
	var screen := get_viewport_rect().size
	fit_zoom = maxf(screen.x / WorldMap.WIDTH_KM, screen.y / WorldMap.HEIGHT_KM)
	set_zoom_level(zoom.x)


func zoom_level() -> float:
	return zoom.x


## Set the zoom, keeping it inside the allowed range.
func set_zoom_level(z: float) -> void:
	z = clampf(z, fit_zoom, MAX_ZOOM)
	zoom = Vector2(z, z)
	_clamp_position()
	zoom_changed.emit(z)


## Move the middle of the view to a point on the map.
func go_to(p: Vector2) -> void:
	position = p
	_clamp_position()


## Zoom by `factor`, keeping the map point under `screen_point` in place.
func zoom_at(screen_point: Vector2, factor: float) -> void:
	var from_centre := screen_point - get_viewport_rect().size / 2.0
	var world_point := position + from_centre / zoom.x
	set_zoom_level(zoom.x * factor)
	position = world_point - from_centre / zoom.x
	_clamp_position()


## Godot calls this for mouse and keyboard input the user interface did not use.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(mb.position, WHEEL_STEP)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(mb.position, 1.0 / WHEEL_STEP)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and (mb.shift_pressed or left_is_busy):
			last_release_was_drag = false
		elif mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				_dragging_button = mb.button_index
				_press_position = mb.position
				# The middle button always pans; the left one only once it moves.
				_is_dragging = mb.button_index == MOUSE_BUTTON_MIDDLE
			elif mb.button_index == _dragging_button:
				last_release_was_drag = _is_dragging
				_dragging_button = MOUSE_BUTTON_NONE
				_is_dragging = false
	elif event is InputEventMouseMotion and _dragging_button != MOUSE_BUTTON_NONE:
		var mm := event as InputEventMouseMotion
		if not _is_dragging and mm.position.distance_to(_press_position) > DRAG_THRESHOLD:
			_is_dragging = true
		if _is_dragging:
			# Move the camera the opposite way to the mouse, so the map follows it.
			position -= mm.relative / zoom.x
			_clamp_position()


func _process(delta: float) -> void:
	if frozen:
		return
	var direction := Input.get_vector("pan_left", "pan_right", "pan_up", "pan_down")
	if direction != Vector2.ZERO and not Input.is_key_pressed(KEY_CTRL):  # Ctrl+A is not a pan
		position += direction * KEY_PAN_SPEED * delta / zoom.x
		_clamp_position()


## True while the left button is held and the mouse has moved (a drag, not a click).
func is_dragging() -> bool:
	return _is_dragging


## Wrap around east to west, and stop at the north and south edges.
func _clamp_position() -> void:
	var half := get_viewport_rect().size.y / 2.0 / zoom.x
	position = Vector2(fposmod(position.x, WorldMap.WIDTH_KM),
			clampf(position.y, half - TOP_BAR / zoom.x, WorldMap.HEIGHT_KM - half + bottom_bar / zoom.x))
