## UnitLayer: draws units and installations, their routes, and the selection.
##
## Units are small pictures drawn in code (original art, like the prototype):
## riflemen for infantry, a horse and rider for cavalry, a field gun for
## artillery, a star fort, and a tethered balloon. Each flies its country's
## flag and stands on an oval that says whose side it is on: blue for the
## player's, red for a country at war with the player, grey for the others.
## They keep about the same size on screen at any zoom; zoomed far out they
## shrink to dots.
##
## Units of one country that stand in the same hex are drawn as one picture
## (a Stack) with a strength bar for each unit and their number in a corner.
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
const OWN := Color(0.3, 0.78, 1.0)
const ENEMY := Color(1.0, 0.25, 0.2)
const NEUTRAL := Color(0.82, 0.82, 0.78)
## Zoomed out further than this, units are dots.
const DOT_ZOOM := 0.75
## Pictures are kept this far apart at full size, in screen pixels.
const PICTURE := 58.0
## Units that were drawn together stay together until they are this far apart
## (km), so a stack on the march does not fall apart at every hex it enters.
const TOGETHER_KM := 7.0
## A stack shows this many strength bars; the number in the corner tells the rest.
const MAX_BARS := 4
## Which unit's picture stands for a stack.
const FIRST_SHOWN := {"infantry": 0, "cavalry": 1, "artillery": 2}
const UNIFORM := {"west": Color(0.62, 0.55, 0.38), "east": Color(0.45, 0.5, 0.4)}

var army: Army
var politics: PoliticalMap
## For the effects of combat (rifle fire, shells, explosions).
var combat: Combat
var selected: Array[Unit] = []
var _zoom := 1.0
# Where each shown unit is drawn this frame (see _layout): Unit -> Vector2.
var _drawn := {}
# What is drawn, and the stack of each unit: Unit -> Stack.
var _stacks: Array[Stack] = []
var _stack_of := {}


## What is drawn as one picture: an installation, a unit, or several units of
## one country in the same hex.
class Stack:
	var units: Array[Unit] = []
	## Where it really is (km), and how far its picture is moved aside so that
	## it does not cover another one (screen pixels).
	var at := Vector2.ZERO
	var nudge := Vector2.ZERO
	var alpha := 1.0
	var mobile := true
	var on_screen := true
	## The unit whose picture is shown.
	var front: Unit


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _process(delta: float) -> void:
	if army != null:
		_layout(delta)
	queue_redraw()  # units move every frame
	if combat != null and not GameClock.paused:
		for e: Dictionary in combat.effects:
			e.age += delta
		combat.effects = combat.effects.filter(func(e: Dictionary) -> bool: return e.age < e.life)


## Size factor of the pictures: they shrink as you zoom out, until they are dots.
func scale_factor() -> float:
	return remap(clampf(_zoom, DOT_ZOOM, 1.6), DOT_ZOOM, 1.6, 0.72, 1.25)


func dots() -> bool:
	return _zoom < DOT_ZOOM


## Blue for the player's side, red for its enemies, grey for the rest.
func side_colour(side: int) -> Color:
	if side == army.player:
		return OWN
	return ENEMY if politics.at_war(army.player, side) else NEUTRAL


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
		for s in _stacks:
			if s.mobile == pass_mobile and s.on_screen:
				if dots():
					_draw_dot(s, screen)
				else:
					_draw_stack(s, screen, k, font)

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


## Zoomed far out: a dot that says whose side the units are on, with a white
## rim (towns have a dark one). A small square for a fort or balloon post.
func _draw_dot(s: Stack, screen: Vector2) -> void:
	var colour := politics.countries[s.front.side].colour
	colour.a = s.alpha
	draw_set_transform(s.at, 0.0, screen)
	if not s.mobile:
		draw_rect(Rect2(-3, -3, 6, 6), Color(OUTLINE, s.alpha))
		draw_rect(Rect2(-2, -2, 4, 4), colour)
	else:
		if _under_fire(s):
			draw_circle(Vector2.ZERO, 7.0 + 2.5 * _pulse(), Color(ENEMY, 0.45))
		draw_circle(Vector2.ZERO, 5.6, Color(OUTLINE, s.alpha), true, -1.0, true)
		draw_circle(Vector2.ZERO, 4.8, Color(1, 1, 1, s.alpha), true, -1.0, true)
		draw_circle(Vector2.ZERO, 3.4, Color(side_colour(s.front.side).darkened(0.15), s.alpha), true, -1.0, true)
	if s.units.any(func(u: Unit) -> bool: return u in selected):
		draw_arc(Vector2.ZERO, 7.5, 0, TAU, 20, SELECT, 1.6)
	draw_set_transform(Vector2.ZERO)


