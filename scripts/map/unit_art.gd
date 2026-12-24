## UnitArt: the pictures of units, drawn in code (original art, like the
## prototype). UnitLayer draws them on the map; a Picture shows one in a window.
## Sizes are in "sprite pixels": about 42 x 32 around the unit, ground at y = 6.
class_name UnitArt

## Uniform colours: khaki for the western bloc, grey-green for the eastern one.
const UNIFORM := {"west": Color(0.62, 0.55, 0.38), "east": Color(0.45, 0.5, 0.4)}


## One unit's picture in a window.
class Picture extends Control:
	var kind := ""
	var country: Country

	func _init(what: String, whose: Country) -> void:
		kind = what
		country = whose
		custom_minimum_size = Vector2(64, 50)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_set_transform(Vector2(size.x / 2.0, size.y / 2.0 + 8.0), 0.0, Vector2.ONE * 1.4)
		UnitArt.ellipse(self, Vector2(0, 6), Vector2(18, 5.5), Color(0.36, 0.42, 0.22), Color(0, 0, 0, 0), 0)
		UnitArt.draw(self, kind, country, 1.0, 1.0)


## Draw a kind of unit of a country, facing right (1) or left (-1).
static func draw(on: CanvasItem, kind: String, country: Country, facing: float, alpha: float) -> void:
	var team := Color(country.colour, alpha)
	var cloth := Color(UNIFORM.get(country.bloc, UNIFORM.west), alpha)
	var dark := Color(0.12, 0.11, 0.1, alpha)
	match kind:
		"infantry":
			for x in [-9.0, 0.0, 9.0]:
				soldier(on, Vector2(x * facing, 0), facing, cloth, dark)
		"cavalry":
			horse_and_rider(on, facing, cloth, dark, alpha)
		"artillery":
			field_gun(on, facing, dark, cloth, alpha)
		"fort":
			fort(on, alpha)
		"balloon":
			balloon(on, team, dark, alpha)
		"troop_ship":
			troop_ship(on, facing, team, dark, alpha)


static func soldier(on: CanvasItem, at: Vector2, f: float, cloth: Color, dark: Color) -> void:
	on.draw_line(at + Vector2(-1.5, 5), at + Vector2(-1, -1), dark, 1.4)    # legs
	on.draw_line(at + Vector2(1.5, 5), at + Vector2(1, -1), dark, 1.4)
	on.draw_rect(Rect2(at + Vector2(-2.2, -8), Vector2(4.4, 7.5)), cloth)    # coat
	on.draw_circle(at + Vector2(0, -10.5), 2.2, Color(0.85, 0.7, 0.55, cloth.a))  # head
	on.draw_rect(Rect2(at + Vector2(-2.6, -13.4), Vector2(5.2, 1.8)), dark)  # cap
	on.draw_line(at + Vector2(2 * f, -1), at + Vector2(4.5 * f, -15), dark, 1.2)  # rifle


