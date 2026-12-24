## PoliticalLayer: draws the cities and the names of the countries.
##
## Everything here keeps the same size on screen whatever the zoom, like the
## labels on a map app. Other countries' cities are always shown: they are
## known from maps and intelligence, even where the fog of war is dark.
extends Node2D

const NAME_OUTLINE := Color(0.05, 0.06, 0.08, 0.85)
const CITY_TEXT := Color(0.97, 0.97, 0.94)
const CITY_FONT_SIZE := 13
## Country names show when zoomed out further than this (the prototype: 0.9;
## a bit less here, so they do not cover the mountain range names).
const NAMES_UNTIL_ZOOM := 0.75
## Town names show when zoomed in closer than this; capitals a bit earlier.
const TOWN_NAMES_FROM_ZOOM := 0.45
const CAPITAL_NAMES_FROM_ZOOM := 0.3

var _politics: PoliticalMap
var _zoom := 1.0
var _always_name_countries := false


func set_politics(politics: PoliticalMap) -> void:
	_politics = politics
	queue_redraw()


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


## On the political map, country names stay visible at every zoom.
func set_always_name_countries(on: bool) -> void:
	_always_name_countries = on
	queue_redraw()


func _draw() -> void:
	if _politics == null:
		return
	var font := ThemeDB.fallback_font
	var to_screen := Vector2.ONE / _zoom  # undo the camera zoom

	# --- cities: a square for the capital, a dot for towns, in the owner's colour
	for city in _politics.cities:
		var colour := _politics.countries[city.owner].colour
		draw_set_transform(city.position, 0.0, to_screen)
		if city.is_capital:
			draw_rect(Rect2(-6, -6, 12, 12), NAME_OUTLINE)
			draw_rect(Rect2(-4.5, -4.5, 9, 9), colour)
			draw_rect(Rect2(-1.5, -1.5, 3, 3), Color.WHITE)
		else:
			draw_circle(Vector2.ZERO, 5.0, NAME_OUTLINE)
			draw_circle(Vector2.ZERO, 3.5, colour)
		var show_name := _zoom >= (CAPITAL_NAMES_FROM_ZOOM if city.is_capital else TOWN_NAMES_FROM_ZOOM)
		if show_name:
			var at := Vector2(9, 5)
			draw_string_outline(font, at, city.name, HORIZONTAL_ALIGNMENT_LEFT, -1, CITY_FONT_SIZE, 4, NAME_OUTLINE)
			draw_string(font, at, city.name, HORIZONTAL_ALIGNMENT_LEFT, -1, CITY_FONT_SIZE, CITY_TEXT)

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