func _under_fire(s: Stack) -> bool:
	return s.units.any(func(u: Unit) -> bool:
			return army.time - u.last_hit < 3.0 and (u.side == army.player or u.visible))


static func _pulse() -> float:
	return 0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)


func _draw_stack(s: Stack, screen: Vector2, k: float, font: Font) -> void:
	var u := s.front
	var at: Vector2 = _drawn[u]
	draw_set_transform(at, 0.0, screen * k)
	if _under_fire(s):
		# A pulsing red ring, so battles show at any zoom.
		_ellipse(Vector2(0, 6), Vector2(23, 8) * (1.0 + 0.15 * _pulse()), Color(0, 0, 0, 0),
				Color(1.0, 0.25, 0.2, 0.5 + 0.4 * _pulse()), 2.5)
	_draw_unit(u, s.alpha)
	_draw_flag(u.side, Vector2(-19, 5), s.alpha)
	# A strength bar for each unit; those selected have a white frame.
	var known := u.side == army.player or u.visible
	var y := 13.0
	if known:
		for i in mini(s.units.size(), MAX_BARS):
			var q := s.units[i]
			if s.units.size() > 1 and q in selected:
				draw_rect(Rect2(-14.5, y - 1.5, 29, 6), SELECT)
			_draw_bar(q.strength, Vector2(0, y), s.alpha)
			if s.units.size() > 1:
				if q.side == army.player and q.ammo_days > 0.0 and q.ammo < Supply.LOW:
					draw_circle(Vector2(18, y + 1.5), 2.2, ENEMY)  # short of ammunition
				y += 5.5
	if s.units.size() == 1 and u.side == army.player and u.ammo_days > 0.0 and u.ammo < 99.0:
		# Ammunition: a thin bar under the strength, red when low.
		draw_rect(Rect2(Vector2(-14, 17), Vector2(28, 4)), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(Vector2(-13, 18), Vector2(26.0 * u.ammo / 100.0, 2)),
				Color(0.55, 0.75, 1.0) if u.ammo > Supply.LOW else Color(1.0, 0.35, 0.29))
	if s.units.size() > 1:
		# How many stand here.
		draw_circle(Vector2(19, -16), 7.5, Color(OUTLINE, s.alpha))
		draw_circle(Vector2(19, -16), 6.5, Color(side_colour(u.side), s.alpha))
		var number := str(s.units.size())
		var nw := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(19 - nw / 2.0, -12), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.04, 0.05, 0.06))
	var is_selected := s.units.any(func(q: Unit) -> bool: return q in selected)
	if is_selected:
		draw_rect(Rect2(-23, -32, 48, 50 + (maxf(y, 13.0) - 13.0)), SELECT, false, 2.0 / k)
	if is_selected or _zoom > 1.4:
		var label := u.name if s.units.size() == 1 else "%s + %d" % [u.name, s.units.size() - 1]
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_set_transform(at, 0.0, screen)
		var where := Vector2(-w / 2.0, (17.0 + y) * k)
		draw_string_outline(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, OUTLINE)
		draw_string(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SELECT if is_selected else TEXT)


## The country's flag on a pole that stands at `foot`.
func _draw_flag(side: int, foot: Vector2, alpha: float) -> void:
	draw_line(foot, foot - Vector2(0, 36), Color(0.12, 0.1, 0.08, alpha), 1.6)
	draw_texture_rect(Flags.of(politics.countries[side]), Rect2(foot - Vector2(0, 36), Vector2(20, 13.3)),
			false, Color(1, 1, 1, alpha))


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


