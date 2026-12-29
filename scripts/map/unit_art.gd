## UnitArt: the pictures of units, drawn in code (original art, like the
## prototype). UnitSheet draws each of them once, for the map; a Picture shows
## one in a window.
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
	paint(on, kind, UNIFORM.get(country.bloc, UNIFORM.west), country.colour, facing, alpha)


## The same with the colours of the uniform and of the country given. (Where the
## country's colour shows, on balloons and ships, is also written down in
## UnitPainter::paint_stack: on the map those parts are coloured there.)
static func paint(on: CanvasItem, kind: String, uniform: Color, colour: Color, facing: float, alpha: float) -> void:
	var team := Color(colour, minf(colour.a, alpha))
	var cloth := Color(uniform, alpha)
	var dark := Color(0.12, 0.11, 0.1, alpha)
	match kind:
		"infantry":
			for x in [-9.0, 0.0, 9.0]:
				soldier(on, Vector2(x * facing, 0), facing, cloth, dark)
		"cavalry":
			horse_and_rider(on, facing, cloth, dark, alpha)
		"artillery":
			field_gun(on, facing, dark, cloth, alpha)
		"infantry_mg":
			for x in [-10.0, -3.0]:
				soldier(on, Vector2(x * facing, 0), facing, cloth, dark)
			machine_gun(on, facing, dark, alpha)
		"truck":
			truck(on, facing, cloth, dark)
		"apc":
			carrier(on, facing, cloth, dark)
		"armoured_car":
			armoured_car(on, facing, cloth, dark)
		"tank_first":
			first_tank(on, facing, cloth, dark)
		"tank":
			tank(on, facing, cloth, dark, 15.0)
		"sp_gun":
			gun_on_tracks(on, facing, cloth, dark)
		"rockets":
			rocket_truck(on, facing, cloth, dark)
		"aa_gun":
			sky_gun(on, facing, cloth, dark, alpha)
		"aa_missile":
			missile_launcher(on, facing, cloth, dark, alpha)
		"ballistic_missile":
			ballistic_launcher(on, facing, cloth, dark, alpha)
		"cruise_missile":
			cruise_launcher(on, facing, cloth, dark, alpha)
		"radar_station":
			radar(on, facing, cloth, dark, alpha)
		"monoplane":
			old_plane(on, facing, cloth, dark, 1, 1.0)
		"biplane":
			old_plane(on, facing, cloth, dark, 2, 1.0)
		"biplane_bomber":
			old_plane(on, facing, cloth, dark, 2, 1.3)
		"prop_fighter":
			propeller_plane(on, facing, cloth, dark, 0)
		"twin_prop":
			propeller_plane(on, facing, cloth, dark, 1)
		"prop_bomber":
			propeller_plane(on, facing, cloth, dark, 2)
		"twin_jet":
			jet(on, facing, cloth, dark, "straight")
		"swept_jet":
			jet(on, facing, cloth, dark, "swept")
		"delta":
			jet(on, facing, cloth, dark, "delta")
		"modern_jet":
			jet(on, facing, cloth, dark, "modern")
		"stealth_fighter":
			jet(on, facing, Color(0.4, 0.43, 0.46, alpha), dark, "modern")
		"jet_bomber":
			big_jet(on, facing, cloth, dark, false)
		"swing_bomber":
			big_jet(on, facing, cloth, dark, true)
		"flying_wing":
			flying_wing(on, facing, Color(0.3, 0.33, 0.37, alpha), dark)
		"drone":
			drone(on, facing, Color(0.72, 0.74, 0.74, alpha), dark)
		"fort":
			fort(on, alpha)
		"balloon":
			balloon(on, team, dark, alpha)
		"troop_ship":
			troop_ship(on, facing, team, dark, alpha)
		"old_battleship":
			_warship(on, facing, 20.0, 7.0, team, alpha)
			_turret(on, Vector2(11, -4), 8.0, facing, alpha)
			_turret(on, Vector2(-12, -4), -8.0, facing, alpha)
			_box(on, -6, -9, 12, 5, facing, HULL.lightened(0.15), alpha)
			for x: float in [-3.0, 3.0]:
				_box(on, x - 1.5, -17, 3, 8, facing, HULL.darkened(0.35), alpha)
			_mast(on, 8, -20, facing, team, dark)
		"battleship":
			_warship(on, facing, 20.5, 7.5, team, alpha)
			_turret(on, Vector2(14, -4), 9.0, facing, alpha)
			_turret(on, Vector2(8, -7.5), 9.0, facing, alpha)
			_turret(on, Vector2(-14, -4), -9.0, facing, alpha)
			_box(on, -8, -9, 13, 5, facing, HULL.lightened(0.15), alpha)
			_box(on, 0, -17, 4.5, 8, facing, HULL.lightened(0.25), alpha)
			_box(on, -6, -14, 4, 5, facing, HULL.darkened(0.35), alpha)
			_mast(on, 1, -22, facing, team, dark)
		"missile_ship":
			_warship(on, facing, 21.0, 6.5, team, alpha)
			_turret(on, Vector2(15, -4), 5.0, facing, alpha)
			for x: float in [7.0, 9.5, 12.0]:
				_box(on, x - 1, -5, 1.8, 2, facing, HULL.darkened(0.45), alpha)
			_shape(on, [Vector2(-10, -3), Vector2(-8, -12), Vector2(3, -14), Vector2(6, -3)], facing, Color(HULL.lightened(0.2), alpha))
			_box(on, -3, -11, 3.5, 3, facing, HULL.darkened(0.3), alpha)
			_mast(on, -4, -21, facing, team, dark)
		"torpedo_boat":
			_warship(on, facing, 14.0, 4.5, team, alpha)
			_box(on, 3, -7, 4, 4, facing, HULL.lightened(0.2), alpha)
			for x: float in [-6.0, -1.0]:
				_box(on, x, -10, 2.4, 7, facing, HULL.darkened(0.4), alpha)
			_mast(on, 6, -14, facing, team, dark)
		"destroyer":
			_warship(on, facing, 18.0, 5.5, team, alpha)
			_turret(on, Vector2(11, -3.5), 6.0, facing, alpha)
			_turret(on, Vector2(-12, -3.5), -6.0, facing, alpha)
			_box(on, 1, -10, 6, 7, facing, HULL.lightened(0.2), alpha)
			for x: float in [-7.0, -3.0]:
				_box(on, x, -10, 2.6, 7, facing, HULL.darkened(0.35), alpha)
			_mast(on, 3, -18, facing, team, dark)
		"modern_destroyer":
			_warship(on, facing, 18.0, 5.5, team, alpha)
			_turret(on, Vector2(12, -3.5), 5.0, facing, alpha)
			_box(on, -1, -11, 7, 8, facing, HULL.lightened(0.25), alpha)
			_box(on, -8, -8, 6, 5, facing, HULL.lightened(0.05), alpha)
			_box(on, -15, -4.5, 6, 1.5, facing, HULL.darkened(0.4), alpha)
			_mast(on, 1, -19, facing, team, dark)
		"stealth_ship":
			_shape(on, [Vector2(-18, -3), Vector2(19, -3), Vector2(14, 4), Vector2(-16, 4)], facing, Color(HULL.darkened(0.1), alpha))
			_shape(on, [Vector2(-10, -3), Vector2(-6, -13), Vector2(1, -13), Vector2(7, -3)], facing, Color(HULL.lightened(0.15), alpha))
			_shape(on, [Vector2(-4, -13), Vector2(-3, -17), Vector2(-1, -17), Vector2(0, -13)], facing, team)
			_wake(on, 19.0, alpha)
		"submarine":
			_shape(on, [Vector2(-19, 1), Vector2(-15, -2), Vector2(14, -2), Vector2(19, 1), Vector2(14, 4), Vector2(-15, 4)], facing, Color(0.2, 0.23, 0.25, alpha))
			_box(on, -3, -8, 7, 6, facing, Color(0.26, 0.3, 0.32), alpha)
			_turret(on, Vector2(8, -2), 4.0, facing, alpha)
			_mast(on, 0, -15, facing, team, dark)
			_wake(on, 18.0, alpha)
		"modern_submarine":
			_shape(on, [Vector2(-20, 1), Vector2(-12, -3), Vector2(12, -3.5), Vector2(18, -1), Vector2(18, 2), Vector2(12, 4), Vector2(-12, 3.5)], facing, Color(0.13, 0.15, 0.17, alpha))
			_shape(on, [Vector2(4, -3), Vector2(5, -10), Vector2(10, -10), Vector2(10, -3)], facing, Color(0.18, 0.2, 0.23, alpha))
			_box(on, -19, -5, 2.5, 5, facing, Color(0.18, 0.2, 0.23), alpha)
			_mast(on, 7, -16, facing, team, dark)
			_wake(on, 18.0, alpha)
		"carrier":
			_shape(on, [Vector2(-20, -3), Vector2(21, -3), Vector2(15, 4), Vector2(-17, 4)], facing, Color(HULL.darkened(0.15), alpha))
			_shape(on, [Vector2(-23, -6), Vector2(24, -6), Vector2(22, -3), Vector2(-22, -3)], facing, Color(0.33, 0.35, 0.36, alpha))
			_box(on, 1, -14, 6, 8, facing, HULL.lightened(0.2), alpha)
			for x: float in [-17.0, -10.0, 13.0]:
				_shape(on, [Vector2(x - 3, -6.5), Vector2(x, -8.5), Vector2(x + 3, -6.5)], facing, Color(0.75, 0.78, 0.8, alpha))
			_mast(on, 4, -21, facing, team, dark)
			_wake(on, 21.0, alpha)
		"gunboat":
			_warship(on, facing, 12.0, 4.5, team, alpha)
			_turret(on, Vector2(7, -3), 5.0, facing, alpha)
			_box(on, -5, -8, 8, 5, facing, Color(0.82, 0.8, 0.72), alpha)
			_box(on, -3, -13, 2.4, 5, facing, HULL.darkened(0.35), alpha)
			_mast(on, 3, -14, facing, team, dark)


