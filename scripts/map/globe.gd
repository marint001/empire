## Globe: distance and direction on a map that wraps around east to west.
##
## The world is a cylinder: going east past x = 5,120 km brings you back at
## x = 0. So the shortest way between two points may cross that join, and
## plain a.distance_to(b) would give the long way round. Use these instead
## whenever the two points could be on different sides of the join.
##
## The join lies in the middle of the ocean, at least 300 km from any land,
## so things that only happen on land (borders, roads, rivers, buildings)
## never meet it. Ships, routes, sight and the camera do.
class_name Globe

static var WIDTH := 5120.0
static var HALF := WIDTH / 2.0


## Only for MapPlan.
static func set_size(width_km: float) -> void:
	WIDTH = width_km
	HALF = width_km / 2.0


## The same point with x between 0 and 5,120.
static func wrap(p: Vector2) -> Vector2:
	if p.x >= 0.0 and p.x < WIDTH:
		return p
	return Vector2(fposmod(p.x, WIDTH), p.y)


## The shortest step from a to b (b - a, going over the join if that is shorter).
static func delta(a: Vector2, b: Vector2) -> Vector2:
	var d := b - a
	if d.x > HALF:
		d.x -= WIDTH
	elif d.x < -HALF:
		d.x += WIDTH
	return d


## The shortest distance between two points, in km.
static func distance(a: Vector2, b: Vector2) -> float:
	return delta(a, b).length()


static func distance_squared(a: Vector2, b: Vector2) -> float:
	return delta(a, b).length_squared()


## The east-west distance between two x values, in km.
static func gap_x(a: float, b: float) -> float:
	var d := absf(b - a)
	return WIDTH - d if d > HALF else d


## `points` as one unbroken line starting from `from`, for drawing: where the
## line crosses the join it runs on past the edge of the map instead of
## jumping back to the other side. (MapView draws the map side by side, so
## the part past the edge shows in the right place.)
static func unbroken(from: Vector2, points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([from])
	var last := from
	for p in points:
		last += delta(last, p)
		out.append(last)
	return out
