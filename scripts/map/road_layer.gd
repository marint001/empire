## RoadLayer: draws the roads and railways (like the prototype: a road is a
## pale line with a dark edge, a railway a dark line with light sleepers).
## Lines keep about the same width on screen whatever the zoom, and are
## drawn again only when the zoom changes.
extends Node2D

const ROAD_EDGE := Color(0.16, 0.13, 0.08, 0.55)
const ROAD := Color(0.89, 0.82, 0.63)
const RAIL := Color(0.12, 0.10, 0.09, 0.95)
const SLEEPERS := Color(0.84, 0.81, 0.75)

var _lines: Array = []
var _zoom := 1.0


func set_lines(lines: Array) -> void:
	_lines = lines
	queue_redraw()


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _draw() -> void:
	var px := 1.0 / _zoom  # one screen pixel, in km
	# Thinner when zoomed far out, so the map is not covered in lines.
	var w := clampf(0.4 + _zoom * 0.8, 0.6, 1.4) * px
	for line: Dictionary in _lines:
		if line.rail:
			continue
		draw_polyline(line.points, ROAD_EDGE, 2.6 * w)
		draw_polyline(line.points, ROAD, 1.3 * w)
	# Railways on top, so they cross over roads.
	for line: Dictionary in _lines:
		if not line.rail:
			continue
		var points: PackedVector2Array = line.points
		draw_polyline(points, RAIL, 2.4 * w)
		if _zoom > 0.6:
			for i in points.size() - 1:
				draw_dashed_line(points[i], points[i + 1], SLEEPERS, 1.0 * w, 2.0 * w)
