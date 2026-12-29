## PlaceFinder: finds the place that a message is about, by the names in it: a unit
## of the player, a town, a building or a country ("Metz captured by Germany").
class_name PlaceFinder
extends RefCounted

## Names are looked up again after so many ms.
const FRESH_MS := 3000
## Units that are gone are remembered, with the place where they were.
const MOST_LOST := 200

var army: Army
var politics: PoliticalMap
var economy: Economy

var _places := {}
var _at := -FRESH_MS
var _lost := {}


## A unit is gone: its name still says where it was.
func lost(u: Unit) -> void:
	_lost.erase(u.name)
	_lost[u.name] = u.position
	if _lost.size() > MOST_LOST:
		_lost.erase(_lost.keys()[0])


## Vector2.INF if no name in the text is known.
func find(text: String) -> Vector2:
	if Time.get_ticks_msec() - _at > FRESH_MS:
		_look()
	var words := text.replace(":", "").replace(",", "").trim_suffix(".").split(" ", false)
	# The longest run of words that is a name; of two as long, the first.
	for count in range(mini(7, words.size()), 0, -1):
		for from in words.size() - count + 1:
			var title := " ".join(words.slice(from, from + count))
			if _places.has(title):
				return _places[title]
			if _lost.has(title):
				return _lost[title]
	return Vector2.INF


func _look() -> void:
	_at = Time.get_ticks_msec()
	_places.clear()
	# (The later ones count more where two have the same name.)
	for c in politics.country_list():
		if c.land > 0:
			_places[c.name] = c.capital_position
	for city in politics.cities:
		_places[city.name] = city.position
	for f in economy.buildings_of(army.player):
		_places[f.name] = f.position
	for u in army.of_side(army.player):
		_places[u.name] = u.position