static func soldier(on: CanvasItem, at: Vector2, f: float, cloth: Color, dark: Color) -> void:
	on.draw_line(at + Vector2(-1.5, 5), at + Vector2(-1, -1), dark, 1.4)    # legs
	on.draw_line(at + Vector2(1.5, 5), at + Vector2(1, -1), dark, 1.4)
	on.draw_rect(Rect2(at + Vector2(-2.2, -8), Vector2(4.4, 7.5)), cloth)    # coat
	on.draw_circle(at + Vector2(0, -10.5), 2.2, Color(0.85, 0.7, 0.55, cloth.a))  # head
	on.draw_rect(Rect2(at + Vector2(-2.6, -13.4), Vector2(5.2, 1.8)), dark)  # cap
	on.draw_line(at + Vector2(2 * f, -1), at + Vector2(4.5 * f, -15), dark, 1.2)  # rifle


# Vehicles. All face right when f is 1; x is multiplied by f to turn them round.

## A shape given facing right, turned round if needed.
static func _shape(on: CanvasItem, points: Array, f: float, colour: Color) -> void:
	var out := PackedVector2Array()
	for p: Vector2 in points:
		out.append(Vector2(p.x * f, p.y))
	if f < 0.0:
		out.reverse()  # keep the points going the same way round
	on.draw_colored_polygon(out, colour)
	out.append(out[0])
	on.draw_polyline(out, colour.darkened(0.55), 0.9)


