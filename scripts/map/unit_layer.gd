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
## For the effects of combat (rifle fire, shells, explosions).
var combat: Combat
var selected: Array[Unit] = []
var _zoom := 1.0
# Where each shown unit is drawn this frame (see _layout): Unit -> Vector2.
var _drawn := {}


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _process(delta: float) -> void:
	queue_redraw()  # units move every frame
	if combat != null and not GameClock.paused:
		for e: Dictionary in combat.effects:
			e.age += delta
		combat.effects = combat.effects.filter(func(e: Dictionary) -> bool: return e.age < e.life)


## Size factor of the pictures, as in the prototype: a little bigger zoomed in.
func scale_factor() -> float:
	return clampf(0.5 + _zoom * 0.6, 0.55, 1.25)


## Should the player see this unit, and where? Returns [alpha, position], or
## an empty array when it is hidden.
func shown(u: Unit) -> Array:
	if u.side == army.player or not u.mobile or u.visible:
		return [1.0, army.shown_position(u)]
	if u.seen:
		return [0.45, u.last_seen]
	return []


func _draw() -> void:
	if army == null:
		return
	var font := ThemeDB.fallback_font
	var k := scale_factor()
	var screen := Vector2.ONE / _zoom

	_layout()

	# Routes of the player's moving units, under the units.
	for u in army.units:
		if u.side == army.player and u.target != null:
			var aim := drawn_at(u.target) if u.target.visible else u.target.last_seen
			draw_line(drawn_at(u), drawn_at(u) + Globe.delta(drawn_at(u), aim), Color(1.0, 0.4, 0.3, 0.7), 1.5 / _zoom)
		if u.side == army.player and not u.path.is_empty():
			var points := Globe.unbroken(drawn_at(u), u.path)
			for i in points.size() - 1:
				var by_sea := u.path_sea[i] == 1
				draw_dashed_line(points[i], points[i + 1], SEA_ROUTE if by_sea else ROUTE,
						1.5 / _zoom, (8.0 if by_sea else 4.0) / _zoom)
			draw_arc(points[points.size() - 1], 4.0 / _zoom, 0, TAU, 16, ROUTE, 1.5 / _zoom)
			# The places it goes to afterwards, numbered.
			var stops := Globe.unbroken(points[points.size() - 1], u.orders)
			for i in range(1, stops.size()):
				draw_dashed_line(stops[i - 1], stops[i], Color(ROUTE, 0.45), 1.2 / _zoom, 3.0 / _zoom)
				draw_set_transform(stops[i], 0.0, screen)
				draw_circle(Vector2.ZERO, 7.5, Color(0.05, 0.1, 0.14, 0.85))
				draw_arc(Vector2.ZERO, 7.5, 0, TAU, 20, ROUTE, 1.3)
				draw_string(font, Vector2(-3.5, 4), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TEXT)
				draw_set_transform(Vector2.ZERO)

	# Installations first, then field units on top.
	for pass_mobile in [false, true]:
		for u in army.units:
			if u.mobile != pass_mobile:
				continue
			if not _drawn.has(u):
				continue
			var alpha: float = shown(u)[0]
			var at: Vector2 = _drawn[u]
			draw_set_transform(at, 0.0, screen * k)
			if army.time - u.last_hit < 3.0 and (u.side == army.player or u.visible):
				# Under fire: a pulsing red ring, so battles show at any zoom.
				var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)
				_ellipse(Vector2(0, 6), Vector2(22, 7) * (1.0 + 0.15 * pulse), Color(0, 0, 0, 0),
						Color(1.0, 0.25, 0.2, 0.5 + 0.4 * pulse), 2.5)
			_draw_unit(u, alpha)
			if u.side == army.player or u.visible:
				_draw_bar(u.strength, Vector2(0, 13), alpha)
			if u.side == army.player and u.ammo_days > 0.0 and u.ammo < 99.0:
				# Ammunition: a thin bar under the strength, red when low.
				var full := 26.0 * u.ammo / 100.0
				draw_rect(Rect2(Vector2(-14, 17), Vector2(28, 4)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(Vector2(-13, 18), Vector2(full, 2)),
						Color(0.55, 0.75, 1.0) if u.ammo > Supply.LOW else Color(1.0, 0.35, 0.29))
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
			var km := Globe.distance(u.position, u.path[0])
			for i in u.path.size() - 1:
				km += Globe.distance(u.path[i], u.path[i + 1])
			var text := "%d km · about %s" % [km, format_hours(army.hours_left(u))]
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_set_transform(end, 0.0, screen)
			draw_string_outline(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, OUTLINE)
			draw_string(font, Vector2(-w / 2.0, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ROUTE.lightened(0.5))
	draw_set_transform(Vector2.ZERO)
	_draw_effects()


## Rifle fire, shells in flight, muzzle flashes and explosions. Sizes are in
## screen pixels so they show at any zoom.
func _draw_effects() -> void:
	if combat == null:
		return
	var px := 1.0 / _zoom
	for e: Dictionary in combat.effects:
		var p: float = e.age / e.life
		var fade := 1.0 - p
		# Effects tied to units move with their pictures when these are spread apart.
		var shift_a := _shift(e.get("a"))
		var shift_b := _shift(e.get("b"))
		match e.kind:
			"tracer":
				var c := Color(1.0, 0.91, 0.59, 0.9 * fade) if e.own else Color(1.0, 0.63, 0.47, 0.9 * fade)
				var hit: Vector2 = e.from + Globe.delta(e.from, e.to)
				draw_dashed_line(e.from + shift_a, hit + shift_b, c, 2.5 * px, 4.0 * px)
				draw_circle(e.from + shift_a, 3.0 * px * fade, Color(1.0, 0.9, 0.5, fade))  # muzzle flash
			"puff":
				draw_circle(e.at + shift_b, (3.0 + 6.0 * p) * px, Color(0.85, 0.85, 0.8, 0.7 * fade))
			"flash":
				draw_circle(e.at + shift_a, 5.0 * px, Color(1.0, 0.85, 0.4, fade))
			"shell":
				# A dot flying along an arc, higher in the middle.
				var from: Vector2 = e.from + shift_a
				var to: Vector2 = e.from + Globe.delta(e.from, e.to) + shift_b
				var at := from.lerp(to, p) - Vector2(0, 30.0 * px) * 4.0 * p * (1.0 - p)
				draw_circle(at, 2.0 * px, Color(0.15, 0.15, 0.15, 0.95))
			"boom":
				var r := maxf(e.radius as float, 6.0 * px) * (0.4 + 0.8 * p)
				draw_circle(e.at, r, Color(1.0, 0.55 + 0.3 * fade, 0.2, 0.55 * fade))
				draw_circle(e.at, r * 0.5, Color(1.0, 0.95, 0.7, 0.7 * fade))


func _shift(u: Variant) -> Vector2:
	if u is Unit and _drawn.has(u):
		return (_drawn[u] as Vector2) - (u as Unit).position
	return Vector2.ZERO


## Work out where to draw each unit. Units in contact can be only a few km
## apart, which is a few pixels on screen: pictures closer than about a
## picture's width are pushed apart for drawing only (their real positions
## do not change).
func _layout() -> void:
	_drawn = {}
	var list: Array[Unit] = []
	for u in army.units:
		var s := shown(u)
		if not s.is_empty():
			_drawn[u] = s[1]
			list.append(u)
	var gap := 44.0 * scale_factor() / _zoom  # a picture's width, in km
	for _pass in 3:
		for i in list.size():
			for j in range(i + 1, list.size()):
				var a := list[i]
				var b := list[j]
				var pa: Vector2 = _drawn[a]
				var pb: Vector2 = _drawn[b]
				var d := pa.distance_to(pb)
				if d >= gap:
					continue
				# Push apart along the line between them (sideways if on the same spot).
				var dir := (pb - pa) / d if d > 0.001 else Vector2(1, 0).rotated(float(a.id % 6))
				var push := (gap - d) / 2.0
				if a.mobile:
					_drawn[a] = pa - dir * push * (1.0 if b.mobile else 2.0)
				if b.mobile:
					_drawn[b] = pb + dir * push * (1.0 if a.mobile else 2.0)


## Where a unit is drawn this frame (its position, nudged apart from others).
func drawn_at(u: Unit) -> Vector2:
	return _drawn.get(u, army.shown_position(u))


## The unit nearest to a map point, within `radius_px` screen pixels.
## Field units win over installations underneath them.
func unit_near(p: Vector2, radius_px := 20.0) -> Unit:
	var best: Unit = null
	var best_d := radius_px * scale_factor() / _zoom
	for u in army.units:
		if not _drawn.has(u):
			continue
		var d := Globe.distance(_drawn[u], p) - (3.0 / _zoom if u.mobile else 0.0)
		if d < best_d:
			best_d = d
			best = u
	return best


## The player's field units drawn inside a rectangle of the map.
func own_units_in(area: Rect2) -> Array[Unit]:
	var out: Array[Unit] = []
	var middle := area.get_center()
	for u in army.units:
		if u.side == army.player and u.mobile and _drawn.has(u):
			var off := Globe.delta(middle, _drawn[u]).abs()
			if off.x <= area.size.x / 2.0 and off.y <= area.size.y / 2.0:
				out.append(u)
	return out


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
