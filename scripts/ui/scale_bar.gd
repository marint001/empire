## ScaleBar: a bar in the corner of the screen that shows a round distance
## ("200 km") at the current zoom.
class_name ScaleBar
extends Control

## Round lengths to choose from, in km.
const LENGTHS_KM := [10, 20, 50, 100, 200, 500, 1000]
## The bar aims to be at most this many pixels long.
const MAX_PIXELS := 150.0

var _zoom := 1.0


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()  # ask Godot to call _draw() again


func _draw() -> void:
	# The longest round length that still fits.
	var km: int = LENGTHS_KM[0]
	for length: int in LENGTHS_KM:
		if length * _zoom <= MAX_PIXELS:
			km = length
	var w := km * _zoom
	var colour := Color(0.894, 0.925, 0.937, 0.9)
	var y := size.y - 6.0
	draw_line(Vector2(0, y), Vector2(w, y), colour, 2.0)
	draw_line(Vector2(0, y - 6), Vector2(0, y + 1), colour, 2.0)
	draw_line(Vector2(w, y - 6), Vector2(w, y + 1), colour, 2.0)
	var font := get_theme_default_font()
	draw_string(font, Vector2(w + 8, y + 5), "%d km" % km, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, colour)