static func horse_and_rider(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	var horse := Color(0.42, 0.28, 0.17, alpha)
	for x in [-7.0, -4.0, 5.0, 8.0]:
		on.draw_line(Vector2(x * f, -1), Vector2(x * f, 5), horse.darkened(0.3), 1.6)  # legs
	ellipse(on, Vector2(0, -3), Vector2(10, 4), horse, Color(0, 0, 0, 0), 0)        # body
	on.draw_line(Vector2(8 * f, -5), Vector2(12 * f, -11), horse, 3.0)              # neck
	ellipse(on, Vector2(13.5 * f, -11.5), Vector2(3.5, 2), horse, Color(0, 0, 0, 0), 0)  # head
	on.draw_line(Vector2(-10 * f, -4), Vector2(-13 * f, 1), dark, 1.5)              # tail
	on.draw_rect(Rect2(Vector2(-2.5, -13), Vector2(5, 7)), cloth)                   # rider
	on.draw_circle(Vector2(0, -15.5), 2.2, Color(0.85, 0.7, 0.55, alpha))
	on.draw_line(Vector2(-2 * f, -12), Vector2(-8 * f, -20), Color(0.8, 0.8, 0.82, alpha), 1.2)  # sabre


static func field_gun(on: CanvasItem, f: float, dark: Color, cloth: Color, alpha: float) -> void:
	var steel := Color(0.3, 0.32, 0.3, alpha)
	on.draw_line(Vector2(-2 * f, -2), Vector2(14 * f, -9), steel, 3.2)           # barrel
	on.draw_line(Vector2(-2 * f, 0), Vector2(-14 * f, 5), Color(0.45, 0.33, 0.2, alpha), 2.2)  # trail
	on.draw_rect(Rect2(Vector2(-4, -5), Vector2(8, 5)), steel.lightened(0.15))   # shield
	on.draw_arc(Vector2(0, 0), 5.5, 0, TAU, 14, Color(0.45, 0.33, 0.2, alpha), 1.8)  # wheel
	on.draw_circle(Vector2(0, 0), 1.2, dark)
	soldier(on, Vector2(-12 * f, -1), f, cloth, dark)                              # crew


static func fort(on: CanvasItem, alpha: float) -> void:
	# A star-shaped bastion fort, seen from above at an angle.
	var stone := Color(0.62, 0.58, 0.5, alpha)
	var points := PackedVector2Array()
	for i in 10:
		var a := i * TAU / 10.0 - PI / 2.0
		var r := 15.0 if i % 2 == 0 else 9.0
		points.append(Vector2(cos(a) * r, sin(a) * r * 0.55 - 2))
	on.draw_colored_polygon(points, stone)
	points.append(points[0])
	on.draw_polyline(points, UnitLayer.OUTLINE, 1.2)
	ellipse(on, Vector2(0, -2), Vector2(5, 2.6), Color(0.45, 0.5, 0.35, alpha), Color(0, 0, 0, 0), 0)


static func balloon(on: CanvasItem, team: Color, dark: Color, alpha: float) -> void:
	on.draw_line(Vector2(4, 5), Vector2(10, -8), Color(0.3, 0.3, 0.3, alpha), 1.0)   # tether
	on.draw_rect(Rect2(Vector2(8, -11), Vector2(4, 3)), Color(0.5, 0.36, 0.2, alpha))  # basket
	ellipse(on, Vector2(10, -20), Vector2(6.5, 8), Color(0.9, 0.87, 0.78, alpha), dark, 1.0)  # envelope
	on.draw_rect(Rect2(Vector2(3.5, -21), Vector2(13, 2.5)), team)                  # band


static func troop_ship(on: CanvasItem, f: float, team: Color, dark: Color, alpha: float) -> void:
	# A steam troop transport: dark hull, white decks, one funnel in the team colour.
	var hull := PackedVector2Array([Vector2(-17 * f, -3), Vector2(16 * f, -3),
			Vector2(19 * f, -7), Vector2(12 * f, 4), Vector2(-14 * f, 4)])
	if f < 0:
		hull.reverse()  # keep the polygon's points going the same way round
	on.draw_colored_polygon(hull, Color(0.16, 0.17, 0.2, alpha))
	on.draw_rect(Rect2(Vector2(-11, -8), Vector2(20, 5)), Color(0.9, 0.9, 0.86, alpha))  # decks
	on.draw_rect(Rect2(Vector2(-2 * f - 2, -16), Vector2(4, 8)), team)                   # funnel
	on.draw_line(Vector2(-14 * f, -3), Vector2(-14 * f, -18), dark, 1.0)                 # masts
	on.draw_line(Vector2(12 * f, -3), Vector2(12 * f, -16), dark, 1.0)
	on.draw_line(Vector2(-22, 6), Vector2(22, 6), Color(0.85, 0.92, 1.0, 0.6 * alpha), 1.2)  # wake


static func ellipse(on: CanvasItem, centre: Vector2, radius: Vector2, fill: Color, line: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i in 20:
		var a := i * TAU / 20.0
		points.append(centre + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	if fill.a > 0.0:
		on.draw_colored_polygon(points, fill)
	if width > 0.0 and line.a > 0.0:
		points.append(points[0])
		on.draw_polyline(points, line, width)
