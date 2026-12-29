## TheaterLayer: the theaters and battle zones over the map while the Theaters
## window is open (Z). It shows one of the two at a time:
## - Theaters: each in a colour of its own, with its name, how many battle zones
##   it has, and the units there. The one that is picked has a white outline, and
##   thin lines show its battle zones.
## - Battle zones: only those of the picked theater have colours, and a number; the
##   rest of the world is dark.
## The numbers and colours are the same in the window.
class_name TheaterLayer
extends Node2D

const NAME_OUTLINE := Color(0.05, 0.06, 0.08, 0.95)
const GOLD := Color(1.0, 0.88, 0.55)
const PALE := Color(0.92, 0.95, 0.96)
const COLOURS_WIDE := 64
const DARK := Color(0.02, 0.03, 0.04, 0.62)
## What the player set, in short, under the names.
const FOCUS_WORDS := {Theaters.Focus.BALANCED: "", Theaters.Focus.OFFENSIVE: "offensive", Theaters.Focus.DEFENSIVE: "defensive"}

## Which zone each hex is in, for the shaders (see theaters.gdshader).
var areas: ImageTexture
## What is looked at: whole theaters or battle zones, and which one is picked (-1: none).
var whole := true
var theater := -1
var picked := -1

var _theaters: Theaters
var _army: Army
var _names := Node2D.new()
var _material := ShaderMaterial.new()
var _colours: Image
var _colour_texture: ImageTexture
var _marks: Image
var _mark_texture: ImageTexture
var _zoom := 1.0
var _counts := PackedInt32Array()
# What the colours were made for.
var _shown := []


func setup(theaters: Theaters, army: Army) -> void:
	_theaters = theaters
	_army = army
	visible = false
	_material.shader = load("res://shaders/theaters.gdshader")
	look_again()
	material = _material
	add_child(_names)
	_names.draw.connect(_draw_names)


## The zones have changed (at the start, and when a country is born).
func look_again() -> void:
	var theaters := _theaters
	var of_zone := PackedInt32Array()
	for zone: Dictionary in theaters.zones:
		of_zone.append(zone.theater)
	var picture := Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_RGB8, MapTables.zone_picture(theaters.zone_of_hex, of_zone))
	if areas == null:
		areas = ImageTexture.create_from_image(picture)
	else:
		areas.update(picture)
	var size := Vector2i(COLOURS_WIDE, maxi(1, ceili(theaters.zones.size() / float(COLOURS_WIDE))))
	_colours = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	_colour_texture = ImageTexture.create_from_image(_colours)
	_marks = Image.create(size.x, size.y, false, Image.FORMAT_RG8)
	_mark_texture = ImageTexture.create_from_image(_marks)
	_shown = []
	_material.set_shader_parameter("areas", areas)
	_material.set_shader_parameter("colours", _colour_texture)
	_material.set_shader_parameter("marks", _mark_texture)


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	_material.set_shader_parameter("zoom", zoom)
	_names.queue_redraw()


## The colour of a theater, and of a battle zone among those of its theater:
## numbers next to each other are far apart in colour.
func colour_of_theater(t: int) -> Color:
	return _nth_colour(_theaters.theaters[t].country * 0.29 + _number_of(t))


func colour_of_zone(zone: int) -> Color:
	return _nth_colour(0.4 + _theaters.theaters[_theaters.zones[zone].theater].zones.find(zone))


static func _nth_colour(n: float) -> Color:
	return Color.from_hsv(fposmod(0.57 + n * 0.381966, 1.0), 0.62 if fposmod(n, 2.0) < 1.0 else 0.8, 0.98 if fposmod(n, 3.0) < 2.0 else 0.78)


# Which of its country's theaters it is.
func _number_of(t: int) -> int:
	var number := 0
	for other in range(t - 1, -1, -1):
		if _theaters.theaters[other].country != _theaters.theaters[t].country:
			break
		number += 1
	return number


## Show what is picked now, and how many units are in each zone (Theaters.zones;
## see WarField.count_by_area).
func refresh(counts: PackedInt32Array) -> void:
	_counts = counts
	_names.queue_redraw()
	var now := [whole, theater, picked, _army.player]
	if now == _shown:
		return
	_shown = now
	for t in _theaters.theaters.size():
		var own: bool = _theaters.theaters[t].country == _army.player
		var colour := colour_of_theater(t)
		# (The player's own stand out most.)
		colour.a = 0.62 if t == theater else 0.5 if own else 0.27
		for zone: int in _theaters.theaters[t].zones:
			var at := Vector2i(zone % COLOURS_WIDE, zone / COLOURS_WIDE)
			if whole:
				_colours.set_pixelv(at, colour)
				_marks.set_pixelv(at, Color(float(t == theater), float(t == theater), 0))
			else:
				var of_zone := colour_of_zone(zone)
				of_zone.a = 0.66 if zone == picked else 0.46
				_colours.set_pixelv(at, of_zone if t == theater else DARK)
				_marks.set_pixelv(at, Color(float(zone == picked), float(t == theater), 0))
	_colour_texture.update(_colours)
	_mark_texture.update(_marks)


