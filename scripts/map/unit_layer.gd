## UnitLayer: draws units and installations, their routes, and the selection.
##
## Units are small pictures drawn in code (see UnitArt):
## riflemen for infantry, a horse and rider for cavalry, a field gun for
## artillery, a star fort, and a tethered balloon. Each flies its country's
## flag and stands on an oval that says whose side it is on: blue for the
## player's, red for a country at war with the player, grey for the others.
## They keep about the same size on screen at any zoom; zoomed far out they
## shrink to dots.
##
## Units of one country that stand in the same hex are drawn as one picture
## (a Stack) with a strength bar for each unit and their number beside the flag.
##
## Aircraft at their airfield are a stack of their own; in the air each group is
## drawn a little above its oval, with a shadow. The ring around the airfield of
## selected aircraft shows how far they can work.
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
const OWN := Color(0.3, 0.78, 1.0)
const ENEMY := Color(1.0, 0.25, 0.2)
const NEUTRAL := Color(0.82, 0.82, 0.78)
## Zoomed out further than this, units are dots.
const DOT_ZOOM := 0.75
## Pictures of units that may fight each other are kept this far apart at full
## size, in screen pixels.
const PICTURE := 58.0
## Units of one country that stand still may be a little closer: this share of
## PICTURE, so that their bars and dots stay visible. On the march they pass
## through each other freely, for they do not stand in each other's way.
const OWN_GAP := 0.85
## Units that were drawn together stay together until they are this far apart
## (km), so a stack on the march does not fall apart at every hex it enters.
const TOGETHER_KM := 7.0
## A stack shows this many strength bars; the number beside the flag tells the rest.
const MAX_BARS := 4
## With more pictures on the screen than CROWD they are pushed apart less
## carefully, and with more than CROWD_MOST not at all: there is no room anyway.
const CROWD := 150
const CROWD_MOST := 500
## With more of the player's units on the march than this, only the routes of
## the selected ones are drawn.
const MOST_ROUTES := 100
## How high the middle of a flag is above a unit, in picture pixels.
const FLAG_Y := -27.0
const BALLOON_FLAG_Y := -44.0
## Which unit's picture stands for a stack.
const FIRST_SHOWN := {"tank": 0, "infantry": 1, "cavalry": 2, "artillery": 3,
		"fighter": 4, "bomber": 5, "recon": 6, "airdef": 7}
## Aircraft in the air are drawn this much higher, in picture pixels.
const LIFT := 9.0

var army: Army
var politics: PoliticalMap
## For the effects of combat (rifle fire, shells, explosions).
var combat: Combat
## Knows where the buildings are.
var economy: Economy
## How strong units are next to each other (the dots).
var rating: Rating
var selected: Array[Unit] = []
var _zoom := 1.0
# Where each shown unit is drawn this frame (see _layout): Unit -> Vector2.
var _drawn := {}
# What is drawn, and the stack of each unit: Unit -> Stack.
var _stacks: Array[Stack] = []
var _stack_of := {}
# The selected units as a set, for quick questions: Unit -> true.
var _chosen := {}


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
	if u.seen and u.domain != "air":  # an aircraft is long gone from there
		return [0.45, u.last_seen]
	return []


