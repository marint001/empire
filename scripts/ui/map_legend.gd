## MapLegend: explains the colours of the elevation and resources map modes.
## Sits above the mini map (MapFilter). Hidden in other modes.
class_name MapLegend
extends Control

const TEXT := Color(0.9, 0.93, 0.94)
const BACKGROUND := Color(0.04, 0.06, 0.08, 0.78)
const FONT_SIZE := 13

## Height bands: [metres, colour] (the same colours as map_base.gdshader).
const HEIGHT_STOPS := [
	[-2500, Color(0.16, 0.32, 0.52)], [0, Color(0.66, 0.80, 0.88)],
	[0, Color(0.30, 0.55, 0.32)], [200, Color(0.58, 0.72, 0.42)], [500, Color(0.90, 0.86, 0.56)],
	[1000, Color(0.84, 0.62, 0.38)], [2000, Color(0.60, 0.40, 0.28)], [3000, Color(0.62, 0.56, 0.54)],
	[3600, Color(0.97, 0.97, 0.98)],
]
## Resources: [name, colour] (the same colours as map_base.gdshader).
const RESOURCES := [
	["Uranium", Color(0.55, 0.95, 0.20)], ["Oil", Color(0.10, 0.10, 0.12)],
	["Metal ore", Color(0.80, 0.36, 0.18)], ["Coal", Color(0.40, 0.40, 0.44)],
	["Rubber (warm south only)", Color(0.10, 0.62, 0.55)],
]

var _mode := MapView.Mode.TERRAIN


func set_mode(mode: MapView.Mode) -> void:
	_mode = mode
	visible = mode == MapView.Mode.ELEVATION or mode == MapView.Mode.RESOURCES
	custom_minimum_size.y = 62.0 if mode == MapView.Mode.ELEVATION else 30.0 + RESOURCES.size() * 20.0
	queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	if _mode == MapView.Mode.ELEVATION:
		# A colour bar from the deep sea to the snowy peaks, with heights under it.
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 62)), BACKGROUND)
		draw_string(font, Vector2(10, 18), "Height above sea level", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT)
		var bar := Rect2(10, 26, size.x - 20, 12)
		var low := -2500.0
		var high := 5000.0
		var steps := int(bar.size.x)
		for i in steps:
			var m := lerpf(low, high, float(i) / steps)
			draw_rect(Rect2(bar.position.x + i, bar.position.y, 1, bar.size.y), _height_colour(m))
		for m: int in [-2000, 0, 1000, 2000, 3000, 4000]:
			var x := bar.position.x + (m - low) / (high - low) * bar.size.x
			draw_line(Vector2(x, bar.end.y), Vector2(x, bar.end.y + 4), TEXT)
			var label := "%d m" % m
			var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(font, Vector2(clampf(x - w / 2, 2, size.x - w - 2), bar.end.y + 16), label,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TEXT)
	elif _mode == MapView.Mode.RESOURCES:
		var height := 30 + RESOURCES.size() * 20
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, height)), BACKGROUND)
		var y := 18
		draw_string(font, Vector2(10, y), "Natural resources", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT)
		for r: Array in RESOURCES:
			y += 20
			draw_rect(Rect2(12, y - 11, 14, 14), Color(0.9, 0.9, 0.9))
			draw_rect(Rect2(13, y - 10, 12, 12), r[1])
			draw_string(font, Vector2(34, y), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT)


func _height_colour(m: float) -> Color:
	if m < 0.0:
		return (HEIGHT_STOPS[1][1] as Color).lerp(HEIGHT_STOPS[0][1], clampf(-m / 2500.0, 0.0, 1.0))
	var c: Color = HEIGHT_STOPS[2][1]
	for i in range(3, HEIGHT_STOPS.size()):
		var from: float = HEIGHT_STOPS[i - 1][0]
		var to: float = HEIGHT_STOPS[i][0]
		c = c.lerp(HEIGHT_STOPS[i][1], smoothstep(from, to, m))
	return c
