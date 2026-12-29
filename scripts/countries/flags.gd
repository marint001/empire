## Flags: the flag of each country as a small picture, made once from the
## "flag" entry in data/countries.json and used on the map and in the windows.
##
## A flag has a pattern in up to three colours, and may have an emblem on it
## (see the "_help" notes in the data file). All designs are original.
class_name Flags

const WIDTH := 48
const HEIGHT := 32
## Each pixel is worked out from this many points across, for smooth edges.
const FINE := 3
const EDGE := Color(0.05, 0.05, 0.06)

# Country name and flag (on the Earth it changes with the date) -> ImageTexture.
static var _made := {}


## The flag of a country.
static func of(c: Country) -> Texture2D:
	var key := "%s %s" % [c.name, c.flag] if c.code > 0 else c.name
	if not _made.has(key):
		_made[key] = _make(c)
	return _made[key]


static func _make(c: Country) -> ImageTexture:
	var colours: Array[Color] = []
	for rgb: Array in c.flag.get("colours", []):
		colours.append(Color8(int(rgb[0]), int(rgb[1]), int(rgb[2])))
	while colours.size() < 3:
		colours.append(c.colour if colours.is_empty() else colours[-1])
	var pattern: String = c.flag.get("pattern", "plain")
	var emblem: String = c.flag.get("emblem", "")
	var rgb: Array = c.flag.get("emblem_colour", [255, 255, 255])
	var emblem_colour := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
	var image := Image.create(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	for y in HEIGHT:
		for x in WIDTH:
			if x == 0 or y == 0 or x == WIDTH - 1 or y == HEIGHT - 1:
				image.set_pixel(x, y, EDGE)
				continue
			var sum := Color(0, 0, 0, 0)
			for k in FINE * FINE:
				# From 0 to 1.5 across and from 0 to 1 down.
				var p := Vector2(x + (k % FINE + 0.5) / FINE, y + (k / FINE + 0.5) / FINE) / HEIGHT
				sum += emblem_colour if _in_emblem(emblem, pattern, p) else colours[_part(pattern, p)]
			image.set_pixel(x, y, sum / (FINE * FINE))
	image.generate_mipmaps()  # so it stays smooth when drawn small
	return ImageTexture.create_from_image(image)


## Which of the three colours a point of the flag has.
static func _part(pattern: String, p: Vector2) -> int:
	match pattern:
		"across":  # three stripes lying down
			return mini(int(p.y * 3.0), 2)
		"upright":  # three stripes standing up
			return mini(int(p.x * 2.0), 2)
		"halves":  # two stripes lying down
			return 0 if p.y < 0.5 else 1
		"wedge":  # two stripes, and a triangle at the pole
			return 2 if p.x < 0.7 * (1.0 - absf(p.y - 0.5) * 2.0) else (0 if p.y < 0.5 else 1)
		"cross":  # a cross with a thin edge, nearer the pole
			var d := minf(absf(p.x - 0.55), absf(p.y - 0.5))
			return 1 if d < 0.09 else (2 if d < 0.15 else 0)
		"centred":  # the same with its middle in the middle of the flag
			var d := minf(absf(p.x - 0.75), absf(p.y - 0.5))
			return 1 if d < 0.09 else (2 if d < 0.15 else 0)
		"union":  # an upright cross over a slanting one
			var upright := minf(absf(p.x - 0.75), absf(p.y - 0.5))
			if upright < 0.16:
				return 1 if upright < 0.095 else 2
			var slanting := minf(absf(p.x / 1.5 - p.y), absf(p.x / 1.5 - (1.0 - p.y)))
			return 1 if slanting < 0.035 else (2 if slanting < 0.11 else 0)
		"diagonal":  # a band from corner to corner
			var d := absf(p.x / 1.5 - (1.0 - p.y))
			return 1 if d < 0.13 else (0 if p.x / 1.5 < 1.0 - p.y else 2)
		"waves":  # sea at the bottom
			return 1 if p.y > 0.66 + 0.05 * sin(p.x * 12.0) else 0
		"border":  # a frame
			return 1 if minf(minf(p.x, 1.5 - p.x), minf(p.y, 1.0 - p.y)) < 0.14 else 0
	return 0


static func _in_emblem(emblem: String, pattern: String, p: Vector2) -> bool:
	var middle := Vector2(0.24, 0.5) if pattern == "wedge" else Vector2(0.75, 0.5)
	if pattern == "waves":
		middle.y = 0.36
	var q := p - middle
	match emblem:
		"disc":
			return q.length() < 0.24
		"star":
			var size := 0.15 if pattern == "wedge" else 0.27
			# A five-pointed star: the edge runs from a point to the notch next to it.
			var angle := fposmod(q.angle() + PI / 2.0, TAU / 5.0)
			angle = minf(angle, TAU / 5.0 - angle)
			var tip := Vector2(size, 0)
			var notch := Vector2.from_angle(PI / 5.0) * size * 0.4
			var at := Vector2.from_angle(angle) * q.length()
			return (notch - tip).cross(at - tip) > 0.0
		"moon":
			return q.length() < 0.27 and (q - Vector2(0.11, 0)).length() > 0.22
		"plus":
			return minf(absf(q.x), absf(q.y)) < 0.09 and maxf(absf(q.x), absf(q.y)) < 0.29
		"diamond":
			return absf(q.x) * 0.75 + absf(q.y) < 0.27
	return false
