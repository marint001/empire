## MapTools: what the mouse does on the map besides giving orders.
##
## - The measuring tape (X, or the Measure button): click where to begin, click
##   again for each corner; every stretch and the whole way are written beside
##   it, and how large the area is once there are three corners. A right-click
##   takes the last point back; Esc puts the tape away.
## - The outline of the land that a click would claim in sandbox mode.
class_name MapTools
extends Node2D

signal measuring_changed(on: bool)

const TAPE := Color(1.0, 0.88, 0.45)
const BRUSH := Color(1.0, 0.77, 0.3, 0.95)

var measuring := false
## The corners so far, as one unbroken line (x may run past the edge of the map).
var points := PackedVector2Array()

var _zoom := 1.0
var _mouse := Vector2.INF
# How much land would be claimed under the mouse (km around it; 0: no outline).
var _brush := 0.0


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func set_measuring(on: bool) -> void:
	if on == measuring:
		return
	measuring = on
	points.clear()
	queue_redraw()
	measuring_changed.emit(on)


func click(at: Vector2) -> void:
	points.append(at if points.is_empty() else points[-1] + Globe.delta(points[-1], at))
	queue_redraw()


## Right-click: take the last point back; without points put the tape away.
func back() -> void:
	if points.is_empty():
		set_measuring(false)
	else:
		points.remove_at(points.size() - 1)
		queue_redraw()


## Where the mouse is, and the brush that claims land there (0: none).
func hover(at: Vector2, brush: float) -> void:
	if at == _mouse and brush == _brush:
		return
	var shown := measuring or brush > 0.0 or _brush > 0.0
	_mouse = at
	_brush = brush
	if shown:
		queue_redraw()


## The length of the way along all points, in km.
func length() -> float:
	var sum := 0.0
	for i in range(1, points.size()):
		sum += points[i - 1].distance_to(points[i])
	return sum


## The area inside the points, in km².
func area() -> float:
	var sum := 0.0
	for i in points.size():
		sum += points[i].cross(points[(i + 1) % points.size()])
	return absf(sum) / 2.0


func _draw() -> void:
	var px := 1.0 / _zoom
	if _brush > 0.0 and _mouse != Vector2.INF:
		if _brush <= 5.0:
			var h := HexGrid.hex_at(_mouse.x, _mouse.y)
			if h >= 0:
				var ring := HexGrid.corners(h)
				ring.append(ring[0])
				draw_polyline(ring, BRUSH, 2.5 * px)
		else:
			draw_arc(_mouse, _brush, 0.0, TAU, 64, BRUSH, 2.0 * px)
	if not measuring:
		return
	for i in range(1, points.size()):
		_stretch(points[i - 1], points[i], TAPE)
	for p in points:
		draw_circle(p, 4.0 * px, Color.BLACK)
		draw_circle(p, 2.8 * px, TAPE)
	if _mouse == Vector2.INF:
		return
	if points.is_empty():
		_write(_mouse, Vector2(14, -10), "Click where to begin", 14)
		return
	var end := points[-1] + Globe.delta(points[-1], _mouse)
	_stretch(points[-1], end, Color(TAPE, 0.75))
	var way := length() + points[-1].distance_to(end)
	var text := "%s" % km(way)
	if points.size() > 1:
		text = "%s in all" % text
	_write(end, Vector2(14, -10), text, 16)
	if points.size() > 2:
		_write(end, Vector2(14, 8), "%s km² inside the points" % number(area()), 13)


func _stretch(a: Vector2, b: Vector2, colour: Color) -> void:
	var px := 1.0 / _zoom
	draw_line(a, b, Color(0, 0, 0, 0.6), 4.0 * px)
	draw_line(a, b, colour, 2.0 * px)
	if a.distance_to(b) * _zoom > 60.0:
		_write((a + b) / 2.0, Vector2(6, -6), km(a.distance_to(b)), 13)


func _write(at: Vector2, shift: Vector2, text: String, size: int) -> void:
	var font := ThemeDB.fallback_font
	draw_set_transform(at, 0.0, Vector2.ONE / _zoom)
	draw_string_outline(font, shift, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0.05, 0.06, 0.08, 0.9))
	draw_string(font, shift, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, TAPE)
	draw_set_transform(Vector2.ZERO)


static func km(way: float) -> String:
	return "%.1f km" % way if way < 100.0 else "%s km" % number(way)


## 12345.6 -> "12,346"
static func number(value: float) -> String:
	var digits := str(roundi(value))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(-3)
	return digits + out
