## UnitLayer: draws units and installations, their routes, and the selection.
##
## Units are small pictures drawn in code (original art, like the prototype):
## riflemen for infantry, a horse and rider for cavalry, a field gun for
## artillery, a star fort, and a tethered balloon. Each stands on an oval in
## its country's colour. They keep the same size on screen at any zoom.
##
## Other countries' units show only while the player's sensors see them, and
## faded where they were last seen. Installations are always known.
class_name UnitLayer
extends Node2D

const SELECT := Color(1, 1, 1, 0.95)
const ROUTE := Color(0.5, 0.85, 1.0, 0.85)
## Sea crossings on a route are drawn in white.
const SEA_ROUTE := Color(0.95, 0.97, 1.0, 0.9)
const OUTLINE := Color(0.06, 0.06, 0.07, 0.9)
const TEXT := Color(0.95, 0.95, 0.92)
## Uniform colours: khaki for the western bloc, grey-green for the eastern one.
const UNIFORM := {"west": Color(0.62, 0.55, 0.38), "east": Color(0.45, 0.5, 0.4)}

var army: Army
var politics: PoliticalMap
var selected: Array[Unit] = []
var _zoom := 1.0


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _process(_delta: float) -> void:
	queue_redraw()  # units move every frame


## Size factor of the pictures, as in the prototype: a little bigger zoomed in.
func scale_factor() -> float:
	return clampf(0.5 + _zoom * 0.6, 0.55, 1.25)


## Should the player see this unit, and where? Returns [alpha, position], or
## an empty array when it is hidden.
func shown(u: Unit) -> Array:
	if u.side == army.player or not u.mobile:
		return [1.0, u.position]
	if u.visible:
		return [1.0, u.position]
	if u.seen:
		return [0.45, u.last_seen]
	return []


func _draw() -> void:
	if army == null:
		return
	var font := ThemeDB.fallback_font
	var k := scale_factor()
	var screen := Vector2.ONE / _zoom

	# Routes of the player's moving units, under the units.
	for u in army.units:
		if u.side == army.player and not u.path.is_empty():
			var points := PackedVector2Array([u.position])
			points.append_array(u.path)
			for i in points.size() - 1:
				var by_sea := u.path_sea[i] == 1
				draw_dashed_line(points[i], points[i + 1], SEA_ROUTE if by_sea else ROUTE,
						1.5 / _zoom, (8.0 if by_sea else 4.0) / _zoom)
			draw_arc(u.path[u.path.size() - 1], 4.0 / _zoom, 0, TAU, 16, ROUTE, 1.5 / _zoom)

	# Installations first, then field units on top.
	for pass_mobile in [false, true]:
		for u in army.units:
			if u.mobile != pass_mobile:
				continue
			var s := shown(u)
			if s.is_empty():
				continue
			var alpha: float = s[0]
			var at: Vector2 = s[1]
			draw_set_transform(at, 0.0, screen * k)
			_draw_unit(u, alpha)
			if u.side == army.player or u.visible:
				_draw_bar(u.strength, Vector2(0, 13), alpha)
			var is_selected := u in selected
			if is_selected:
				draw_rect(Rect2(-22, -24, 44, 42), SELECT, false, 2.0 / k)
			if is_selected or _zoom > 1.4:
				var label := u.name
				var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_set_transform(at, 0.0, screen)
				var where := Vector2(-w / 2.0, 30 * k)
				draw_string_outline(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, OUTLINE)
				draw_string(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
						SELECT if is_selected else TEXT)

	# Travel time at the end of the selected units' routes.
	for u in selected:
		if u.side == army.player and not u.path.is_empty():
			var end := u.path[u.path.size() - 1]
			var km := u.position.distance_to(u.path[0])
			for i in u.path.size() - 1:
				km += u.path[i].distance_to(u.path[i + 1])
			var text := "%d km · about %s" % [km, format_hours(army.travel_hours(u, u.position, u.path, u.path_sea))]
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_set_transform(end, 0.0, screen)
			draw_string_outline(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, OUTLINE)
			draw_string(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ROUTE.lightened(0.5))
	draw_set_transform(Vector2.ZERO)