func _draw() -> void:
	if army == null:
		return
	var font := ThemeDB.fallback_font
	var k := scale_factor()
	var screen := Vector2.ONE / _zoom

	# How far the selected aircraft can work from their airfields.
	var rings := {}
	for u in selected:
		if u.side == army.player and u.base != null and army.air.radius_km(u) > float(rings.get(u.base, 0.0)):
			rings[u.base] = army.air.radius_km(u)
	# The sky that selected air-defence units cover.
	for u in selected:
		if u.range_air_km > 0.0:
			draw_arc(drawn_at(u), u.range_air_km, 0, TAU, 96, Color(1.0, 0.8, 0.35, 0.7), 1.5 / _zoom)
	for f: Facility in rings:
		draw_arc(f.position, rings[f], 0, TAU, 128, Color(ROUTE, 0.6), 1.5 / _zoom)

	# Routes of the player's moving units, under the units.
	var marching := army.of_side(army.player)
	if marching.size() > MOST_ROUTES:
		marching = marching.filter(func(u: Unit) -> bool: return u.target != null or not u.path.is_empty())
		if marching.size() > MOST_ROUTES:
			marching = selected
	for u in marching:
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
	if s.units.any(func(u: Unit) -> bool: return _chosen.has(u)):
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
		UnitArt.ellipse(self, Vector2(0, 6), Vector2(23, 8) * (1.0 + 0.15 * _pulse()), Color(0, 0, 0, 0),
				Color(1.0, 0.25, 0.2, 0.5 + 0.4 * _pulse()), 2.5)
	_draw_oval(u, s.alpha)
	if u.flying:
		draw_set_transform(at - Vector2(0, LIFT) * screen * k, 0.0, screen * k)
	UnitArt.draw(self, "troop_ship" if u.at_sea() else u.picture, politics.countries[u.side], u.facing, s.alpha)
	draw_set_transform(at, 0.0, screen * k)
	_draw_flag(u, s.alpha)
	if s.units.size() > 1:
		# How many stand here, beside the flag.
		var beside := Vector2(18, _flag_y(u))
		draw_circle(beside, 7.5, Color(OUTLINE, s.alpha))
		draw_circle(beside, 6.5, Color(side_colour(u.side), s.alpha))
		var number := str(s.units.size())
		var nw := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, beside + Vector2(-nw / 2.0, 4), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.04, 0.05, 0.06))
	var bottom := 14.0
	if u.side == army.player or u.visible:
		bottom = _draw_bars(s, at, k)
	draw_set_transform(at, 0.0, screen * k)
	var is_selected := s.units.any(func(q: Unit) -> bool: return _chosen.has(q))
	if is_selected:
		var top := _flag_y(u) - 10.0
		draw_rect(Rect2(-27, top, 54, bottom + 3.0 - top), SELECT, false, 2.0 / k)
	if is_selected or _zoom > 1.4:
		var label := u.name if s.units.size() == 1 else "%s + %d" % [u.name, s.units.size() - 1]
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_set_transform(at, 0.0, screen)
		var where := Vector2(-w / 2.0, (bottom + 4.0) * k + 11.0)
		draw_string_outline(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, OUTLINE)
		draw_string(font, where, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SELECT if is_selected else TEXT)


## The strength of every unit of a stack: bars of the same length under each
## other on one dark plate, the empty part grey. A unit alone also shows its
## ammunition, as a second bar (aircraft in the air: their fuel, in orange).
## In a stack, a red mark on the right means that
## unit is short of ammunition; a white one on the left, that it is one of
## those selected. Returns how far down the plate reaches, in picture pixels.
##
## Everything is measured in whole pixels of the real screen: at fractions of
## a pixel some bars and gaps would come out thicker than others.
func _draw_bars(s: Stack, at: Vector2, k: float) -> float:
	var stretch := get_viewport().get_final_transform().get_scale().x
	var on_screen := get_viewport().get_canvas_transform() * at * stretch
	draw_set_transform(at + (on_screen.round() - on_screen) / (stretch * _zoom), 0.0, Vector2.ONE / (stretch * _zoom))
	var pixel := k * stretch  # real pixels per picture pixel
	var high := maxi(2, roundi(3.0 * pixel))
	var gap := maxi(1, roundi(pixel))
	var half := roundi(15.0 * pixel)
	var top := roundi(14.0 * pixel)
	var rows := mini(s.units.size(), MAX_BARS)
	var first := s.units[0]
	var low := first.fuel if first.flying else first.ammo if first.ammo_days > 0.0 else 100.0
	var show_ammo := s.units.size() == 1 and first.side == army.player and low < 99.0
	# Under the bars, one to four dots: how strong it is (see Rating).
	var level := rating.dots_of_all(s.units) if rating != null else 0
	var dot := maxi(3, roundi(3.6 * pixel)) if level > 0 else 0
	var plate := (rows + int(show_ammo)) * (high + gap) + gap + (dot + gap if dot > 0 else 0)
	draw_rect(Rect2(-half - gap, top, (half + gap) * 2, plate), Color(0.04, 0.05, 0.06, 0.85 * s.alpha))
	var chosen := s.units.filter(func(q: Unit) -> bool: return _chosen.has(q)).size()
	var y := top + gap
	for i in rows:
		var q := s.units[i]
		_draw_bar(q.strength, _strength_colour(q.strength), Rect2(-half, y, half * 2, high), s.alpha)
		if s.units.size() > 1:
			if q.side == army.player and q.ammo_days > 0.0 and q.ammo < Supply.LOW:
				draw_rect(Rect2(half + gap, y, high, high), ENEMY)
			if _chosen.has(q) and chosen < s.units.size():
				draw_rect(Rect2(-half - gap - high, y, high, high), SELECT)
		y += high + gap
	for i in Rating.MOST if dot > 0 else 0:
		var middle := Vector2((i - (Rating.MOST - 1) / 2.0) * dot * 1.7, top + plate - gap - dot / 2.0)
		draw_circle(middle, dot / 2.0, Color(Rating.COLOURS[level - 1] if i < level else Rating.EMPTY, s.alpha), true, -1.0, true)
	if show_ammo:
		var colour := Color(1.0, 0.62, 0.25) if first.flying else Color(0.55, 0.75, 1.0)
		_draw_bar(low, colour if low > Supply.LOW else Color(1.0, 0.35, 0.29),
				Rect2(-half, y, half * 2, high), s.alpha)
	return (top + plate) / pixel


