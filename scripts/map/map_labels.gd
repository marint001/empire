## MapLabels: writes the names of the mountain ranges on the map, in the
## style of a printed atlas (spaced capital letters, turned along the range).
##
## The text keeps the same size on screen whatever the zoom, and is hidden
## when zoomed in very close (where it would cover too much of the map).
extends Node2D

const TEXT_COLOUR := Color8(70, 48, 32)
const OUTLINE_COLOUR := Color(0.95, 0.93, 0.86, 0.75)
const FONT_SIZE := 15
## Labels show between these zoom levels (screen pixels per km).
const MIN_ZOOM := 0.55
const MAX_ZOOM := 2.5

var _labels: Array = []  # [text, position, angle]
var _zoom := 1.0
var _part := DrawnPart.new()


func _process(_delta: float) -> void:
	if visible and _zoom >= MIN_ZOOM and _zoom <= MAX_ZOOM and _part.is_outside(self):
		queue_redraw()


func set_ranges(ranges: Array[TerrainShaper.MountainRange]) -> void:
	_labels = []
	for r in ranges:
		if r.name == "":
			continue
		# Put the label halfway along the range, turned to follow it.
		var mid := _point_halfway(r.points)
		var a: Vector2 = mid[1]
		var angle := a.angle()
		# Keep the text the right way up.
		if angle > PI / 2:
			angle -= PI
		elif angle < -PI / 2:
			angle += PI
		# Steep ranges get gentler text, so it is still easy to read.
		angle = clampf(angle, -0.6, 0.6)
		_labels.append([" ".join(r.name.to_upper().split("")), mid[0], angle])
	queue_redraw()


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _draw() -> void:
	if _zoom < MIN_ZOOM or _zoom > MAX_ZOOM:
		return
	var font := ThemeDB.fallback_font
	_part.take(self)
	for label: Array in _labels:
		if not _part.has(label[1]):
			continue
		var text: String = label[0]
		# Draw in screen-sized units: move to the label, turn, undo the zoom.
		draw_set_transform(label[1], label[2], Vector2.ONE / _zoom)
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var at := Vector2(-width / 2.0, FONT_SIZE / 3.0)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, OUTLINE_COLOUR)
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT_COLOUR)
	draw_set_transform(Vector2.ZERO)


## The point halfway along a line, and the direction of the line there.
static func _point_halfway(points: PackedVector2Array) -> Array:
	var total := 0.0
	for i in points.size() - 1:
		total += points[i].distance_to(points[i + 1])
	var left := total / 2.0
	for i in points.size() - 1:
		var seg := points[i].distance_to(points[i + 1])
		if left <= seg:
			return [points[i].lerp(points[i + 1], left / seg), points[i + 1] - points[i]]
		left -= seg
	return [points[points.size() - 1], points[1] - points[0]]
