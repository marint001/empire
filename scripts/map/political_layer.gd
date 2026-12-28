## PoliticalLayer: draws the cities and the names of the countries.
##
## Cities and villages are little pictures that lie on the map (TownArt, copied
## from MapSheet): the more people, the larger, and they grow and shrink with the
## map. Zoomed out they are dots. Names keep the same size on screen whatever
## the zoom, like the labels on a map app. Other countries' cities are always
## shown: they are known from maps and intelligence, even where the fog of war is
## dark.
extends Node2D

const NAME_OUTLINE := Color(0.05, 0.06, 0.08, 0.85)
const CITY_TEXT := Color(0.97, 0.97, 0.94)
const CITY_FONT_SIZE := 13
## Country names show when zoomed out further than this (the prototype: 0.9;
## a bit less here, so they do not cover the mountain range names).
const NAMES_UNTIL_ZOOM := 0.75
## Town names show when zoomed in closer than this; capitals a bit earlier.
## Towns that grew up during the game show later, and villages last.
const TOWN_NAMES_FROM_ZOOM := 0.45
const CAPITAL_NAMES_FROM_ZOOM := 0.3
const NEW_TOWNS_FROM_ZOOM := 0.6
const NEW_TOWN_NAMES_FROM_ZOOM := 1.2
const VILLAGES_FROM_ZOOM := 1.4
const VILLAGE_NAMES_FROM_ZOOM := 2.4
## Zoomed in closer than this, towns are pictures instead of dots.
const PICTURES_FROM_ZOOM := 1.6
## Km per picture pixel (the largest city is 76 wide, a hex 10 km), and the
## smallest a picture gets, in screen pixels per picture pixel.
const PICTURE_KM := 0.135
const SMALLEST := 0.42
const VILLAGE_TEXT := Color(0.82, 0.85, 0.82, 0.9)

## For the villages; set by the game.
var people: Population

var _politics: PoliticalMap
var _zoom := 1.0
var _always_name_countries := false
var _pictures := MapSheet.Pictures.new()


func _ready() -> void:
	_pictures.show_behind_parent = true  # under the names
	add_child(_pictures)
	_pictures.draw.connect(_draw_pictures)
	draw.connect(_pictures.queue_redraw)  # whenever this is drawn again


## The pictures of the towns.
func set_sheet(sheet: MapSheet) -> void:
	_pictures.sheet = sheet
	sheet.finished.connect(queue_redraw)


func set_politics(politics: PoliticalMap) -> void:
	_politics = politics
	politics.cities_changed.connect(queue_redraw)
	queue_redraw()


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


## On the political map, country names stay visible at every zoom.
func set_always_name_countries(on: bool) -> void:
	_always_name_countries = on
	queue_redraw()


func _km() -> float:
	return maxf(PICTURE_KM, SMALLEST / _zoom)


## How far the picture of a place reaches up from its middle, in screen pixels.
func _height_of(count: float) -> float:
	return (TownArt.CLASSES[TownArt.class_of(count)].reach * TownArt.SLANT + 5.0) * _km() * _zoom


func _draw_pictures() -> void:
	if _politics == null or _zoom < PICTURES_FROM_ZOOM:
		return
	if people != null and _zoom >= VILLAGES_FROM_ZOOM:
		for p in people.places:
			if p.city == null and p.people() >= people.data.village:
				_pictures.put(MapSheet.town_key(0, p.hex % TownArt.LOOKS, false), p.position, _km())
	for city in _politics.cities:
		var look := HexGrid.hex_at(city.position.x, city.position.y) % TownArt.LOOKS
		_pictures.put(MapSheet.town_key(TownArt.class_of(city.population * 1.0e6), look, city.is_capital), city.position, _km())


## Write the name of a place: beside its dot, or above its picture with a small
## disc in its owner's colour. (Units are drawn on the lower half of a town.)
func _name_town(font: Font, text: String, size: int, colour: Color, owner_colour: Color, height: float) -> void:
	var at := Vector2(9, 5) if size > 11 else Vector2(7, 4)
	if _zoom >= PICTURES_FROM_ZOOM:
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		at = Vector2(-wide / 2.0, -height - 3.0)
		if owner_colour.a > 0.0:
			at.x += 5.0
			draw_circle(at + Vector2(-8, -size * 0.35), 4.6, NAME_OUTLINE)
			draw_circle(at + Vector2(-8, -size * 0.35), 3.4, owner_colour)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, NAME_OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)


func _draw() -> void:
	if _politics == null:
		return
	var font := ThemeDB.fallback_font
	var to_screen := Vector2.ONE / _zoom  # undo the camera zoom

	var pictures := _zoom >= PICTURES_FROM_ZOOM
	# --- villages: a small pale dot
	if people != null and _zoom >= VILLAGES_FROM_ZOOM:
		for p in people.places:
			if p.city != null or p.people() < people.data.village:
				continue
			draw_set_transform(p.position, 0.0, to_screen)
			if not pictures:
				draw_circle(Vector2.ZERO, 3.0, NAME_OUTLINE)
				draw_circle(Vector2.ZERO, 2.0, VILLAGE_TEXT)
			if _zoom >= VILLAGE_NAMES_FROM_ZOOM:
				_name_town(font, p.name, 11, VILLAGE_TEXT, Color.TRANSPARENT, _height_of(p.people()))

	# --- cities: a square for the capital, a dot for towns, in the owner's colour
	for city in _politics.cities:
		if city.founded and _zoom < NEW_TOWNS_FROM_ZOOM:
			continue
		var colour := _politics.countries[city.owner].colour
		draw_set_transform(city.position, 0.0, to_screen)
		if pictures:
			pass
		elif city.is_capital:
			draw_rect(Rect2(-6, -6, 12, 12), NAME_OUTLINE)
			draw_rect(Rect2(-4.5, -4.5, 9, 9), colour)
			draw_rect(Rect2(-1.5, -1.5, 3, 3), Color.WHITE)
		else:
			# Bigger places get a bigger dot: a town of 20,000, a city of a million.
			var size := remap(clampf(log(city.population * 1.0e6) / log(10.0), 4.3, 6.0), 4.3, 6.0, 3.2, 5.4)
			draw_circle(Vector2.ZERO, size + 1.3, NAME_OUTLINE)
			draw_circle(Vector2.ZERO, size, colour)
		var show_name := _zoom >= (CAPITAL_NAMES_FROM_ZOOM if city.is_capital
				else NEW_TOWN_NAMES_FROM_ZOOM if city.founded else TOWN_NAMES_FROM_ZOOM)
		if show_name:
			_name_town(font, city.name, CITY_FONT_SIZE, CITY_TEXT, colour, _height_of(city.population * 1.0e6))

	# --- country names, in big spaced capitals
	if _zoom < NAMES_UNTIL_ZOOM or _always_name_countries:
		var size := int(clampf(_zoom * 70.0, 15.0, 40.0))
		for c in _politics.country_list():
			if c.land == 0:
				continue
			var text := " ".join(c.name.to_upper().split(""))
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			# Write it a little above the middle of the land, so it does not
			# sit on the capital's marker (the prototype did the same).
			draw_set_transform(c.label_position - Vector2(0, 40), 0.0, to_screen)
			var at := Vector2(-width / 2.0, size / 3.0)
			draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, NAME_OUTLINE)
			draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c.colour.lightened(0.35))
	draw_set_transform(Vector2.ZERO)