static func _wheels(on: CanvasItem, xs: Array, f: float, r: float, dark: Color) -> void:
	for x: float in xs:
		on.draw_circle(Vector2(x * f, 5.0 - r), r, dark)
		on.draw_circle(Vector2(x * f, 5.0 - r), r * 0.4, Color(0.5, 0.5, 0.46, dark.a))


static func _tracks(on: CanvasItem, from: float, to: float, f: float, dark: Color) -> void:
	_shape(on, [Vector2(from, 1), Vector2(from + 2, -1.5), Vector2(to - 2, -1.5), Vector2(to, 1), Vector2(to - 3, 5.5), Vector2(from + 3, 5.5)], f, dark)
	for x in range(int(from) + 4, int(to) - 2, 5):
		on.draw_circle(Vector2(x * f, 2.6), 1.9, Color(0.42, 0.42, 0.38, dark.a))


static func machine_gun(on: CanvasItem, f: float, dark: Color, alpha: float) -> void:
	on.draw_line(Vector2(5 * f, -3), Vector2(2 * f, 5), dark, 1.3)      # tripod
	on.draw_line(Vector2(5 * f, -3), Vector2(9 * f, 5), dark, 1.3)
	on.draw_line(Vector2(3 * f, -3.5), Vector2(9 * f, -4.2), Color(0.35, 0.4, 0.33, alpha), 3.4)  # water jacket
	on.draw_line(Vector2(9 * f, -4.2), Vector2(15 * f, -4.8), dark, 1.3)


