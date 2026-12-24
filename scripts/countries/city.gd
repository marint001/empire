## City: a town or capital on the map.
##
## Cities belong to whoever owns their hex: when an enemy captures the hex,
## the city changes hands too (like the prototype). They are also "sensors"
## of the fog of war: a country sees the land around its cities (how far is
## city_sight_km in data/units.json).
class_name City
extends RefCounted

var name := ""
var hex := -1
var position := Vector2.ZERO
## The country that holds the city now (1 to 8).
var owner := 0
var is_capital := false
## True for a town that grew up during the game (see Population).
var founded := false
## Population in millions. Population makes it grow or shrink.
var population := 0.0
