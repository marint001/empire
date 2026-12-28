## TownArt: small pictures of places, from a village to a city of millions, drawn
## in code (original art). A bigger place has more, taller and closer houses, and
## then chimneys; a capital has a domed palace. There are a few looks of each
## size, so that neighbouring towns are not twins.
##
## Pictures are about 80 pixels across around (0, 0) for the largest city, and
## less for smaller places, all to the same scale.
class_name TownArt

## From how many people on a place looks like this, and how far it reaches.
const CLASSES := [
	{"people": 0.0, "reach": 14.0, "houses": 4, "tall": 0.0},          # a village
	{"people": 12000.0, "reach": 20.0, "houses": 8, "tall": 0.05},    # a small town
	{"people": 60000.0, "reach": 26.0, "houses": 14, "tall": 0.2},     # a town
	{"people": 300000.0, "reach": 32.0, "houses": 23, "tall": 0.4},    # a city
	{"people": 1200000.0, "reach": 38.0, "houses": 34, "tall": 0.6},   # a great city
]
const LOOKS := 3
const WALLS := [Color(0.80, 0.74, 0.62), Color(0.72, 0.62, 0.50), Color(0.66, 0.40, 0.31), Color(0.85, 0.82, 0.75), Color(0.70, 0.67, 0.62)]
const ROOFS := [Color(0.62, 0.27, 0.20), Color(0.52, 0.24, 0.19), Color(0.36, 0.38, 0.43), Color(0.45, 0.33, 0.25), Color(0.68, 0.36, 0.24)]
## How flat the ground looks: we see it from above at a slant.
const SLANT := 0.62


static func class_of(people: float) -> int:
	var out := 0
	for i in CLASSES.size():
		if people >= CLASSES[i].people:
			out = i
	return out


