## MapNoise: the random-looking but repeatable numbers the map is built from.
##
## Ported exactly from the browser prototype (functions h2, vn and fbm), so the
## same seed gives the same continent in both versions.
##
## - hash01(i, j): a "random" number from 0 to 1 for each whole-number grid point.
##   The same (i, j) always gives the same number.
## - value_noise(x, y): blends the hash values of the 4 surrounding grid points,
##   giving smooth hills of numbers between 0 and 1.
## - fbm(x, y, octaves): "fractal" noise. It adds several layers of value noise,
##   each one twice as detailed and half as strong, which looks like natural terrain.
class_name MapNoise

## Changing the seed gives a completely different map.
const SEED := 7

# JavaScript's Math.imul works on 32-bit whole numbers. GDScript's numbers are
# 64-bit, so after each multiplication we keep only the lowest 32 bits
# (`& MASK_32`). That makes the results match the prototype exactly.
const MASK_32 := 0xFFFFFFFF


static func hash01(i: int, j: int) -> float:
	var h := ((i & MASK_32) * 374761393 + (j & MASK_32) * 668265263 + SEED * 1013904223) & MASK_32
	h = ((h ^ (h >> 13)) * 1274126177) & MASK_32
	h ^= h >> 16
	return h / 4294967296.0


static func value_noise(x: float, y: float) -> float:
	var xi := floori(x)
	var yi := floori(y)
	var xf := x - xi
	var yf := y - yi
	# Smoothstep curves, so the blend has no visible creases.
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := yf * yf * (3.0 - 2.0 * yf)
	var a := hash01(xi, yi)
	var b := hash01(xi + 1, yi)
	var c := hash01(xi, yi + 1)
	var d := hash01(xi + 1, yi + 1)
	return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v


static func fbm(x: float, y: float, octaves: int) -> float:
	var amplitude := 0.5
	var frequency := 1.0
	var total := 0.0
	var total_amplitude := 0.0
	for i in octaves:
		# The offsets (17.3, 9.1) stop the layers from lining up with each other.
		total += amplitude * value_noise(x * frequency + i * 17.3, y * frequency - i * 9.1)
		total_amplitude += amplitude
		amplitude *= 0.5
		frequency *= 2.03
	return total / total_amplitude