## The country's flag, above the middle of the picture.
func _draw_flag(u: Unit, alpha: float) -> void:
	var middle := Vector2(0, _flag_y(u))
	draw_rect(Rect2(middle - Vector2(10.8, 7.4), Vector2(21.6, 14.8)), Color(OUTLINE, 0.9 * alpha))
	draw_texture_rect(Flags.of(politics.countries[u.side]), Rect2(middle - Vector2(10, 6.6), Vector2(20, 13.3)),
			false, Color(1, 1, 1, alpha))


## How high the middle of a unit's flag is: a balloon needs more room.
func _flag_y(u: Unit) -> float:
	return BALLOON_FLAG_Y if u.kind == "balloon" else FLAG_Y - LIFT if u.flying else FLAG_Y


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
	_chosen = {}
	for u in selected:
		_chosen[u] = true
	var by_hex := {}
	# Units outside the screen need no picture. (A little more room than
	# _nudge_apart gives, so that stacks at the edge stay whole.)
	var middle := Globe.wrap(_screen_middle())
	var reach := (get_viewport_rect().size / 2.0 + Vector2(80, 80)) / _zoom + Vector2(60, 60)
	for u in army.units:
		if absf(u.position.y - middle.y) > reach.y + 80.0 and absf(u.last_seen.y - middle.y) > reach.y:
			continue
		if Globe.gap_x(u.position.x, middle.x) > reach.x + 80.0 and Globe.gap_x(u.last_seen.x, middle.x) > reach.x:
			continue
		var seen := shown(u)
		if seen.is_empty():
			continue
		var alpha: float = seen[0]
		var at: Vector2 = seen[1]
		var s: Stack = null
		var key := ""
		if u.mobile:
			# With the units it was drawn with a moment ago, or those in its hex.
			key = "%d:%d:%d:%s" % [u.side, HexGrid.hex_at(at.x, at.y), int(alpha < 1.0), _how(u)]
			var before: Stack = old_stack.get(u)
			if before != null and before.units[0] != u:
				var with: Stack = _stack_of.get(before.units[0])
				if with != null and with.alpha == alpha and Globe.distance(with.at, at) < TOGETHER_KM \
						and _how(with.units[0]) == _how(u):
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
		if FIRST_SHOWN.get(u.line, 9) < FIRST_SHOWN.get(s.front.line, 9):
			s.front = u
	_nudge_apart(delta)
	for s in _stacks:
		var drawn := s.at + s.nudge / _zoom
		for u in s.units:
			_drawn[u] = drawn


## Only units that are on the same footing stand in one stack.
static func _how(u: Unit) -> String:
	return "flying" if u.flying else "airfield" if u.domain == "air" else "sea" if u.at_sea() else "land"


## The point of the map in the middle of the screen.
func _screen_middle() -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * (get_viewport_rect().size / 2.0)


func _nudge_apart(delta: float) -> void:
	# Only what is on screen matters.
	var middle := _screen_middle()
	var reach := (get_viewport_rect().size / 2.0 + Vector2(80, 80)) / _zoom
	var list: Array[Stack] = []
	for s in _stacks:
		var off := Globe.delta(Globe.wrap(middle), s.at).abs()
		s.on_screen = off.x < reach.x and off.y < reach.y
		if s.on_screen:
			list.append(s)
	var wanted := PackedVector2Array()
	wanted.resize(list.size())
	if not dots():
		if list.size() <= CROWD_MOST:
			for _pass in (3 if list.size() <= CROWD else 1):
				_push_apart(list, wanted, middle)
				_leave_buildings_free(list, wanted)
		else:
			_leave_buildings_free(list, wanted)
	var share := 1.0 - exp(-delta * 7.0)
	for i in list.size():
		# Never far from where it really is, however crowded it gets.
		list[i].nudge = list[i].nudge.lerp(wanted[i].limit_length(PICTURE * 1.3), share)