static func draw(on: CanvasItem, size_class: int, look: int, capital: bool) -> void:
	var pen := BuildingArt.Pen.new(on, 1.0)
	var kind: Dictionary = CLASSES[size_class]
	var reach: float = kind.reach
	# (Its own dice, always the same: this is only how it looks.)
	var dice := RandomNumberGenerator.new()
	dice.seed = 100 * size_class + look + 7
	# Trodden ground, with soft edges, and two streets through it.
	for i in 5:
		pen.ellipse(Vector2(0, 0), Vector2(reach, reach * SLANT) * (1.06 - i * 0.05), Color(0.60, 0.55, 0.43, 0.2))
	var street := Color(0.78, 0.72, 0.58, 0.9)
	var turn := dice.randf_range(-0.35, 0.35)
	var along := Vector2(cos(turn), sin(turn) * SLANT)
	var across := Vector2(-sin(turn) * 0.9 + 0.35, cos(turn) * SLANT)
	pen.line(-along * reach, along * reach, street, 2.0)
	pen.line(-across * reach, across * reach, street, 2.0)
	# Where the houses stand: from the middle outwards, each with some room.
	var spots: Array[Vector2] = []
	var landmarks: Array[Vector2] = [Vector2(0, -1)]  # palace or church
	var room := reach * 1.55 / sqrt(float(kind.houses))
	for i in 4000:
		if spots.size() >= int(kind.houses):
			break
		var far := sqrt(dice.randf()) * reach * 0.92
		var angle := dice.randf() * TAU
		var p := Vector2(cos(angle) * far, sin(angle) * far * SLANT)
		if absf(p.cross(along)) < 1.6 or absf(p.cross(across.normalized())) < 1.8:
			continue  # the streets stay free
		var free := true
		for q in landmarks:
			free = free and Vector2(p.x - q.x, (p.y - q.y) / SLANT).length() > (12.0 if capital else 6.5)
		for q in spots:
			free = free and Vector2(p.x - q.x, (p.y - q.y) / SLANT).length() > room * (1.0 - i / 5000.0)
		if free:
			spots.append(p)
	# From back to front, so that those in front cover those behind them.
	var things: Array = spots.map(func(p: Vector2) -> Array: return [p, "house"])
	things.append([landmarks[0], "palace" if capital else "church"])
	for i in int(kind.houses) / 4 + 2:
		var angle := dice.randf() * TAU
		things.append([Vector2(cos(angle), sin(angle) * SLANT) * reach * dice.randf_range(0.85, 1.0), "tree"])
	for i in maxi(0, size_class - 1):
		things.append([Vector2(dice.randf_range(0.45, 0.8) * (1 if i % 2 else -1), dice.randf_range(-0.3, 0.25)) * reach, "works"])
	things.sort_custom(func(a: Array, b: Array) -> bool: return a[0].y < b[0].y)
	for thing: Array in things:
		var p: Vector2 = thing[0]
		match thing[1]:
			"house":
				var middle := 1.0 - Vector2(p.x, p.y / SLANT).length() / reach
				var wall: Color = WALLS[dice.randi() % WALLS.size()]
				var roof: Color = ROOFS[dice.randi() % ROOFS.size()]
				var w := dice.randf_range(5.0, 7.2)
				if dice.randf() < float(kind.tall) * (0.4 + middle):
					# A town house of several floors, with rows of windows.
					var h := dice.randf_range(7.5, 10.5) + middle * 6.0 * float(kind.tall)
					pen.box(p + Vector2(-w * 0.6, 1.5), w, h, 4.0, wall)
					for floor_y in range(2, int(h) - 1, 3):
						pen.line(p + Vector2(-w * 0.6 + 0.6, 1.5 - floor_y), p + Vector2(w * 0.4 - 0.6, 1.5 - floor_y), Color(0.24, 0.23, 0.26, 0.75), 1.0)
				else:
					pen.house(p + Vector2(-w * 0.6, 1.2), w, 3.6, 3.8, 3.0, wall, roof)
			"church":
				pen.house(p + Vector2(-1.5, 2), 6, 4, 3, 3, WALLS[3], ROOFS[2])
				pen.box(p + Vector2(-4, 2), 3, 8, 1.6, WALLS[3])
				pen.shape([p + Vector2(-4.3, -6), p + Vector2(-1.7, -14), p + Vector2(0.8, -6.6), p + Vector2(-1, -6)], ROOFS[2])
			"palace":
				var stone := Color(0.90, 0.87, 0.80)
				pen.box(p + Vector2(-9.5, 4), 17, 6, 4, stone)
				pen.box(p + Vector2(-4, 5), 6, 8, 3, stone.lightened(0.1))
				for i in 7:  # columns
					pen.line(p + Vector2(-8.7 + i * 2.6, 3.6), p + Vector2(-8.7 + i * 2.6, -1.4), stone.darkened(0.3), 0.7)
				pen.shape([p + Vector2(-4.6, -3), p + Vector2(-1, -5.6), p + Vector2(2.6, -3)], stone.darkened(0.12))
				pen.ellipse(p + Vector2(0.4, -5.5), Vector2(4.2, 5.4), Color(0.36, 0.55, 0.50))
				pen.box(p + Vector2(-3.8, -3.8), 8.4, 2, 0, stone)
				pen.line(p + Vector2(0.4, -10), p + Vector2(0.4, -15), Color(0.2, 0.2, 0.2), 0.7)
				pen.shape([p + Vector2(0.6, -15), p + Vector2(5, -13.8), p + Vector2(0.6, -12.6)], Color(0.92, 0.80, 0.35))
			"tree":
				pen.disc(p + Vector2(0, -1.4), 2.0, BuildingArt.LEAF.darkened(0.15))
				pen.disc(p + Vector2(-0.5, -2.0), 1.2, BuildingArt.LEAF.lightened(0.12))
			"works":
				pen.chimney(p + Vector2(3.4, -0.5), 1.8, 11, BuildingArt.BRICK)
				pen.box(p + Vector2(-4, 2), 8, 3.4, 3, BuildingArt.BRICK)
