## RiverLayer: draws the rivers as smooth blue lines on top of the terrain.
##
## Rivers are lines (not pixels in the terrain picture), so they stay sharp
## however far you zoom in. Bigger rivers are drawn wider. When zoomed far
## out, only the bigger rivers are shown, so the map does not get cluttered.
extends Node2D

const RIVER_COLOUR := Color8(58, 116, 168)
## A river is never drawn thinner than this many screen pixels.
const MIN_SCREEN_WIDTH := 1.6
## Drawn this much wider than they are, so they stand out.
const WIDER := 1.25

var _rivers: Array = []
var _zoom := 1.0


func set_rivers(rivers: Array) -> void:
	_rivers = rivers
	queue_redraw()


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()  # widths depend on the zoom, so draw again


## Width of a river on the map in km, from how much water it carries.
static func width_km(flow: float) -> float:
	return WIDER * clampf(0.4 + sqrt(flow) * 0.09, 0.6, 3.5)


## Godot calls _draw() once, then remembers the result until queue_redraw().
func _draw() -> void:
	# Smallest flow worth showing at this zoom.
	var min_flow := 500.0 if _zoom < 0.45 else 200.0 if _zoom < 0.9 else 0.0
	var min_width := MIN_SCREEN_WIDTH / _zoom
	for river: Dictionary in _rivers:
		var points: PackedVector2Array = river.points
		var flows: PackedFloat32Array = river.flows
		if flows[flows.size() - 1] < min_flow:
			continue
		# A river gets wider downstream. Draw it in pieces, starting a new
		# piece whenever the width changes by a noticeable step.
		var piece := PackedVector2Array([points[0]])
		var piece_width := maxf(width_km(flows[0]), min_width)
		for i in range(1, points.size()):
			piece.append(points[i])
			var w := maxf(width_km(flows[i]), min_width)
			if absf(w - piece_width) > 0.2 * piece_width or i == points.size() - 1:
				if flows[i] >= min_flow:
					draw_polyline(piece, RIVER_COLOUR, piece_width, true)
				piece = PackedVector2Array([points[i]])
				piece_width = w
