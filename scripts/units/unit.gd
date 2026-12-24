## Unit: one military unit or installation on the map: an infantry division,
## a cavalry division, an artillery regiment, a fort or an observation balloon.
##
## Units are plain data. Army moves them; UnitLayer draws them.
class_name Unit
extends RefCounted

var id := 0
## The kind, a key of "kinds" in data/units.json: "infantry", "cavalry",
## "artillery", "fort" or "balloon".
var kind := ""
## The country the unit belongs to (1 to 8).
var side := 0
var name := ""
## Where the unit is, in km.
var position := Vector2.ZERO
## Where the unit was placed at the start (the prototype's AI returns there).
var home := Vector2.ZERO
## 0 to 100. Combat (step 5) wears it down.
var strength := 100.0
## 1 when facing right (east), -1 when facing left; sprites are mirrored.
var facing := 1

# --- from data/units.json
var mobile := false
var speed_kmh := 0.0
var sight_km := 0.0

# --- orders
## The points still to travel through, in km; the last one is the destination.
var path := PackedVector2Array()
## One entry per point of `path`: 1 if the way to that point is by ship.
var path_sea := PackedByteArray()
## Game hours left before the unit moves on (boarding a ship).
var wait_hours := 0.0
## True while a route is being worked out on a background thread.
var waiting_for_route := false
## Where the unit was ordered to go (only meaningful while moving).
var destination := Vector2.ZERO
## Expected travel time for the current route, in game hours.
var route_hours := 0.0

# --- what the player knows about this unit (for other countries' units)
## True while one of the player's sensors can see it.
var visible := false
## True once the player has ever seen it; it is then shown faded where it was last seen.
var seen := false
var last_seen := Vector2.ZERO


func is_moving() -> bool:
	return not path.is_empty() or waiting_for_route


## True while the unit is aboard a ship (sailing, or boarding).
func at_sea() -> bool:
	return not path_sea.is_empty() and path_sea[0] == 1