## The unit nearest to a map point, within `radius_px` screen pixels.
## Field units win over installations underneath them.
func unit_near(p: Vector2, radius_px := 20.0) -> Unit:
	var best: Unit = null
	var best_d := radius_px * scale_factor() / _zoom
	for u in army.units:
		var s := shown(u)
		if s.is_empty():
			continue
		var d := (s[1] as Vector2).distance_to(p) - (3.0 / _zoom if u.mobile else 0.0)
		if d < best_d:
			best_d = d
			best = u
	return best


## Game hours as "2 d 5 h", "5 h 20 min" or "40 min" (the prototype's fmtDur).
static func format_hours(hours: float) -> String:
	var m := roundi(hours * 60.0)
	var d := m / 1440
	var h := (m % 1440) / 60
	var mm := m % 60
	if d > 0:
		return "%d d %d h" % [d, h]
	if h > 0:
		return "%d h %d min" % [h, mm] if mm else "%d h" % h
	return "%d min" % mm


# ---------------------------------------------------------------- pictures
# Drawn in "sprite pixels": about 42 x 32 around the unit, ground at y = 6.

func _draw_unit(u: Unit, alpha: float) -> void:
	var country := politics.countries[u.side]
	var team := country.colour
	team.a = alpha
	# The oval it stands on, in the country's colour.
	_ellipse(Vector2(0, 6), Vector2(16, 4.5), Color(team, 0.0), team, 2.2)
	var cloth: Color = UNIFORM.get(country.bloc, UNIFORM.west)
	cloth.a = alpha
	var dark := Color(0.12, 0.11, 0.1, alpha)
	var f := float(u.facing)
	if u.at_sea():
		_troop_ship(f, team, dark, alpha)
		return
	match u.kind:
		"infantry":
			for x in [-9.0, 0.0, 9.0]:
				_soldier(Vector2(x * f, 0), f, cloth, dark)
		"cavalry":
			_horse_and_rider(f, cloth, dark, alpha)
		"artillery":
			_field_gun(f, dark, cloth, alpha)
		"fort":
			_fort(team, alpha)
		"balloon":
			_balloon(team, dark, alpha)


func _soldier(at: Vector2, f: float, cloth: Color, dark: Color) -> void:
	draw_line(at + Vector2(-1.5, 5), at + Vector2(-1, -1), dark, 1.4)    # legs
	draw_line(at + Vector2(1.5, 5), at + Vector2(1, -1), dark, 1.4)
	draw_rect(Rect2(at + Vector2(-2.2, -8), Vector2(4.4, 7.5)), cloth)    # coat
	draw_circle(at + Vector2(0, -10.5), 2.2, Color(0.85, 0.7, 0.55, cloth.a))  # head
	draw_rect(Rect2(at + Vector2(-2.6, -13.4), Vector2(5.2, 1.8)), dark)  # cap
	draw_line(at + Vector2(2 * f, -1), at + Vector2(4.5 * f, -15), dark, 1.2)  # rifle


func _horse_and_rider(f: float, cloth: Color, dark: Color, alpha: float) -> void:
	var horse := Color(0.42, 0.28, 0.17, alpha)
	for x in [-7.0, -4.0, 5.0, 8.0]:
		draw_line(Vector2(x * f, -1), Vector2(x * f, 5), horse.darkened(0.3), 1.6)  # legs
	_ellipse(Vector2(0, -3), Vector2(10, 4), horse, Color(0, 0, 0, 0), 0)        # body
	draw_line(Vector2(8 * f, -5), Vector2(12 * f, -11), horse, 3.0)              # neck
	_ellipse(Vector2(13.5 * f, -11.5), Vector2(3.5, 2), horse, Color(0, 0, 0, 0), 0)  # head
	draw_line(Vector2(-10 * f, -4), Vector2(-13 * f, 1), dark, 1.5)              # tail
	draw_rect(Rect2(Vector2(-2.5, -13), Vector2(5, 7)), cloth)                   # rider
	draw_circle(Vector2(0, -15.5), 2.2, Color(0.85, 0.7, 0.55, alpha))
	draw_line(Vector2(-2 * f, -12), Vector2(-8 * f, -20), Color(0.8, 0.8, 0.82, alpha), 1.2)  # sabre


