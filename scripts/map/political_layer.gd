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
## Zoomed out further than this (only possible on a big map), small towns are not
## even dots: at half this zoom a town needs BIG_TOWN million people.
const ALL_TOWNS_FROM_ZOOM := 0.3
const BIG_TOWN := 1.5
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
var _part := DrawnPart.new()
# Where all towns and villages are, and for which list of them that is.
var _city_spots := PackedVector2Array()
var _city_spots_at := -1
var _village_spots := PackedVector2Array()


func _process(_delta: float) -> void:
	if _politics != null and _part.is_outside(self):
		queue_redraw()


## The cities on the screen (or a bit beside it).
func _cities_here() -> Array[City]:
	if _city_spots_at != _politics.cities_version or _city_spots.size() != _politics.cities.size():
		_city_spots_at = _politics.cities_version
		_city_spots.clear()
		for city in _politics.cities:
			_city_spots.append(city.position)
	var out: Array[City] = []
	for i in _part.inside(_city_spots):
		var city := _politics.cities[i]
		if (city.founded and _zoom < NEW_TOWNS_FROM_ZOOM) or (_zoom < ALL_TOWNS_FROM_ZOOM and not city.is_capital \
				and city.population < BIG_TOWN * (ALL_TOWNS_FROM_ZOOM / _zoom - 1.0)):
			continue
		out.append(city)
	return out


func _villages_here() -> Array[Population.Place]:
	var out: Array[Population.Place] = []
	if people == null or _zoom < VILLAGES_FROM_ZOOM:
		return out
	for i in range(_village_spots.size(), people.places.size()):  # places are only ever added
		_village_spots.append(people.places[i].position)
	for i in _part.inside(_village_spots):
		var p := people.places[i]
		if p.city == null and p.people() >= people.data.village:
			out.append(p)
	return out


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # for the dots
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
	for p in _villages_here():
		_pictures.put(MapSheet.town_key(0, p.hex % TownArt.LOOKS, false), p.position, _km())
	for city in _cities_here():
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
	_part.take(self)
	var villages := _villages_here()
	var cities := _cities_here()

	var pictures := _zoom >= PICTURES_FROM_ZOOM
	# --- a small pale dot for a village, a bigger one in the owner's colour for a
	# town, a square for the capital
	if not pictures:
		for p in villages:
			DrawnPart.dot(self, p.position, 3.0 / _zoom, NAME_OUTLINE)
			DrawnPart.dot(self, p.position, 2.0 / _zoom, VILLAGE_TEXT)
		for city in cities:
			if not city.is_capital:
				# Bigger places get a bigger dot: a town of 20,000, a city of a million.
				var size := remap(clampf(log(city.population * 1.0e6) / log(10.0), 4.3, 6.0), 4.3, 6.0, 3.2, 5.4)
				DrawnPart.dot(self, city.position, (size + 1.3) / _zoom, NAME_OUTLINE)
				DrawnPart.dot(self, city.position, size / _zoom, _politics.countries[city.owner].colour)
		for city in cities:
			if city.is_capital:
				# (Seen from very far away: a smaller one.)
				var size := 4.5 * clampf(_zoom / 0.2, 0.5, 1.0)
				draw_rect(_square(city.position, size + 1.5), NAME_OUTLINE)
				draw_rect(_square(city.position, size), _politics.countries[city.owner].colour)
				draw_rect(_square(city.position, size / 3.0), Color.WHITE)
	if _zoom >= VILLAGE_NAMES_FROM_ZOOM:
		for p in villages:
			draw_set_transform(p.position, 0.0, to_screen)
			_name_town(font, p.name, 11, VILLAGE_TEXT, Color.TRANSPARENT, _height_of(p.people()))
	for city in cities:
		if _zoom >= (CAPITAL_NAMES_FROM_ZOOM if city.is_capital
				else NEW_TOWN_NAMES_FROM_ZOOM if city.founded else TOWN_NAMES_FROM_ZOOM):
			draw_set_transform(city.position, 0.0, to_screen)
			_name_town(font, city.name, CITY_FONT_SIZE, CITY_TEXT, _politics.countries[city.owner].colour,
					_height_of(city.population * 1.0e6))

	# --- country names, in big spaced capitals
	if MapPlan.is_earth():
		if _zoom < NAMES_UNTIL_ZOOM or _always_name_countries:
			_name_lands(font)
	elif _zoom < NAMES_UNTIL_ZOOM or _always_name_countries:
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


func _square(middle: Vector2, half: float) -> Rect2:
	return Rect2(middle - Vector2(half, half) / _zoom, Vector2(half, half) * 2.0 / _zoom)


## The names of the countries of the Earth, each as large as its land allows. The
## biggest go first, and a name that would lie over another one is left out: it
## appears when you zoom in.
func _name_lands(font: Font) -> void:
	var all: Array = []  # [number of hexes, country, place]
	for c in _politics.country_list():
		if c.land > 0:
			for i in c.labels.size():
				if _part.has(c.labels[i][0]):
					all.append([c.labels[i][1], c, c.labels[i][0]])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var taken: Array[Rect2] = []
	for each: Array in all:
		var c: Country = each[1]
		var across := sqrt(float(each[0])) * HexGrid.WIDTH * _zoom * 1.25  # its land, in pixels
		if across < 9.0:
			break
		var text := " ".join(c.name.to_upper().split(""))
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x / 20.0
		var size := int(clampf(across / wide, 11.0, 34.0))
		var place: Vector2 = each[2]
		# (A box in pixels, measured from the middle of what is drawn.)
		var box := Rect2(Globe.delta(_part.middle(), place) * _zoom - Vector2(wide / 2.0, 0.6) * size, Vector2(wide, 1.2) * size)
		if taken.any(func(other: Rect2) -> bool: return other.intersects(box)):
			continue
		taken.append(box.grow(2.0))
		draw_set_transform(place, 0.0, Vector2.ONE / _zoom)
		var at := Vector2(-wide / 2.0, 0.33) * size
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, NAME_OUTLINE)
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c.colour.lightened(0.45))
	draw_set_transform(Vector2.ZERO)
