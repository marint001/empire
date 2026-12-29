## BuildingArt: a small picture of each kind of building, drawn in code
## (original art). The map shows them up close, and the Build list next to
## each kind. draw() paints on whatever is being drawn at the moment: a map
## layer, or a Picture in a window.
##
## Pictures are about 48 x 40 pixels around (0, 0), with the ground at y = 10.
class_name BuildingArt

const BRICK := Color(0.62, 0.32, 0.24)
const STONE := Color(0.68, 0.65, 0.58)
const PLANK := Color(0.55, 0.40, 0.26)
const SLATE := Color(0.34, 0.37, 0.42)
const IRON := Color(0.36, 0.38, 0.40)
const GLASS := Color(1.0, 0.88, 0.52)
const LEAF := Color(0.25, 0.50, 0.24)
const SMOKE := Color(0.80, 0.80, 0.80)
const BLACK := Color(0.09, 0.09, 0.10)


## One picture in a window.
class Picture extends Control:
	var kind := ""

	func _init(what := "") -> void:
		kind = what
		custom_minimum_size = Vector2(64, 54)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_set_transform(Vector2(size.x / 2.0, size.y / 2.0 + 5.0), 0.0, Vector2.ONE * 1.15)
		BuildingArt.draw(self, kind)


static func draw(on: CanvasItem, kind: String, alpha := 1.0) -> void:
	var pen := Pen.new(on, alpha)
	pen.ground(Color(0.40, 0.36, 0.25) if kind != "farm" and kind != "rubber" else Color(0.36, 0.42, 0.22))
	match kind:
		"farm":
			for i in 5:  # rows of wheat in front
				pen.line(Vector2(-20 + i * 2, 5 + i * 1.9), Vector2(6 + i * 2.4, 5 + i * 1.9), Color(0.90, 0.76, 0.32), 1.3)
			pen.tank(Vector2(13, 3), 3.6, 17, Color(0.75, 0.76, 0.74))
			pen.house(Vector2(-13, 3), 19, 8, 7, 7, Color(0.70, 0.22, 0.17), SLATE)
			pen.box(Vector2(-6, 3), 5, 6, 0, Color(0.93, 0.90, 0.82))
		"rubber":
			pen.house(Vector2(-6, 0), 13, 6, 5, 5, PLANK, Color(0.72, 0.62, 0.38))
			for p: Vector2 in [Vector2(-16, 1), Vector2(14, 1), Vector2(-11, 8), Vector2(0, 9), Vector2(11, 8)]:
				pen.tree(p)
		"lumber":
			for p: Vector2 in [Vector2(-18, 1), Vector2(17, 0)]:
				pen.fir(p)
			pen.house(Vector2(-11, 3), 19, 7, 6, 6, PLANK, Color(0.42, 0.34, 0.28))
			pen.disc(Vector2(-2, -1), 4.0, Color(0.80, 0.82, 0.84))
			pen.disc(Vector2(-2, -1), 1.2, IRON)
			for p: Vector2 in [Vector2(6, 9), Vector2(11, 9), Vector2(16, 9), Vector2(8.5, 5), Vector2(13.5, 5)]:
				pen.disc(p, 2.7, PLANK.darkened(0.25))
				pen.disc(p, 1.8, Color(0.85, 0.68, 0.45))
		"coalmine", "oremine", "uranmine":
			var ore: Color = {"coalmine": BLACK, "oremine": Color(0.68, 0.34, 0.20),
					"uranmine": Color(0.46, 0.82, 0.30)}[kind]
			pen.heap(Vector2(14, 10), 9, 9, ore)
			pen.house(Vector2(-20, 4), 12, 8, 5, 5, BRICK, SLATE)
			# The pit head: a steel frame with the winding wheel on top.
			pen.line(Vector2(-7, -14), Vector2(-9, -3), BLACK, 0.8)  # the rope to the engine house
			pen.line(Vector2(-3, 6), Vector2(1, -17), IRON, 2.0)
			pen.line(Vector2(9, 6), Vector2(4, -17), IRON, 2.0)
			pen.line(Vector2(-1, -4), Vector2(7, -4), IRON, 1.3)
			pen.line(Vector2(-2, 1), Vector2(6.4, -4), IRON, 1.0)
			pen.line(Vector2(8, 1), Vector2(-1, -4), IRON, 1.0)
			pen.line(Vector2(0, -11), Vector2(5.5, -11), IRON, 1.3)
			pen.ring(Vector2(2.5, -18), 4.6, BLACK, 1.8)
			pen.line(Vector2(2.5, -22), Vector2(2.5, -14), BLACK, 0.8)
			pen.line(Vector2(-1.5, -18), Vector2(6.5, -18), BLACK, 0.8)
		"oilwell":
			pen.tank(Vector2(15, 6), 5.5, 8, Color(0.62, 0.28, 0.20))
			pen.house(Vector2(-21, 6), 10, 6, 4, 4, PLANK, SLATE)
			var wood := PLANK.lightened(0.12)
			pen.line(Vector2(-8, 8), Vector2(-1.5, -22), wood, 2.0)
			pen.line(Vector2(8, 8), Vector2(1.5, -22), wood, 2.0)
			for i in 4:  # cross beams, shorter towards the top
				var y := 8.0 - i * 7.5
				var w := 8.0 - i * 1.62
				var above := w - 1.62
				pen.line(Vector2(-w, y), Vector2(above, y - 7.5), wood.darkened(0.2), 1.0)
				pen.line(Vector2(w, y), Vector2(-above, y - 7.5), wood.darkened(0.2), 1.0)
				pen.line(Vector2(-above, y - 7.5), Vector2(above, y - 7.5), wood, 1.2)
			pen.ellipse(Vector2(0, 9), Vector2(6, 2), BLACK)
		"power", "oilpower":
			pen.chimney(Vector2(-13, -2), 3.6, 24, BRICK)
			if kind == "power":
				pen.chimney(Vector2(-5, -2), 3.6, 24, BRICK)
			pen.box(Vector2(-19, 6), 26, 13, 7, BRICK)
			for i in 4:
				pen.window(Vector2(-16.5 + i * 6, 3), 3, 7)
			if kind == "power":
				pen.heap(Vector2(16, 11), 7, 7, BLACK)
			else:
				pen.tank(Vector2(17, 8), 5, 9, Color(0.78, 0.78, 0.74))
			# Electricity.
			pen.shape([Vector2(13, -20), Vector2(8, -11), Vector2(12, -11), Vector2(9, -3), Vector2(17, -13), Vector2(12.5, -13), Vector2(16, -20)],
					Color(1.0, 0.86, 0.2))
		"consf":
			pen.chimney(Vector2(14, -1), 3.2, 22, BRICK)
			pen.box(Vector2(-19, 8), 32, 10, 6, BRICK.lightened(0.12))
			for i in 4:  # the sawtooth roof with its north lights
				var x := -19.0 + i * 8
				pen.shape([Vector2(x, -2), Vector2(x, -9), Vector2(x + 8, -2)], SLATE)
				pen.shape([Vector2(x, -9), Vector2(x + 6, -12), Vector2(x + 14, -5), Vector2(x + 8, -2)], SLATE.lightened(0.2))
				pen.window(Vector2(x + 2.4, 5), 3.4, 4.5)
		"indf":
			pen.chimney(Vector2(-17, -1), 3.4, 26, IRON)
			pen.chimney(Vector2(-10, -1), 3.4, 22, IRON)
			# The blast furnace.
			pen.shape([Vector2(8, 6), Vector2(10, -10), Vector2(12, -19), Vector2(17, -19), Vector2(19, -10), Vector2(21, 6)], IRON.darkened(0.1))
			pen.line(Vector2(9, -8), Vector2(20, -8), IRON.lightened(0.3), 1.2)
			pen.line(Vector2(11.5, -16), Vector2(0, -7), IRON.lightened(0.15), 2.2)
			pen.house(Vector2(-20, 8), 25, 10, 6, 6, Color(0.45, 0.40, 0.38), SLATE)
			pen.box(Vector2(-12, 8), 9, 7, 0, Color(1.0, 0.55, 0.15))
			pen.box(Vector2(-10, 8), 5, 5, 0, Color(1.0, 0.85, 0.40))
			pen.box(Vector2(12.5, 6), 4, 4, 0, Color(1.0, 0.60, 0.18))
		"milf":
			pen.chimney(Vector2(-15, -2), 3.2, 19, BRICK)
			pen.house(Vector2(-20, 4), 27, 9, 7, 6, STONE, Color(0.36, 0.42, 0.33))
			for i in 4:
				pen.window(Vector2(-17 + i * 6, 1), 2.6, 4)
			for i in 4:  # shells standing in a row
				var x := -16.0 + i * 5
				pen.box(Vector2(x, 12), 3.4, 5, 0, Color(0.85, 0.68, 0.30))
				pen.shape([Vector2(x, 7), Vector2(x + 1.7, 2.5), Vector2(x + 3.4, 7)], Color(0.30, 0.34, 0.30))
			# A finished gun.
			pen.line(Vector2(10, 8), Vector2(4.5, 11), PLANK, 2.0)
			pen.line(Vector2(10, 5), Vector2(22, -2), IRON.darkened(0.2), 2.6)
			pen.ring(Vector2(12, 7), 4.0, PLANK.darkened(0.2), 1.8)
			pen.disc(Vector2(12, 7), 1.2, IRON)
		"armybase":
			pen.house(Vector2(-21, 1), 24, 8, 6, 6, STONE, Color(0.55, 0.28, 0.2))  # barracks
			for i in 4:
				pen.window(Vector2(-18.5 + i * 5.4, -1.5), 2.6, 3.6)
			for x: float in [9.0, 17.0]:  # tents
				pen.shape([Vector2(x - 5, 4), Vector2(x, -4), Vector2(x + 5, 4)], Color(0.80, 0.76, 0.62))
				pen.shape([Vector2(x - 1.4, 4), Vector2(x, -3), Vector2(x + 1.4, 4)], Color(0.35, 0.32, 0.25))
			for i in 5:  # recruits on the drill ground
				UnitArt.soldier(on, Vector2(-14 + i * 7, 8), 1.0, Color(0.55, 0.50, 0.34, alpha), Color(0.12, 0.11, 0.1, alpha))
		"lab":
			pen.house(Vector2(-19, 5), 24, 13, 7, 6, STONE, SLATE)
			for i in 4:
				pen.window(Vector2(-16.5 + i * 5.6, 1), 3, 7)
			pen.box(Vector2(8, 7), 11, 5, 5, BRICK)  # observatory with a round roof
			pen.disc(Vector2(16, 0), 6.0, Color(0.72, 0.76, 0.78))
			pen.box(Vector2(8, 7), 11, 5, 0, BRICK)
			pen.line(Vector2(16, -1), Vector2(22, -9), BLACK, 2.2)  # telescope
		"nuclear":
			for x: float in [-13.0, 4.0]:  # cooling towers
				pen.shape([Vector2(x - 7, 6), Vector2(x - 4, -7), Vector2(x - 5, -15), Vector2(x + 5, -15), Vector2(x + 4, -7), Vector2(x + 7, 6)], Color(0.80, 0.80, 0.77))
				pen.shape([Vector2(x + 1.5, 6), Vector2(x + 1, -7), Vector2(x + 1.5, -15), Vector2(x + 5, -15), Vector2(x + 4, -7), Vector2(x + 7, 6)], Color(0.62, 0.62, 0.60))
				for i in 3:
					pen.disc(Vector2(x + i * 3.0, -17.0 - i * 2.5), 3.0 + i, Color(0.95, 0.95, 0.95, 0.6 - i * 0.15))
			pen.box(Vector2(12, 8), 9, 9, 3, STONE)  # reactor
			pen.disc(Vector2(16.5, -1), 4.5, Color(0.85, 0.85, 0.82))
		"airfield":
			pen.shape([Vector2(-19, 11), Vector2(12, 0), Vector2(21, 3), Vector2(-10, 13.5)], Color(0.58, 0.54, 0.42))  # runway
			pen.box(Vector2(-19, 2), 19, 5, 6, STONE)  # hangar with a round roof
			pen.ellipse(Vector2(-9.5, -3), Vector2(9.5, 6), SLATE)
			pen.box(Vector2(-15, 2), 11, 7, 0, BLACK)
			var wing := Color(0.86, 0.80, 0.62)  # a biplane
			pen.line(Vector2(2, 6), Vector2(17, 2), wing.darkened(0.25), 2.4)
			pen.line(Vector2(6, 0), Vector2(16, 8), wing, 2.6)
			pen.line(Vector2(6, -4), Vector2(16, 4), wing.lightened(0.15), 2.6)
			for x: float in [7.0, 15.0]:
				pen.line(Vector2(x, x * 0.8 - 8.8), Vector2(x, x * 0.8 - 4.8), PLANK, 0.8)
			pen.line(Vector2(2, 6), Vector2(1, 1), wing, 1.8)
			pen.line(Vector2(17.5, -1), Vector2(17.5, 5), BLACK, 1.0)
		"missile_plant":
			pen.house(Vector2(-22, 1), 27, 14, 8, 6, STONE, SLATE)  # the assembly hall
			pen.box(Vector2(-18, 1), 11, 8, 0, BLACK)
			pen.box(Vector2(9, 0), 11, 6, 5, BRICK)
			for i in 3:
				pen.window(Vector2(10.5 + i * 3.2, -3), 2, 2.4)
			# A missile on its trailer, on the way out.
			pen.line(Vector2(-14, 10), Vector2(12, 10), IRON.darkened(0.3), 2.0)
			for x: float in [-11.0, -7.0, 6.0, 10.0]:
				pen.disc(Vector2(x, 11.5), 1.8, BLACK)
			pen.line(Vector2(-15, 6.5), Vector2(11, 6.5), Color(0.86, 0.87, 0.84), 5.0)
			pen.shape([Vector2(11, 4), Vector2(18, 6.5), Vector2(11, 9)], Color(0.75, 0.22, 0.16))
			pen.shape([Vector2(-15, 6.5), Vector2(-18, 2.5), Vector2(-11, 4.5)], Color(0.45, 0.47, 0.46))
			pen.shape([Vector2(-15, 6.5), Vector2(-18, 10.5), Vector2(-11, 8.5)], Color(0.35, 0.37, 0.36))
		"shipyard":
			pen.shape([Vector2(-24, 6), Vector2(24, 6), Vector2(17, 12.5), Vector2(0, 14.5), Vector2(-17, 12.5)], Color(0.16, 0.36, 0.52))
			pen.house(Vector2(-22, 0), 13, 7, 5, 5, BRICK, SLATE)
			# A hull on the slipway, and the crane above it.
			pen.shape([Vector2(-9, 1), Vector2(21, 0), Vector2(17, 8), Vector2(-6, 8)], IRON)
			pen.shape([Vector2(-7.7, 4.6), Vector2(18.7, 4.6), Vector2(17, 8), Vector2(-6, 8)], Color(0.55, 0.20, 0.16))
			pen.box(Vector2(0, 0.6), 10, 4, 0, Color(0.85, 0.84, 0.78))
			pen.line(Vector2(-6, 2), Vector2(-6, -20), IRON.darkened(0.2), 2.0)
			pen.line(Vector2(-11, -19), Vector2(16, -19), IRON.darkened(0.2), 1.8)
			pen.line(Vector2(-6, -24), Vector2(14, -19), IRON, 0.9)
			pen.line(Vector2(12, -19), Vector2(12, -8), BLACK, 0.8)
			pen.box(Vector2(9.5, -5), 5, 3, 0, PLANK)
		"port":
			pen.shape([Vector2(-24, 6), Vector2(24, 6), Vector2(17, 12.5), Vector2(0, 14.5), Vector2(-17, 12.5)], Color(0.16, 0.36, 0.52))
			pen.box(Vector2(-23, 5), 30, 4, 7, STONE)  # the quay
			pen.house(Vector2(-20, 0), 14, 6, 5, 5, BRICK, SLATE)  # a warehouse
			pen.line(Vector2(3, 0), Vector2(3, -17), IRON.darkened(0.2), 2.0)  # a crane
			pen.line(Vector2(-2, -15), Vector2(16, -19), IRON.darkened(0.2), 1.7)
			pen.line(Vector2(14, -18.5), Vector2(14, -8), BLACK, 0.8)
			pen.shape([Vector2(9, 5), Vector2(23, 5), Vector2(21, 10), Vector2(11, 10)], IRON)  # a ship
			pen.box(Vector2(13, 5), 6, 3, 0, Color(0.85, 0.84, 0.78))
			pen.line(Vector2(16, 2), Vector2(16, -3), Color(0.55, 0.20, 0.16), 2.0)
		"aa_site":
			UnitArt.sky_gun(on, 1.0, Color(0.55, 0.50, 0.34, alpha), Color(0.12, 0.11, 0.1, alpha), alpha)
		"radar_site":
			UnitArt.radar(on, 1.0, Color(0.55, 0.50, 0.34, alpha), Color(0.12, 0.11, 0.1, alpha), alpha)
		"missile_site":
			UnitArt.ballistic_launcher(on, 1.0, Color(0.55, 0.50, 0.34, alpha), Color(0.12, 0.11, 0.1, alpha), alpha)
		"fort":
			UnitArt.fort(on, alpha)
		_:
			pen.house(Vector2(-10, 6), 18, 9, 7, 7, STONE, SLATE)


