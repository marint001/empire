## Waters: whose sea it is.
##
## As in the law of the sea of our time (the distances are real):
## - Territorial waters: up to 12 nautical miles (22 km) from the coast. They
##   belong to the country like its land.
## - Economic zone: up to 200 nautical miles (370 km) from the coast.
## - Beyond that are the high seas, which belong to nobody.
## Where two countries are closer together, the line lies in the middle: each
## place at sea goes with the coast that is nearest. So whoever captures a coast
## has the waters in front of it, too.
##
## Somebody else can take control of a place at sea (`held`): warships do that by
## sailing there, and so can sandbox mode. Troop ships and merchants cannot pass
## through waters that an enemy holds in this way, until a warship of their own
## takes them back: see Army.look_at_seas.
## After a peace everybody gets their own waters back.
class_name Waters
extends RefCounted

## These places at sea have another holder now.
signal changed(hexes: PackedInt32Array)

enum Band { NONE, TERRITORIAL, ECONOMIC }
const NAUTICAL_MILE := 1.852
const TERRITORIAL_KM := 12.0 * NAUTICAL_MILE
const ECONOMIC_KM := 200.0 * NAUTICAL_MILE

## Places at sea under the control of a country that they do not belong to:
## hex -> country.
var held := {}

var _politics: PoliticalMap
# For every hex at sea the nearest land hex (-1: land, or the high seas), and
# which band it lies in.
var _coast := PackedInt32Array()
var _band := PackedByteArray()


func setup(politics: PoliticalMap, world: WorldMap, field: WarField) -> void:
	_politics = politics
	_coast = field.nearest_coast(world.hex_land, ECONOMIC_KM)
	_band = MapTables.sea_bands(_coast, HexGrid.SIZE, HexGrid.WIDTH, HexGrid.ROW_SPACING, TERRITORIAL_KM)
	politics.territory_changed.connect(_forget_the_gone)


func band(hex: int) -> Band:
	return _band[hex] as Band if hex >= 0 else Band.NONE


## The country a place at sea belongs to (0: nobody, or it is land).
func rightful(hex: int) -> int:
	return _politics.owner[_coast[hex]] if hex >= 0 and _coast[hex] >= 0 else 0


## The country that controls a place at sea now.
func holder(hex: int) -> int:
	return held[hex] if held.has(hex) else rightful(hex)


## The hexes at sea that go with a land hex on the coast.
func before(coast: int) -> PackedInt32Array:
	return MapTables.before_coast(_coast, coast, HexGrid.SIZE, ceili(ECONOMIC_KM / HexGrid.ROW_SPACING) + 1)


## A country takes control of places at sea. (On the high seas there is nothing
## to control.) Returns how many have changed hands.
func claim(side: int, hexes: PackedInt32Array) -> int:
	var out := PackedInt32Array()
	for h in hexes:
		if h < 0 or _band[h] == Band.NONE or holder(h) == side:
			continue
		if rightful(h) == side:
			held.erase(h)
		else:
			held[h] = side
		out.append(h)
	if not out.is_empty():
		changed.emit(out)
	return out.size()


## Peace between two countries: each has its own waters again.
func give_back(a: int, b: int) -> void:
	var out := PackedInt32Array()
	for h: int in held.keys():
		if (held[h] == a and rightful(h) == b) or (held[h] == b and rightful(h) == a):
			held.erase(h)
			out.append(h)
	if not out.is_empty():
		changed.emit(out)


# A country without land holds no sea either; and nobody "holds" their own.
func _forget_the_gone() -> void:
	for h: int in held.keys():
		if _politics.countries[held[h]].land == 0 or held[h] == rightful(h):
			held.erase(h)


## Territorial waters around a place, within `km`.
func near(at: Vector2, km: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for h in Population._hexes_around(at, km):
		if _band[h] == Band.TERRITORIAL:
			out.append(h)
	return out


## How much sea a country controls, in km²: [territorial waters, economic zone].
func area(side: int) -> Array[float]:
	var count := [0, 0, 0]
	var bytes := _holders()
	for band_here: int in [Band.TERRITORIAL, Band.ECONOMIC]:
		count[band_here] = MapTables.count_pairs(bytes, side, band_here)
	var each := HexGrid.WIDTH * HexGrid.ROW_SPACING
	return [count[Band.TERRITORIAL] * each, count[Band.ECONOMIC] * each] as Array[float]


## What it says about a place at sea when the mouse is over it.
func describe(hex: int) -> String:
	if hex < 0 or _politics.owner[hex] > 0:
		return ""
	if _band[hex] == Band.NONE:
		return "High seas"
	var own := _politics.countries[rightful(hex)].name if rightful(hex) > 0 else ""
	if own == "":
		return ""
	var text := "%s of %s" % ["Territorial waters" if _band[hex] == Band.TERRITORIAL else "Economic zone", own]
	return "%s, held by %s" % [text, _politics.countries[held[hex]].name] if held.has(hex) else text


## A small picture with one pixel per hex for the map: who controls it (red) and
## which band it lies in (green).
func image() -> Image:
	return Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_RG8, _holders())


# Two bytes for each hex: who controls it, and its band.
func _holders() -> PackedByteArray:
	var bytes := MapTables.sea_holders(_coast, _politics.owner, _band)
	for h: int in held:
		bytes[h * 2] = held[h]
	return bytes



func colour_of(hex: int) -> Color:
	return Color8(holder(hex) if _band[hex] != Band.NONE else 0, _band[hex], 0)
