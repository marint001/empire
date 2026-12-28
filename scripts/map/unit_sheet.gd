## UnitSheet: the picture with everything on it that units on the map are made
## of: each kind of unit in the cloth of each bloc, the flags, the ovals they
## stand on, plates, discs, rings and digits (see UnitLayer and
## native/src/unit_painter.h). Before, every unit was drawn line by line in
## every frame.
class_name UnitSheet
extends PictureSheet

## The space a unit's picture takes, in picture pixels.
const PICTURE := Rect2(-25, -31, 50, 40)


## `kinds`: the pictures there are (see UnitArt.draw).
func _init(countries: Array, kinds: Array) -> void:
	_add("white", Rect2(0, 0, 4, 4), func(on: CanvasItem) -> void: on.draw_rect(Rect2(0, 0, 4, 4), Color.WHITE))
	# From here on it is all pictures. Circles are listed as if their radius were 1.
	_add_circle("disc", 8.0, func(on: CanvasItem) -> void: _disc(on, 8.0, Color.WHITE))
	_add_circle("ring", 7.5, func(on: CanvasItem) -> void: _ring(on, 7.5, 1.6))
	_add_circle("stop", 4.0, func(on: CanvasItem) -> void: _ring(on, 4.0, 1.5))
	_add("plate", Rect2(-14, -11, 28, 22), func(on: CanvasItem) -> void:
			on.draw_style_box(_plate(UnitLayer.OUTLINE, 3), Rect2(-13.3, -10.3, 26.6, 20.6))
			on.draw_style_box(_plate(Color.WHITE, 2), Rect2(-12.4, -9.4, 24.8, 18.8)))
	_add("oval", Rect2(-20, -1, 40, 14), func(on: CanvasItem) -> void:
			UnitArt.ellipse(on, Vector2(0, 6), Vector2(18, 5.5), Color(1, 1, 1, 0.38), Color.WHITE, 2.4, 48))
	_add("shadow", Rect2(-12, 2, 24, 8), func(on: CanvasItem) -> void:
			UnitArt.ellipse(on, Vector2(0, 6), Vector2(11, 2.6), Color.WHITE, Color(0, 0, 0, 0), 0, 48))
	_add("fire", Rect2(-26, -4, 52, 20), func(on: CanvasItem) -> void:
			UnitArt.ellipse(on, Vector2(0, 6), Vector2(23, 8), Color(0, 0, 0, 0), Color.WHITE, 2.5, 48))
	var font := ThemeDB.fallback_font
	var wide := font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, int(11 * SCALE)).x / SCALE
	for digit in 10:
		_add(str(digit), Rect2(0, -6, wide, 12), func(on: Painter) -> void:
				on.draw_set_transform(on.middle)  # letters in their real size are sharper
				on.draw_string(font, Vector2(0, 4) * SCALE, str(digit), HORIZONTAL_ALIGNMENT_LEFT, -1, int(11 * SCALE), Color.WHITE))
	for c: Country in countries:
		if c != null:
			_add("flag %d" % c.id, Rect2(-10.8, -7.4, 21.6, 14.8), func(on: CanvasItem) -> void:
					on.draw_rect(Rect2(-10.8, -7.4, 21.6, 14.8), Color(UnitLayer.OUTLINE, 0.9))
					on.draw_texture_rect(Flags.of(c), Rect2(-10, -6.6, 20, 13.3), false))
	for kind: String in kinds:
		for bloc: String in UnitArt.UNIFORM:
			_add("%s %s" % [kind, bloc], PICTURE, func(on: CanvasItem) -> void:
					UnitArt.paint(on, kind, UnitArt.UNIFORM[bloc], Color(0, 0, 0, 0), 1.0, 1.0))
	_close()
	# Plain colour: one point in the middle of the white square.
	cells["white"][0] = Rect2((cells["white"][0] as Rect2).get_center(), Vector2.ZERO)


func _add_circle(title: String, radius: float, how: Callable) -> void:
	var half := radius + 1.5
	var box := Rect2(-half, -half, half * 2.0, half * 2.0)
	_add(title, box, how, Rect2(box.position / radius, box.size / radius))


static func _disc(on: CanvasItem, radius: float, colour: Color) -> void:
	UnitArt.ellipse(on, Vector2.ZERO, Vector2(radius, radius), colour, Color(0, 0, 0, 0), 0, 64)


static func _plate(colour: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(radius)
	return box


static func _ring(on: CanvasItem, radius: float, width: float) -> void:
	on.draw_arc(Vector2.ZERO, radius, 0, TAU, 64, Color.WHITE, width)
