## PoliticalLayer: draws the cities and the names of the countries.
##
## A country's name stands on a plate with its flag at its capital: a blue edge for
## the player's own, a red one for an enemy. Zoomed in, the plate has the name of the
## capital, with a star, and the towns and then the villages get their names.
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
## Zoomed out further than this, the plates have the names of the countries, and
## closer those of the capitals (on the political map: both).
const NAMES_UNTIL_ZOOM := 0.75
## Town names show when zoomed in closer than this. Towns that grew up during the
## game show later, and villages last.
const TOWN_NAMES_FROM_ZOOM := 0.5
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

# The plates: their size in pixels, and their colours.
const PLATE_HIGH := 21.0
const PLATE_FLAG := Vector2(21, 14)
const PLATE_GROUND := Color(0.07, 0.078, 0.06, 0.86)
const PLATE_EDGE := Color(0.45, 0.47, 0.37, 0.9)
const OWN_EDGE := Color(0.35, 0.7, 1.0)
const ENEMY_EDGE := Color(1.0, 0.32, 0.25)
## Far out, a country whose land is less than so many pixels across has no plate
## (your own and your enemies always do), and so many plates at most are drawn.
const SMALLEST_LAND := 26.0
const MOST_PLATES := 60

## For the villages; set by the game.
var people: Population

var _politics: PoliticalMap
var _zoom := 1.0
var _always_name_countries := false
var _no_country_names := false
# Whom the player plays.
var _player := 0
# The plates to draw: [country, text, size of the text, box around its capital], and
# what they cover, in pixels from the middle of the part.
var _shown_plates := []
var _taken: Array[Rect2] = []
var _pictures := MapSheet.Pictures.new()
# The plates lie over the units when zoomed out, and under them close by.
var _plates := Node2D.new()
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
	add_child(_plates)
	_plates.draw.connect(_draw_plates)
	draw.connect(_pictures.queue_redraw)  # whenever this is drawn again
	draw.connect(_plates.queue_redraw)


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


## On the political map, country names are there at every zoom.
func set_always_name_countries(on: bool) -> void:
	_always_name_countries = on
	queue_redraw()


## The page Battle zones has names of its own for the land.
func hide_country_names(on: bool) -> void:
	_no_country_names = on
	queue_redraw()


func set_player(id: int) -> void:
	_player = id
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
	_place_plates(font)
	for city in cities:
		if (city.is_capital and city.position == _politics.countries[city.owner].capital_position) \
				or _zoom < (NEW_TOWN_NAMES_FROM_ZOOM if city.founded else TOWN_NAMES_FROM_ZOOM):
			continue
		if _zoom < NAMES_UNTIL_ZOOM:  # (closer, plates are few)
			var wide := font.get_string_size(city.name, HORIZONTAL_ALIGNMENT_LEFT, -1, CITY_FONT_SIZE).x
			if _is_taken(Rect2(_from_middle(city.position) + Vector2(4, -8), Vector2(wide + 6.0, 16.0))):
				continue
		draw_set_transform(city.position, 0.0, to_screen)
		_name_town(font, city.name, CITY_FONT_SIZE, CITY_TEXT, _politics.countries[city.owner].colour,
				_height_of(city.population * 1.0e6))
	draw_set_transform(Vector2.ZERO)


## Where a place is on the screen, in pixels from the middle of the part drawn.
func _from_middle(place: Vector2) -> Vector2:
	return Globe.delta(_part.middle(), place) * _zoom


func _is_taken(box: Rect2) -> bool:
	return _taken.any(func(other: Rect2) -> bool: return other.intersects(box))


## The plates at the capitals. Yours comes first, then your enemies', then the
## biggest countries; a plate that would lie over another one is left out until you
## zoom in.
func _place_plates(font: Font) -> void:
	_taken.clear()
	_shown_plates.clear()
	var far := _zoom < NAMES_UNTIL_ZOOM
	_plates.z_index = int(_zoom < PICTURES_FROM_ZOOM)
	if far and _no_country_names:
		return
	var all := []  # [how important, country]
	for c in _politics.country_list():
		if c.land == 0 or not _part.has(c.capital_position):
			continue
		var close := c.id == _player or _politics.at_war(_player, c.id)
		if far and not close and sqrt(float(c.land)) * HexGrid.WIDTH * _zoom < SMALLEST_LAND:
			continue
		all.append([c.land + (10000000 if c.id == _player else 1000000 if close else 0), c])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for each: Array in all:
		if _taken.size() >= MOST_PLATES:
			break
		_place_plate(font, each[1], far)


func _place_plate(font: Font, c: Country, far: bool) -> void:
	var city := _politics.capital_of(c.id)
	var text := c.name
	if not far:
		text = "★ " + (city.name if city != null else c.name)
		if _always_name_countries and city != null:
			text += " · " + c.name
	var size := CITY_FONT_SIZE if not far or c.id == _player else 12
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	# Above the square of the capital, or above its picture.
	var up := 11.0 if _zoom < PICTURES_FROM_ZOOM else _height_of(city.population * 1.0e6) + 3.0 if city != null else 11.0
	var box := Rect2(Vector2(-(wide + PLATE_FLAG.x + 17.0) / 2.0, -up - PLATE_HIGH), Vector2(wide + PLATE_FLAG.x + 17.0, PLATE_HIGH))
	var middle := _from_middle(c.capital_position)
	if _is_taken(Rect2(box.position + middle, box.size)):
		return
	_taken.append(Rect2(box.position + middle, box.size).grow(3.0))
	_shown_plates.append([c, text, size, box])


func _draw_plates() -> void:
	var font := ThemeDB.fallback_font
	for plate: Array in _shown_plates:
		var c: Country = plate[0]
		var box: Rect2 = plate[3]
		var edge := OWN_EDGE if c.id == _player else ENEMY_EDGE if _politics.at_war(_player, c.id) else PLATE_EDGE
		_plates.draw_set_transform(c.capital_position, 0.0, Vector2.ONE / _zoom)
		_plates.draw_rect(box.grow(1.0), Color(0, 0, 0, 0.35))
		_plates.draw_rect(box, PLATE_GROUND)
		_plates.draw_rect(box, edge, false, 1.0 if edge == PLATE_EDGE else 1.6)
		_plates.draw_line(Vector2(0, box.end.y), Vector2(0, box.end.y + 5.0), edge, 1.6)
		_plates.draw_texture_rect(Flags.of(c), Rect2(box.position + Vector2(5.0, (PLATE_HIGH - PLATE_FLAG.y) / 2.0), PLATE_FLAG), false)
		_plates.draw_string(font, box.position + Vector2(PLATE_FLAG.x + 11.0, PLATE_HIGH / 2.0 + plate[2] * 0.36), plate[1],
				HORIZONTAL_ALIGNMENT_LEFT, -1, plate[2], CITY_TEXT)


func _square(middle: Vector2, half: float) -> Rect2:
	return Rect2(middle - Vector2(half, half) / _zoom, Vector2(half, half) * 2.0 / _zoom)