## Moves pictures that cover each other aside, once. The screen is cut into
## squares as wide as a picture, so each is only compared with its neighbours.
func _push_apart(list: Array[Stack], wanted: PackedVector2Array, middle: Vector2) -> void:
	var gap := PICTURE * scale_factor()
	var centre := Globe.wrap(middle)
	var squares := {}
	var square_of: Array[Vector2i] = []
	var passes := PackedByteArray()
	for i in list.size():
		var on_screen := Globe.delta(centre, list[i].at) * _zoom + wanted[i]
		var square := Vector2i((on_screen / gap).floor())
		square_of.append(square)
		passes.append(int(_passes(list[i])))
		if squares.has(square):
			squares[square].append(i)
		else:
			squares[square] = [i]
	for i in list.size():
		var a := list[i]
		for y in range(-1, 2):
			for x in range(-1, 2):
				for j: int in squares.get(square_of[i] + Vector2i(x, y), []):
					if j <= i:
						continue
					var b := list[j]
					if not (a.mobile or b.mobile):
						continue
					var apart := gap
					if a.front.side == b.front.side:
						if passes[i] or passes[j]:
							continue
						apart = gap * OWN_GAP
					var way := Globe.delta(a.at, b.at) * _zoom + wanted[j] - wanted[i]
					var d := way.length()
					if d >= apart:
						continue
					# Along the line between them (sideways if on the same spot).
					var dir := way / d if d > 1.0 else Vector2(1, 0)
					var push := dir * (apart - d) / 2.0
					if a.mobile:
						wanted[i] -= push * (1.0 if b.mobile else 2.0)
					if b.mobile:
						wanted[j] += push * (1.0 if a.mobile else 2.0)


## Is a stack on the march? (Units that wait beside a target stand still.)
static func _passes(s: Stack) -> bool:
	return s.mobile and s.front.is_moving()


## Units that stand still on a building are drawn beside it, so that both can be
## seen and clicked.
func _leave_buildings_free(list: Array[Stack], wanted: PackedVector2Array) -> void:
	if economy == null:
		return
	var gap := PICTURE * 0.5 * scale_factor() + 13.0
	for i in list.size():
		var s := list[i]
		if not s.mobile or s.front.is_moving() or s.front.flying:
			continue
		var h := HexGrid.hex_at(s.at.x, s.at.y)
		for direction in range(-1, 6):
			var near := h if direction < 0 else HexGrid.neighbour(h, direction)
			var f := economy.facility_at(near)
			if f == null:
				continue
			var way := Globe.delta(f.position, s.at) * _zoom + wanted[i]
			var d := way.length()
			if d < gap:
				wanted[i] += (way / d if d > 1.0 else Vector2.LEFT) * (gap - d)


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

## The oval a unit stands on (or flies over): whose side it is on.
func _draw_oval(u: Unit, alpha: float) -> void:
	var side := side_colour(u.side)
	UnitArt.ellipse(self, Vector2(0, 6), Vector2(18, 5.5), Color(side, 0.38 * alpha), Color(side, alpha), 2.4)
	if u.flying:
		UnitArt.ellipse(self, Vector2(0, 6), Vector2(11, 2.6), Color(0, 0, 0, 0.45 * alpha), Color(0, 0, 0, 0), 0)


func _strength_colour(value: float) -> Color:
	return Color(0.49, 0.86, 0.42) if value > 60 else (Color(1, 0.77, 0.3) if value > 30 else Color(1, 0.35, 0.29))


## One bar, `value` percent full, in whole pixels.
func _draw_bar(value: float, colour: Color, box: Rect2, alpha: float) -> void:
	draw_rect(box, Color(0.3, 0.33, 0.36, alpha))
	var full := roundf(box.size.x * clampf(value, 0.0, 100.0) / 100.0)
	draw_rect(Rect2(box.position, Vector2(maxf(full, 1.0), box.size.y)), Color(colour, alpha))