static func truck(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	_shape(on, [Vector2(-15, 1), Vector2(-15, -11), Vector2(-12, -13), Vector2(2, -13), Vector2(4, -11), Vector2(4, 1)], f, cloth)  # canvas
	_shape(on, [Vector2(4, 1), Vector2(4, -9), Vector2(9, -9), Vector2(10, -4), Vector2(16, -3), Vector2(16, 1)], f, cloth.darkened(0.25))  # cab
	_shape(on, [Vector2(5.5, -4), Vector2(5.5, -7.5), Vector2(8, -7.5), Vector2(8.8, -4)], f, Color(0.7, 0.82, 0.88, cloth.a))
	_wheels(on, [-11.0, -5.0, 11.0], f, 3.3, dark)


static func carrier(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	_shape(on, [Vector2(-15, 0), Vector2(-15, -8), Vector2(8, -8), Vector2(17, -2), Vector2(16, 0)], f, cloth.darkened(0.12))
	_tracks(on, -15, 16, f, dark)
	_shape(on, [Vector2(-4, -8), Vector2(-3, -11.5), Vector2(4, -11.5), Vector2(5, -8)], f, cloth.darkened(0.25))
	on.draw_line(Vector2(4 * f, -10), Vector2(14 * f, -11), dark, 1.3)


static func armoured_car(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	_shape(on, [Vector2(-14, 1), Vector2(-14, -5), Vector2(-8, -8), Vector2(5, -8), Vector2(8, -4), Vector2(15, -3), Vector2(15, 1)], f, cloth.darkened(0.12))
	_shape(on, [Vector2(-6, -8), Vector2(-5, -13), Vector2(2, -13), Vector2(3, -8)], f, cloth.darkened(0.25))
	on.draw_line(Vector2(2 * f, -10.5), Vector2(10 * f, -11), dark, 1.4)
	_wheels(on, [-9.0, 10.0], f, 3.8, dark)


static func first_tank(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	# The slanted shape of 1917, with the track all the way round.
	_shape(on, [Vector2(-17, 3), Vector2(-13, -4), Vector2(3, -11), Vector2(16, -7), Vector2(17, -4), Vector2(8, 5.5), Vector2(-13, 5.5)], f, dark.lightened(0.15))
	_shape(on, [Vector2(-13, 2.5), Vector2(-10, -3), Vector2(3, -8.5), Vector2(13, -5.5), Vector2(6, 3.5), Vector2(-11, 3.5)], f, cloth.darkened(0.1))
	_shape(on, [Vector2(-4, 1), Vector2(-4, -4), Vector2(4, -4), Vector2(4, 1)], f, cloth.darkened(0.3))  # side gun
	on.draw_line(Vector2(4 * f, -1.5), Vector2(12 * f, -2), dark, 1.8)


static func tank(on: CanvasItem, f: float, cloth: Color, dark: Color, barrel: float) -> void:
	_shape(on, [Vector2(-16, -1), Vector2(-14, -5), Vector2(11, -5), Vector2(17, -1)], f, cloth.darkened(0.12))
	_tracks(on, -17, 17, f, dark)
	_shape(on, [Vector2(-8, -5), Vector2(-6, -11), Vector2(3, -11), Vector2(7, -5)], f, cloth)
	on.draw_line(Vector2(5 * f, -8.5), Vector2((5 + barrel) * f, -9.5), dark.lightened(0.1), 2.0)


static func gun_on_tracks(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	_shape(on, [Vector2(-16, -1), Vector2(-15, -5), Vector2(12, -5), Vector2(16, -1)], f, cloth.darkened(0.12))
	_tracks(on, -16, 16, f, dark)
	_shape(on, [Vector2(-14, -5), Vector2(-14, -13), Vector2(-2, -13), Vector2(2, -5)], f, cloth)
	on.draw_line(Vector2(-3 * f, -9.5), Vector2(17 * f, -18), dark.lightened(0.1), 2.4)


static func rocket_truck(on: CanvasItem, f: float, cloth: Color, dark: Color) -> void:
	_shape(on, [Vector2(-15, 1), Vector2(-15, -2), Vector2(16, -2), Vector2(16, 1)], f, cloth.darkened(0.3))
	_shape(on, [Vector2(6, -2), Vector2(6, -9), Vector2(13, -9), Vector2(16, -2)], f, cloth.darkened(0.12))  # cab
	_shape(on, [Vector2(-14, -4), Vector2(2, -13), Vector2(5, -8), Vector2(-11, 0)], f, cloth)  # launcher, raised
	for i in 3:
		on.draw_circle(Vector2((2.2 + i * 1.1) * f, -12 + i * 1.7), 0.9, dark)
	_wheels(on, [-11.0, -4.0, 11.0], f, 3.3, dark)


# Aircraft, seen from the side and a little from above.

static func _propeller(on: CanvasItem, x: float, y: float, f: float, dark: Color) -> void:
	ellipse(on, Vector2(x * f, y), Vector2(1.6, 6.5), Color(0.85, 0.85, 0.8, 0.4 * dark.a), Color(0, 0, 0, 0), 0)
	on.draw_line(Vector2(x * f, y - 6), Vector2(x * f, y + 6), dark, 1.1)


## Wood and canvas, with one wing or two.
static func old_plane(on: CanvasItem, f: float, cloth: Color, dark: Color, wings: int, size: float) -> void:
	var canvas := cloth.lightened(0.25)
	_shape(on, [Vector2(-17, -6), Vector2(-16, -7.5), Vector2(6, -9), Vector2(12, -8), Vector2(12, -2.5), Vector2(4, -2)], f, cloth)
	_shape(on, [Vector2(-18, -6), Vector2(-19, -13), Vector2(-15, -12.5), Vector2(-12.5, -7)], f, canvas)  # tail
	_shape(on, [Vector2(-20, -5.5), Vector2(-12, -5.5), Vector2(-13, -7), Vector2(-19, -7)], f, canvas.darkened(0.1))
	on.draw_circle(Vector2(-3.5 * f, -10), 1.9, Color(0.85, 0.7, 0.55, cloth.a))  # pilot
	var half := 4.5 * size
	if wings == 2:
		_shape(on, [Vector2(2 - half, -2), Vector2(3 + half, -3), Vector2(5 + half, -1), Vector2(4 - half, 0)], f, canvas.darkened(0.12))
		for x: float in [2.5 - half * 0.7, 3.5 + half * 0.7]:
			on.draw_line(Vector2(x * f, -2), Vector2((x + 0.8) * f, -14), dark, 0.9)  # struts
	_shape(on, [Vector2(2 - half, -14), Vector2(3 + half, -15), Vector2(6 + half, -12.5), Vector2(4 - half, -11.5)], f, canvas)
	if size > 1.0:  # two engines between the wings
		for x: float in [0.0, 8.0]:
			on.draw_line(Vector2((x - 3) * f, -6.5), Vector2((x + 2) * f, -7), dark.lightened(0.15), 3.0)
			_propeller(on, x + 3, -7, f, dark)
	else:
		_propeller(on, 13.5, -5.5, f, dark)
	on.draw_line(Vector2(5 * f, -2), Vector2(7 * f, 2), dark, 1.2)
	on.draw_circle(Vector2(7 * f, 2.6), 2.5, dark)


## All metal, with propellers: 0 fighter, 1 two engines, 2 heavy bomber.
static func propeller_plane(on: CanvasItem, f: float, cloth: Color, dark: Color, size: int) -> void:
	var metal := cloth.lerp(Color(0.6, 0.63, 0.65, cloth.a), 0.5)
	var long := 16.0 + size * 2.0
	_shape(on, [Vector2(-long, -5), Vector2(-long, -7), Vector2(-2, -9 - size), Vector2(long - 6, -8 - size), Vector2(long - 1, -5), Vector2(long - 6, -1.5), Vector2(-2, -1)], f, metal)
	_shape(on, [Vector2(-long, -6), Vector2(-long - 1, -14 - size), Vector2(-long + 4, -14 - size), Vector2(-long + 7, -7)], f, metal.darkened(0.15))
	_shape(on, [Vector2(-5 + size * 3, -8.5 - size), Vector2(-3 + size * 3, -12 - size), Vector2(2 + size * 3, -12 - size), Vector2(5 + size * 3, -8.5 - size)], f, Color(0.7, 0.85, 0.9, cloth.a))
	_shape(on, [Vector2(6, -4), Vector2(-1, -4), Vector2(-9 - size * 2, 4 + size), Vector2(-3 - size * 2, 4 + size)], f, metal.darkened(0.25))  # near wing
	if size == 0:
		_propeller(on, long, -5, f, dark)
	for i in size:
		var x := 4.0 - i * 5.0
		var y := -2.0 + i * 3.0
		on.draw_line(Vector2((x - 5) * f, y), Vector2((x + 2) * f, y), dark.lightened(0.2), 3.4)
		_propeller(on, x + 3, y, f, dark)


static func jet(on: CanvasItem, f: float, cloth: Color, dark: Color, wing: String) -> void:
	var metal := cloth.lerp(Color(0.6, 0.64, 0.68, cloth.a), 0.65)
	on.draw_circle(Vector2(-18 * f, -4.5), 2.2, Color(1.0, 0.6, 0.25, 0.8 * cloth.a))  # exhaust
	_shape(on, [Vector2(-17, -2.5), Vector2(-17, -7), Vector2(2, -8.5), Vector2(12, -6.5), Vector2(20, -4), Vector2(11, -2), Vector2(-5, -1.5)], f, metal)
	_shape(on, [Vector2(3, -8), Vector2(5.5, -10.8), Vector2(9, -10), Vector2(12.5, -6.6)], f, Color(0.65, 0.82, 0.9, cloth.a))
	match wing:
		"straight":
			_shape(on, [Vector2(4, -4), Vector2(-2, -4), Vector2(-5, 5), Vector2(-1, 5)], f, metal.darkened(0.25))
			on.draw_line(Vector2(-4 * f, 0), Vector2(4 * f, 0), dark.lightened(0.2), 3.2)  # engine in the wing
			_shape(on, [Vector2(-16, -6.5), Vector2(-18, -14), Vector2(-14, -14), Vector2(-9, -7)], f, metal.darkened(0.1))
		"swept":
			_shape(on, [Vector2(3, -4), Vector2(-4, -4), Vector2(-14, 5), Vector2(-9, 5)], f, metal.darkened(0.25))
			_shape(on, [Vector2(-14, -6.5), Vector2(-20, -15), Vector2(-16, -15), Vector2(-7, -7)], f, metal.darkened(0.1))
		"delta":
			_shape(on, [Vector2(4, -4), Vector2(-14, -4), Vector2(-14, 5), Vector2(-11, 5)], f, metal.darkened(0.25))
			_shape(on, [Vector2(-15, -6.5), Vector2(-19, -15), Vector2(-15, -15), Vector2(-4, -7.5)], f, metal.darkened(0.1))
		"modern":
			_shape(on, [Vector2(8, -4), Vector2(3, -3), Vector2(-7, 5), Vector2(-11, 5), Vector2(-12, -3.5)], f, metal.darkened(0.25))
			_shape(on, [Vector2(-9, -7), Vector2(-17, -15), Vector2(-20, -15), Vector2(-17, -6.5)], f, metal.darkened(0.1))
			_shape(on, [Vector2(-13, -4), Vector2(-20, 1), Vector2(-23, 1), Vector2(-18, -4)], f, metal.darkened(0.3))


static func big_jet(on: CanvasItem, f: float, cloth: Color, dark: Color, sharp: bool) -> void:
	var metal := cloth.lerp(Color(0.6, 0.64, 0.68, cloth.a), 0.65)
	var nose := -4.0 if sharp else -5.5
	_shape(on, [Vector2(-21, -5), Vector2(-20, -7.5), Vector2(12, -9.5), Vector2(18, -8), Vector2(24 if sharp else 21, nose), Vector2(16, -3), Vector2(-8, -2.5)], f, metal)
	_shape(on, [Vector2(13, -9.2), Vector2(14.5, -10.6), Vector2(17.5, -9.2), Vector2(18, -8)], f, Color(0.65, 0.82, 0.9, cloth.a))
	_shape(on, [Vector2(-17, -7), Vector2(-23, -17), Vector2(-19, -17), Vector2(-10, -7.8)], f, metal.darkened(0.1))
	_shape(on, [Vector2(6, -5), Vector2(-2, -5), Vector2(-16 if sharp else -13, 6), Vector2(-11 if sharp else -7, 6)], f, metal.darkened(0.25))
	for x: float in ([-6.0] if sharp else [-1.0, -6.0]):
		var y := -1.0 if x > -3.0 else 2.6
		on.draw_line(Vector2((x - 3) * f, y), Vector2((x + 4) * f, y), dark.lightened(0.2), 3.0)


static func flying_wing(on: CanvasItem, f: float, metal: Color, dark: Color) -> void:
	_shape(on, [Vector2(19, -7), Vector2(-15, -17), Vector2(-20, -15), Vector2(-11, -9.5), Vector2(-15, -6), Vector2(-10, -2.5), Vector2(-18, 5), Vector2(-12, 5.5)], f, metal)
	_shape(on, [Vector2(11, -7), Vector2(3, -10), Vector2(-6, -8), Vector2(-6, -5), Vector2(3, -4.5)], f, metal.lightened(0.12))
	on.draw_line(Vector2(10 * f, -7.6), Vector2(6 * f, -8.8), dark, 1.3)


static func drone(on: CanvasItem, f: float, metal: Color, dark: Color) -> void:
	_shape(on, [Vector2(1, -5), Vector2(-3, -5), Vector2(-10, 6), Vector2(-7.5, 6)], f, metal.darkened(0.2))  # long thin wings
	_shape(on, [Vector2(-1, -7), Vector2(-3, -7), Vector2(-8, -16), Vector2(-6, -16)], f, metal.darkened(0.1))
	_shape(on, [Vector2(-16, -5), Vector2(-14, -7), Vector2(6, -9), Vector2(14, -9), Vector2(17, -6), Vector2(12, -3.5), Vector2(-6, -3.5)], f, metal)
	_shape(on, [Vector2(-13, -6.5), Vector2(-19, -13), Vector2(-16.5, -13), Vector2(-9, -7)], f, metal.darkened(0.15))
	on.draw_circle(Vector2(11 * f, -3.2), 1.7, dark)  # camera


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


## An anti-aircraft gun: a long barrel pointing at the sky, on a round platform.
static func sky_gun(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	var steel := Color(0.36, 0.4, 0.38, alpha)
	on.draw_line(Vector2(-11, 5), Vector2(11, 5), dark, 2.2)                       # cross-shaped feet
	on.draw_line(Vector2(-7, 2), Vector2(7, 7), dark, 1.6)
	on.draw_rect(Rect2(Vector2(-3, -3), Vector2(6, 8)), steel)                     # pedestal
	on.draw_line(Vector2(-4 * f, 0), Vector2(12 * f, -17), dark, 4.2)              # barrel
	on.draw_line(Vector2(-4 * f, 0), Vector2(12 * f, -17), steel.lightened(0.2), 2.6)
	on.draw_circle(Vector2(0, -3), 3.4, steel.lightened(0.1))
	soldier(on, Vector2(-11 * f, 0), f, cloth, dark)


## Two missiles raised on a launcher.
static func missile_launcher(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	var white := Color(0.88, 0.88, 0.84, alpha)
	on.draw_rect(Rect2(Vector2(-13, -1), Vector2(26, 5)), cloth.darkened(0.15))    # carrier
	for x: float in [-9.0, -3.0, 3.0, 9.0]:
		on.draw_circle(Vector2(x, 5), 2.4, dark)
	for i in 2:
		var foot := Vector2((-8 + i * 6) * f, -2 - i)
		var tip := foot + Vector2(11 * f, -14)
		on.draw_line(foot, tip, dark, 4.4)
		on.draw_line(foot, tip, white, 2.8)
		on.draw_circle(tip, 1.6, Color(0.75, 0.25, 0.2, alpha))
		on.draw_line(foot + Vector2(-2 * f, -3), foot + Vector2(4 * f, 1), dark, 1.6)  # fins


## A long vehicle with one big missile, half raised.
static func ballistic_launcher(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	_shape(on, [Vector2(-17, 1), Vector2(-17, -2), Vector2(17, -2), Vector2(17, 1)], f, cloth.darkened(0.3))
	_shape(on, [Vector2(9, -2), Vector2(9, -8), Vector2(14, -8), Vector2(17, -2)], f, cloth.darkened(0.12))  # cab
	var white := Color(0.88, 0.88, 0.84, alpha)
	on.draw_line(Vector2(-13 * f, -3), Vector2(3 * f, -18), dark, 6.6)
	on.draw_line(Vector2(-13 * f, -3), Vector2(3 * f, -18), white, 4.8)
	_shape(on, [Vector2(1.2, -20), Vector2(4.8, -16), Vector2(8.5, -23)], f, Color(0.75, 0.25, 0.2, alpha))  # its nose
	_shape(on, [Vector2(-16, -4), Vector2(-11, -8.5), Vector2(-14.5, -10)], f, cloth.darkened(0.2))  # fins
	_wheels(on, [-13.0, -7.0, 6.0, 12.0], f, 3.0, dark)


## A vehicle with a slanting box of four tubes, and one missile leaving it.
static func cruise_launcher(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	_shape(on, [Vector2(-16, 1), Vector2(-16, -2), Vector2(16, -2), Vector2(16, 1)], f, cloth.darkened(0.3))
	_shape(on, [Vector2(8, -2), Vector2(8, -8), Vector2(13, -8), Vector2(16, -2)], f, cloth.darkened(0.12))  # cab
	_shape(on, [Vector2(-15, -3), Vector2(1, -11), Vector2(4, -5), Vector2(-12, 2)], f, cloth)  # tubes
	for i in 2:
		on.draw_circle(Vector2((1.8 + i * 1.5) * f, -9.4 + i * 2.8), 1.2, dark)
	var white := Color(0.88, 0.88, 0.84, alpha)
	on.draw_line(Vector2(4 * f, -14), Vector2(15 * f, -19.5), dark, 3.8)
	on.draw_line(Vector2(4 * f, -14), Vector2(15 * f, -19.5), white, 2.4)
	on.draw_line(Vector2(8 * f, -19), Vector2(11 * f, -14.5), dark, 1.6)  # wings
	_wheels(on, [-12.0, -6.0, 4.0, 11.0], f, 3.0, dark)


## A dish on a tower, and a hut.
static func radar(on: CanvasItem, f: float, cloth: Color, dark: Color, alpha: float) -> void:
	var steel := Color(0.72, 0.74, 0.74, alpha)
	_shape(on, [Vector2(-15, 5), Vector2(-15, -2), Vector2(-6, -2), Vector2(-6, 5)], f, cloth)
	_shape(on, [Vector2(-16, -2), Vector2(-10.5, -5.5), Vector2(-5, -2)], f, cloth.darkened(0.3))
	for x: float in [-1.0, 9.0]:
		on.draw_line(Vector2(x * f, 5), Vector2(4 * f, -9), dark, 1.6)
	on.draw_line(Vector2(0.8 * f, 0), Vector2(7.2 * f, 0), dark, 1.1)
	_shape(on, [Vector2(-3, -21), Vector2(2, -17), Vector2(6, -12), Vector2(9, -5), Vector2(3, -8), Vector2(-1.5, -13.5)], f, steel)
	on.draw_line(Vector2(3 * f, -13), Vector2(11 * f, -18), dark, 1.2)
	on.draw_circle(Vector2(11 * f, -18), 1.5, Color(0.75, 0.25, 0.2, alpha))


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


## Warship grey.
const HULL := Color(0.52, 0.56, 0.6)


## The hull of a warship: `half` its length, `high` above the water at the bow.
static func _warship(on: CanvasItem, f: float, half: float, high: float, team: Color, alpha: float) -> void:
	_shape(on, [Vector2(-half, -3), Vector2(half * 0.5, -3), Vector2(half + 2.0, -high), Vector2(half - 3.0, 4), Vector2(-half + 2.0, 4)], f, Color(HULL, alpha))
	on.draw_line(Vector2((-half + 1.5) * f, 2.6), Vector2((half - 3.0) * f, 2.6), Color(team, team.a), 1.6)
	_wake(on, half, alpha)


static func _wake(on: CanvasItem, half: float, alpha: float) -> void:
	on.draw_line(Vector2(-half - 3.0, 5.5), Vector2(half + 3.0, 5.5), Color(0.85, 0.92, 1.0, 0.65 * alpha), 1.4)


static func _box(on: CanvasItem, x: float, y: float, wide: float, high: float, f: float, colour: Color, alpha: float) -> void:
	_shape(on, [Vector2(x, y), Vector2(x + wide, y), Vector2(x + wide, y + high), Vector2(x, y + high)], f, Color(colour, alpha))


## A gun turret; the barrel points forward, or back if `barrel` is below 0.
static func _turret(on: CanvasItem, at: Vector2, barrel: float, f: float, alpha: float) -> void:
	on.draw_line(Vector2(at.x * f, at.y - 1.6), Vector2((at.x + barrel) * f, at.y - 3.2), Color(0.2, 0.21, 0.23, alpha), 1.5)
	_box(on, at.x - 2.6, at.y - 3.0, 5.2, 3.4, f, HULL.darkened(0.12), alpha)


## A mast with the flag of the country.
static func _mast(on: CanvasItem, x: float, top: float, f: float, team: Color, dark: Color) -> void:
	on.draw_line(Vector2(x * f, -4), Vector2(x * f, top), dark, 1.1)
	on.draw_rect(Rect2(Vector2(minf(x * f, (x - 6.0) * f), top), Vector2(6, 4)), team)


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


static func ellipse(on: CanvasItem, centre: Vector2, radius: Vector2, fill: Color, line: Color, width: float, corners := 20) -> void:
	var points := PackedVector2Array()
	for i in corners:
		var a := i * TAU / corners
		points.append(centre + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	if fill.a > 0.0:
		on.draw_colored_polygon(points, fill)
	if width > 0.0 and line.a > 0.0:
		points.append(points[0])
		on.draw_polyline(points, line, width)
