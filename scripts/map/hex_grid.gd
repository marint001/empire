## HexGrid: the hexagon grid used for territory and building (10 km from hex to
## hex on the usual map; see MapPlan).
##
## Ported from the prototype. The hexes are "pointy-top" (a corner points up)
## and every odd row is shifted half a hex to the right.
##
## Each hex has one whole-number id: id = row * COLS + col. Plain numbers are
## cheap to store in big arrays (owner of each hex, fallout, and so on) and
## easy to send to worker threads.
##
##      col 0   col 1   col 2
##       /\      /\      /\
##      |  |    |  |    |  |     row 0
##       \/ \  / \/ \  / \/
##          |  |    |  |    |    row 1 (shifted half a hex right)
##           \/      \/
class_name HexGrid

## Width of a hex from flat side to flat side, in km.
static var WIDTH := 10.0
## Distance from the centre to a corner: width / sqrt(3), about 5.77 km.
static var RADIUS := 10.0 / sqrt(3.0)
## Distance between the centres of two rows: 1.5 x radius, about 8.66 km.
static var ROW_SPACING := 1.5 * RADIUS
## Number of columns and rows that cover the world. The
## columns wrap around: the hex to the right of the last column is column 0.
static var COLS := 512  # 5120 / 10
static var ROWS := 302  # ceil(2600 / 8.66) + 1
static var COUNT := COLS * ROWS
## Columns and rows together, as MapTables wants them.
static var SIZE := Vector2i(COLS, ROWS)

# Neighbour offsets (column change, row change) for even and odd rows,
# in the order: right, lower right, lower left, left, upper left, upper right.
const _NEIGHBOURS_EVEN_ROW := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1),
		Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1)]
const _NEIGHBOURS_ODD_ROW := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1),
		Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1)]


## Only for MapPlan.
static func set_size(width_km: float, height_km: float, hex_km: float) -> void:
	WIDTH = hex_km
	RADIUS = hex_km / sqrt(3.0)
	ROW_SPACING = 1.5 * RADIUS
	COLS = roundi(width_km / hex_km)
	ROWS = ceili(height_km / ROW_SPACING) + 1
	COUNT = COLS * ROWS
	SIZE = Vector2i(COLS, ROWS)


static func row_of(id: int) -> int:
	return id / COLS


static func col_of(id: int) -> int:
	return id % COLS


## The centre of a hex, in km.
static func center(id: int) -> Vector2:
	var row := id / COLS
	var col := id % COLS
	return Vector2(WIDTH * (col + 0.5 * (row & 1)), ROW_SPACING * row)


## The hex that contains the point (x, y) in km, or -1 north or south of the map.
## Works with "cube coordinates", a standard trick for hex grids
## (see redblobgames.com/grids/hexagons for a friendly explanation).
static func hex_at(x: float, y: float) -> int:
	var q := (sqrt(3.0) / 3.0 * x - y / 3.0) / RADIUS
	var r := (2.0 / 3.0 * y) / RADIUS
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	# Rounding all three can break the rule q + r + s = 0; fix the worst one.
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	var row := int(rr)
	var col := int(rq) + (row - (row & 1)) / 2
	if row < 0 or row >= ROWS:
		return -1
	return row * COLS + posmod(col, COLS)


## The neighbour of hex `id` in direction 0 to 5, or -1 at the north or south edge.
static func neighbour(id: int, direction: int) -> int:
	var row := id / COLS
	var col := id % COLS
	var offset: Vector2i = (_NEIGHBOURS_ODD_ROW if row & 1 else _NEIGHBOURS_EVEN_ROW)[direction]
	var c := col + offset.x
	var r := row + offset.y
	if r < 0 or r >= ROWS:
		return -1
	if c < 0:
		c += COLS
	elif c >= COLS:
		c -= COLS
	return r * COLS + c


## The 6 corners of a hex, in km, for drawing its outline.
static func corners(id: int) -> PackedVector2Array:
	var c := center(id)
	var points := PackedVector2Array()
	for i in 6:
		var angle := deg_to_rad(60.0 * i - 30.0)
		points.append(c + Vector2(cos(angle), sin(angle)) * RADIUS)
	return points