func _field_gun(f: float, dark: Color, cloth: Color, alpha: float) -> void:
	var steel := Color(0.3, 0.32, 0.3, alpha)
	draw_line(Vector2(-2 * f, -2), Vector2(14 * f, -9), steel, 3.2)           # barrel
	draw_line(Vector2(-2 * f, 0), Vector2(-14 * f, 5), Color(0.45, 0.33, 0.2, alpha), 2.2)  # trail
	draw_rect(Rect2(Vector2(-4, -5), Vector2(8, 5)), steel.lightened(0.15))   # shield
	draw_arc(Vector2(0, 0), 5.5, 0, TAU, 14, Color(0.45, 0.33, 0.2, alpha), 1.8)  # wheel
	draw_circle(Vector2(0, 0), 1.2, dark)
	_soldier(Vector2(-12 * f, -1), f, cloth, dark)                              # crew


func _fort(team: Color, alpha: float) -> void:
	# A star-shaped bastion fort, seen from above at an angle.
	var stone := Color(0.62, 0.58, 0.5, alpha)
	var points := PackedVector2Array()
	for i in 10:
		var a := i * TAU / 10.0 - PI / 2.0
		var r := 15.0 if i % 2 == 0 else 9.0
		points.append(Vector2(cos(a) * r, sin(a) * r * 0.55 - 2))
	draw_colored_polygon(points, stone)
	points.append(points[0])
	draw_polyline(points, OUTLINE, 1.2)
	_ellipse(Vector2(0, -2), Vector2(5, 2.6), Color(0.45, 0.5, 0.35, alpha), Color(0, 0, 0, 0), 0)
	draw_line(Vector2(0, -2), Vector2(0, -20), Color(0.2, 0.2, 0.2, alpha), 1.2)  # flag pole
	draw_colored_polygon(PackedVector2Array([Vector2(0, -20), Vector2(9, -17.5), Vector2(0, -15)]), team)


func _balloon(team: Color, dark: Color, alpha: float) -> void:
	draw_line(Vector2(0, 5), Vector2(3, -8), Color(0.3, 0.3, 0.3, alpha), 1.0)    # tether
	draw_rect(Rect2(Vector2(1, -11), Vector2(4, 3)), Color(0.5, 0.36, 0.2, alpha))  # basket
	_ellipse(Vector2(3, -20), Vector2(6.5, 8), Color(0.9, 0.87, 0.78, alpha), dark, 1.0)  # envelope
	draw_rect(Rect2(Vector2(-3.5, -21), Vector2(13, 2.5)), team)                 # band


func _troop_ship(f: float, team: Color, dark: Color, alpha: float) -> void:
	# A steam troop transport: dark hull, white decks, one funnel in the team colour.
	var hull := PackedVector2Array([Vector2(-17 * f, -3), Vector2(16 * f, -3),
			Vector2(19 * f, -7), Vector2(12 * f, 4), Vector2(-14 * f, 4)])
	if f < 0:
		hull.reverse()  # keep the polygon's points going the same way round
	draw_colored_polygon(hull, Color(0.16, 0.17, 0.2, alpha))
	draw_rect(Rect2(Vector2(-11, -8), Vector2(20, 5)), Color(0.9, 0.9, 0.86, alpha))  # decks
	draw_rect(Rect2(Vector2(-2 * f - 2, -16), Vector2(4, 8)), team)                   # funnel
	draw_line(Vector2(-14 * f, -3), Vector2(-14 * f, -18), dark, 1.0)                 # masts
	draw_line(Vector2(12 * f, -3), Vector2(12 * f, -16), dark, 1.0)
	draw_line(Vector2(-22, 6), Vector2(22, 6), Color(0.85, 0.92, 1.0, 0.6 * alpha), 1.2)  # wake


func _draw_bar(value: float, at: Vector2, alpha: float) -> void:
	var w := 26.0
	draw_rect(Rect2(at - Vector2(w / 2 + 1, 1), Vector2(w + 2, 5)), Color(0, 0, 0, 0.7 * alpha))
	var c := Color(0.49, 0.86, 0.42) if value > 60 else (Color(1, 0.77, 0.3) if value > 30 else Color(1, 0.35, 0.29))
	c.a = alpha
	draw_rect(Rect2(at - Vector2(w / 2, 0), Vector2(w * value / 100.0, 3)), c)


func _ellipse(centre: Vector2, radius: Vector2, fill: Color, line: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i in 20:
		var a := i * TAU / 20.0
		points.append(centre + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	if fill.a > 0.0:
		draw_colored_polygon(points, fill)
	if width > 0.0 and line.a > 0.0:
		points.append(points[0])
		draw_polyline(points, line, width)