## Work out what is drawn as one picture, and where. Units in contact can be
## only a few km apart, which is a few pixels on screen: pictures that would
## cover each other are moved aside, for drawing only (their real positions do
## not change). They glide there, so nothing jumps when units come and go.
func _layout(delta: float) -> void:
	var old_stack := _stack_of
	_stack_of = {}
	_stacks = []
	_drawn = {}
	var by_hex := {}
	for u in army.units:
		var seen := shown(u)
		if seen.is_empty():
			continue
		var alpha: float = seen[0]
		var at: Vector2 = seen[1]
		var s: Stack = null
		var key := ""
		if u.mobile:
			# With the units it was drawn with a moment ago, or those in its hex.
			key = "%d:%d:%d:%d" % [u.side, HexGrid.hex_at(at.x, at.y), int(alpha < 1.0), int(u.at_sea())]
			var before: Stack = old_stack.get(u)
			if before != null and before.units[0] != u:
				var with: Stack = _stack_of.get(before.units[0])
				if with != null and with.alpha == alpha and Globe.distance(with.at, at) < TOGETHER_KM \
						and with.units[0].at_sea() == u.at_sea():
					s = with
			if s == null:
				s = by_hex.get(key)
		if s == null:
			s = Stack.new()
			s.at = at
			s.alpha = alpha
			s.mobile = u.mobile
			s.front = u
			if old_stack.has(u):
				s.nudge = (old_stack[u] as Stack).nudge
			_stacks.append(s)
			if u.mobile:
				by_hex[key] = s
		s.units.append(u)
		_stack_of[u] = s
		if FIRST_SHOWN.get(u.kind, 9) < FIRST_SHOWN.get(s.front.kind, 9):
			s.front = u
	_nudge_apart(delta)
	for s in _stacks:
		var drawn := s.at + s.nudge / _zoom
		for u in s.units:
			_drawn[u] = drawn


func _nudge_apart(delta: float) -> void:
	# Only what is on screen matters.
	var size := get_viewport_rect().size
	var middle := get_viewport().get_canvas_transform().affine_inverse() * (size / 2.0)
	var reach := (size / 2.0 + Vector2(80, 80)) / _zoom
	var list: Array[Stack] = []
	for s in _stacks:
		var off := Globe.delta(Globe.wrap(middle), s.at).abs()
		s.on_screen = off.x < reach.x and off.y < reach.y
		if s.on_screen:
			list.append(s)
	var wanted := PackedVector2Array()
	wanted.resize(list.size())
	if not dots():
		var gap := PICTURE * scale_factor()
		for _pass in 3:
			for i in list.size():
				for j in range(i + 1, list.size()):
					var a := list[i]
					var b := list[j]
					var way := Globe.delta(a.at, b.at) * _zoom + wanted[j] - wanted[i]
					var d := way.length()
					if d >= gap or not (a.mobile or b.mobile):
						continue
					# Along the line between them (sideways if on the same spot).
					var dir := way / d if d > 1.0 else Vector2(1, 0)
					var push := dir * (gap - d) / 2.0
					if a.mobile:
						wanted[i] -= push * (1.0 if b.mobile else 2.0)
					if b.mobile:
						wanted[j] += push * (1.0 if a.mobile else 2.0)
	var share := 1.0 - exp(-delta * 7.0)
	for i in list.size():
		# Never far from where it really is, however crowded it gets.
		list[i].nudge = list[i].nudge.lerp(wanted[i].limit_length(PICTURE), share)


## Where a unit is drawn this frame (its position, nudged apart from others).
func drawn_at(u: Unit) -> Vector2:
	return _drawn.get(u, army.shown_position(u))


## The units of the picture nearest to a map point, within `radius_px` screen
## pixels (empty if there is none). Field units win over installations
## underneath them.
func stack_near(p: Vector2, radius_px := 20.0) -> Array[Unit]:
	var best: Array[Unit] = []
	var best_d := (radius_px * scale_factor() if not dots() else 8.0) / _zoom
	for s in _stacks:
		var d := Globe.distance(_drawn[s.front], p) - (3.0 / _zoom if s.mobile else 0.0)
		if d < best_d:
			best_d = d
			best = s.units
	return best


## The unit whose picture is nearest to a map point, or null.
func unit_near(p: Vector2, radius_px := 20.0) -> Unit:
	var best := stack_near(p, radius_px)
	return _stack_of[best[0]].front if not best.is_empty() else null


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
	# The oval it stands on: whose side it is on.
	var side := side_colour(u.side)
	_ellipse(Vector2(0, 6), Vector2(18, 5.5), Color(side, 0.38 * alpha), Color(side, alpha), 2.4)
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
			_fort(alpha)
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


func _fort(alpha: float) -> void:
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


func _balloon(team: Color, dark: Color, alpha: float) -> void:
	draw_line(Vector2(4, 5), Vector2(10, -8), Color(0.3, 0.3, 0.3, alpha), 1.0)   # tether
	draw_rect(Rect2(Vector2(8, -11), Vector2(4, 3)), Color(0.5, 0.36, 0.2, alpha))  # basket
	_ellipse(Vector2(10, -20), Vector2(6.5, 8), Color(0.9, 0.87, 0.78, alpha), dark, 1.0)  # envelope
	draw_rect(Rect2(Vector2(3.5, -21), Vector2(13, 2.5)), team)                  # band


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