func _draw() -> void:
	draw_rect(Rect2(0, 0, WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM), Color.WHITE)


func _draw_names() -> void:
	var font := ThemeDB.fallback_font
	var to_screen := Vector2.ONE / _zoom
	if whole:
		var order := range(_theaters.theaters.size()).filter(func(t: int) -> bool: return not _theaters.theaters[t].zones.is_empty())
		# The picked one first, then the player's, then the big ones: a name that would
		# cover one of these is left out.
		order.sort_custom(func(a: int, b: int) -> bool: return _weight(a) > _weight(b))
		var taken: Array[Rect2] = []
		var view := get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
		for t: int in order:
			var each: Dictionary = _theaters.theaters[t]
			var own: bool = each.country == _army.player
			var letters := 17 if t == theater else 15 if own else 12
			var lines := 1
			var wide := font.get_string_size(each.name, HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x
			var on_screen: float = sqrt(each.zones.size() * _theaters.zones[each.zones[0]].hexes.size()) * HexGrid.WIDTH * _zoom
			if own or t == theater:
				lines = 3 if t == theater or on_screen > wide else 1
			elif on_screen < wide:
				continue
			var at: Vector2 = view.get_center() + Globe.delta(view.get_center(), each.middle)
			var box := Rect2(at * _zoom + Vector2(-wide / 2.0, -14.0), Vector2(wide, 16.0 * lines + 2.0))
			if taken.any(func(other: Rect2) -> bool: return other.intersects(box)):
				continue
			taken.append(box)
			_names.draw_set_transform(at, 0.0, to_screen)
			_write(font, each.name, 0.0, letters, Color.WHITE if t == theater else GOLD if own else PALE)
			if lines > 1:
				_write(font, "%d battle zone%s" % [each.zones.size(), "" if each.zones.size() == 1 else "s"], 16.0, 12, PALE)
				var words := _units(each.zones)
				if _theaters.priority_of_theater(_army.player, t) != Theaters.Priority.MEDIUM:
					words.append("%s priority" % Theaters.PRIORITY_NAMES[_theaters.priority_of_theater(_army.player, t)].to_lower())
				if not words.is_empty():
					_write(font, " · ".join(words), 31.0, 12, PALE)
		return
	if theater < 0:
		return
	var number := 0
	for zone_id: int in _theaters.theaters[theater].zones:
		number += 1
		var zone := _theaters.zones[zone_id]
		_names.draw_set_transform(zone.middle, 0.0, to_screen)
		_names.draw_circle(Vector2(0, -20), 13.0, NAME_OUTLINE)
		_names.draw_circle(Vector2(0, -20), 11.5, Color.WHITE if zone_id == picked else colour_of_zone(zone_id).lightened(0.25))
		var digits := str(number)
		_names.draw_string(font, Vector2(-font.get_string_size(digits, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x / 2.0, -15.0), digits, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.05, 0.06, 0.08))
		_write(font, zone.name, 8.0, 14, Color.WHITE if zone_id == picked else GOLD)
		var words := _units([zone_id])
		if _theaters.priority_of_zone(_army.player, zone_id) != Theaters.Priority.MEDIUM:
			words.append("%s priority" % Theaters.PRIORITY_NAMES[_theaters.priority_of_zone(_army.player, zone_id)].to_lower())
		if FOCUS_WORDS[_theaters.focus_of(_army.player, zone_id)] != "":
			words.append(FOCUS_WORDS[_theaters.focus_of(_army.player, zone_id)])
		if not words.is_empty():
			_write(font, " · ".join(words), 23.0, 12, PALE)


func _weight(t: int) -> int:
	return (1 << 30 if t == theater else 1 << 20 if _theaters.theaters[t].country == _army.player else 0) + _theaters.theaters[t].zones.size()


func _units(zones: Array) -> PackedStringArray:
	var mine := 0
	var theirs := 0
	for zone: int in zones:
		if _counts.size() > zone * 2 + 1:
			mine += _counts[zone * 2]
			theirs += _counts[zone * 2 + 1]
	var out := PackedStringArray()
	if mine > 0:
		out.append("%d yours" % mine)
	if theirs > 0:
		out.append("%d enemy" % theirs)
	return out


func _write(font: Font, text: String, down: float, size: int, colour: Color) -> void:
	var at := Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2.0, down)
	_names.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, NAME_OUTLINE)
	_names.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
