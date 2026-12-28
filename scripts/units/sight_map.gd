## SightMap: answers "can this country see that point?" quickly.
##
## Comparing a point with every city and unit of a country gets slow with
## hundreds of units. Instead the world is cut into 40 km squares, and each
## square lists only the sensors that could see into it. A question then
## looks at one short list. The few that see very far (aircraft) would be in
## hundreds of squares, so they have a list of their own.
class_name SightMap
extends RefCounted

const SQUARE_KM := 40.0
const WIDE_KM := 90.0
const COLUMNS := 128  # 5120 / 40: the squares close up around the world

# Square number -> Array of sensors [position, range in km].
var _squares := {}
# The sensors that see further than WIDE_KM.
var _wide: Array = []


## `sensors`: Array of [position (km), range (km)], as Army.sensors returns.
func _init(sensors: Array) -> void:
	for s: Array in sensors:
		var p: Vector2 = s[0]
		var r: float = s[1]
		if r > WIDE_KM:
			_wide.append(s)
			continue
		for row in range(floori((p.y - r) / SQUARE_KM), floori((p.y + r) / SQUARE_KM) + 1):
			for col in range(floori((p.x - r) / SQUARE_KM), floori((p.x + r) / SQUARE_KM) + 1):
				var key := row * COLUMNS + posmod(col, COLUMNS)
				if _squares.has(key):
					_squares[key].append(s)
				else:
					_squares[key] = [s]


func sees(p: Vector2) -> bool:
	var list: Variant = _squares.get(square_of(p))
	return (list != null and _any_sees(list, p)) or (not _wide.is_empty() and _any_sees(_wide, p))


static func _any_sees(list: Array, p: Vector2) -> bool:
	for s: Array in list:
		var r: float = s[1]
		if Globe.distance_squared(s[0], p) <= r * r:
			return true
	return false


static func square_of(p: Vector2) -> int:
	return floori(p.y / SQUARE_KM) * COLUMNS + posmod(floori(p.x / SQUARE_KM), COLUMNS)