## Draws simple solid shapes, lit from the left and in front.
class Pen:
	var _on: CanvasItem
	var _alpha := 1.0

	func _init(on: CanvasItem, alpha: float) -> void:
		_on = on
		_alpha = alpha

	func _c(colour: Color) -> Color:
		return Color(colour, colour.a * _alpha)

	func shape(points: Array, colour: Color) -> void:
		_on.draw_colored_polygon(PackedVector2Array(points), _c(colour))

	func line(a: Vector2, b: Vector2, colour: Color, width: float) -> void:
		_on.draw_line(a, b, _c(colour), width, true)

	func disc(at: Vector2, r: float, colour: Color) -> void:
		_on.draw_circle(at, r, _c(colour), true, -1.0, true)

	func ring(at: Vector2, r: float, colour: Color, width: float) -> void:
		_on.draw_arc(at, r, 0, TAU, 20, _c(colour), width, true)

	func ellipse(at: Vector2, r: Vector2, colour: Color) -> void:
		var points := []
		for i in 20:
			points.append(at + Vector2(cos(i * TAU / 20.0) * r.x, sin(i * TAU / 20.0) * r.y))
		shape(points, colour)

	func ground(colour: Color) -> void:
		ellipse(Vector2(0, 7), Vector2(25, 8.5), Color(0, 0, 0, 0.35))
		ellipse(Vector2(0, 6), Vector2(24, 7.5), colour)

	## A block: `at` is its front corner on the left, on the ground.
	func box(at: Vector2, w: float, h: float, deep: float, colour: Color) -> void:
		var up := Vector2(0, -h)
		var back := Vector2(deep, -deep * 0.5)
		var right := Vector2(w, 0)
		if deep > 0.0:
			shape([at + right, at + right + back, at + right + back + up, at + right + up], colour.darkened(0.35))
			shape([at + up, at + up + back, at + up + back + right, at + up + right], colour.lightened(0.18))
		shape([at, at + right, at + right + up, at + up], colour)

	## A house with a pitched roof: wall height, roof height, depth.
	func house(at: Vector2, w: float, h: float, deep: float, roof: float, wall: Color, tiles: Color) -> void:
		var up := Vector2(0, -h)
		var back := Vector2(deep, -deep * 0.5)
		var right := Vector2(w, 0)
		var ridge := up + back * 0.5 + Vector2(0, -roof)
		shape([at + right, at + right + back, at + right + back + up, at + right + ridge, at + right + up], wall.darkened(0.35))
		shape([at, at + right, at + right + up, at + up], wall)
		shape([at + up + Vector2(-1, 0.8), at + right + up + Vector2(1, 0.8), at + right + ridge + Vector2(1, 0), at + ridge + Vector2(-1, 0)], tiles)
		line(at + ridge + Vector2(-1, 0), at + right + ridge + Vector2(1, 0), tiles.lightened(0.3), 0.9)

	func window(at: Vector2, w: float, h: float) -> void:
		box(at, w, h, 0, BuildingArt.GLASS)
		line(at + Vector2(w / 2.0, 0), at + Vector2(w / 2.0, -h), Color(0.25, 0.2, 0.16), 0.6)

	## A chimney with smoke; `at` is the middle of its foot.
	func chimney(at: Vector2, w: float, h: float, colour: Color) -> void:
		var top := at + Vector2(0, -h)
		for i in 3:
			disc(top + Vector2(2.5 + i * 3.6, -2.0 - i * 2.4), 2.0 + i * 0.8, Color(BuildingArt.SMOKE, 0.65 - i * 0.17))
		shape([at + Vector2(-w / 2, 0), at + Vector2(w / 2, 0), top + Vector2(w * 0.36, 0), top + Vector2(-w * 0.36, 0)], colour)
		shape([at + Vector2(w * 0.12, 0), at + Vector2(w / 2, 0), top + Vector2(w * 0.36, 0), top + Vector2(w * 0.08, 0)], colour.darkened(0.3))
		line(top + Vector2(-w * 0.42, 0.6), top + Vector2(w * 0.42, 0.6), colour.darkened(0.5), 1.4)

	## A round tank or silo; `at` is the middle of its foot.
	func tank(at: Vector2, r: float, h: float, colour: Color) -> void:
		ellipse(at, Vector2(r, r * 0.4), colour.darkened(0.2))
		box(at - Vector2(r, 0), r * 1.2, h, 0, colour)
		box(at + Vector2(r * 0.2, 0), r * 0.8, h, 0, colour.darkened(0.25))
		ellipse(at - Vector2(0, h), Vector2(r, r * 0.4), colour.lightened(0.25))

	func heap(at: Vector2, w: float, h: float, colour: Color) -> void:
		shape([at + Vector2(-w, 0), at + Vector2(-w * 0.2, -h), at + Vector2(w * 0.25, -h * 0.9), at + Vector2(w, 0)], colour)
		shape([at + Vector2(w * 0.1, 0), at + Vector2(w * 0.25, -h * 0.9), at + Vector2(w, 0)], colour.darkened(0.3))
		line(at + Vector2(-w * 0.7, -h * 0.3), at + Vector2(-w * 0.2, -h * 0.9), colour.lightened(0.25), 1.0)

	func tree(at: Vector2) -> void:
		line(at, at + Vector2(0, -7), BuildingArt.PLANK, 1.8)
		disc(at + Vector2(0, -10), 4.6, BuildingArt.LEAF.darkened(0.15))
		disc(at + Vector2(-1.2, -11.2), 3.0, BuildingArt.LEAF.lightened(0.15))

	func fir(at: Vector2) -> void:
		line(at, at + Vector2(0, -4), BuildingArt.PLANK, 1.6)
		for i in 3:
			var y := -3.0 - i * 4.0
			shape([at + Vector2(-5 + i, y), at + Vector2(0, y - 7), at + Vector2(5 - i, y)], BuildingArt.LEAF.darkened(0.25 - i * 0.1))
