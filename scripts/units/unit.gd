## Unit: one military unit or installation on the map: an infantry division,
## a cavalry division, an artillery regiment, a fort or an observation balloon.
##
## Units are plain data. Army moves them; UnitLayer draws them.
class_name Unit
extends RefCounted

## What one of the player's units does by itself, without orders (see ArmyAI):
## HOLD: nothing: it stays put and fires at what comes in range.
## DEFEND: attacks invaders near its post, falls back when badly hurt.
## ATTACK: the same, and marches on enemy units and cities by itself.
## RESERVE: waits at its post until another unit calls for backup.
## Computer countries' units always act as DEFEND; their generals attack too.
enum Stance { HOLD, DEFEND, ATTACK, RESERVE }

var id := 0
## The kind, a key of "kinds" in data/units.json: "infantry", "cavalry",
## "tank_first", "fort"... Each model is a kind of its own.
var kind := ""
## What sort of unit it is, whatever its model: "infantry", "cavalry",
## "artillery", "tank" or "airdef" (the kind itself for forts and balloons).
var line := ""
## How it is drawn (see UnitArt).
var picture := ""
## The country the unit belongs to (1 to 8).
var side := 0
var name := ""
## Where the unit is, in km.
var position := Vector2.ZERO
## Where it was at the last marching tick (see Army.shown_position).
var previous_position := Vector2.ZERO
## The unit's post: where it was placed at the start, or where the player last
## sent it. It returns there when it has nothing else to do.
var home := Vector2.ZERO
## 0 to 100. Combat (step 5) wears it down.
var strength := 100.0
## 1 when facing right (east), -1 when facing left; sprites are mirrored.
var facing := 1
## Sim time when the picture last turned round (see face()).
var faced_at := -1.0e9

# --- from data/units.json
var mobile := false
## "land", "air" or "sea".
var domain := "land"
var speed_kmh := 0.0
var sight_km := 0.0
## Combat numbers (0 for units that do not fight, such as balloons).
var range_km := 0.0
var damage_per_day := 0.0
## The same against armour, how armoured it is itself (0 to 1), and what the
## damage it takes is divided by.
var damage_hard := 0.0
var armour := 0.0
var defence := 1.0
var fire_seconds := 0.0
var splash_km := 0.0
## True for infantry and cavalry: they take enemy land they stand on.
var captures := false
## Days of steady fire its ammunition lasts (0: it needs none), and the
## military goods in a full load.
var ammo_days := 0.0
var ammo_goods := 0.0
## How far a vehicle drives on a full tank (0: it needs no fuel), and the
## petroleum in a full tank.
var fuel_km := 0.0
var fuel_goods := 0.0
## Aircraft: strength taken off another aircraft in an hour of fighting, and
## strength taken off a ground target by one load of bombs.
var damage_air := 0.0
var bomb := 0.0
## Air defence: how far around it aircraft are fired at (0: it cannot).
var range_air_km := 0.0
## Stands in one place for good, though its model could march: an air-defence
## site or a fort that was built (see Economy).
var fixed := false

# --- aircraft (see AirForce)
## The airfield it lives at.
var base: Facility = null
## In the air now, and if so, on the way home?
var flying := false
var going_home := false
## "patrol", "strike", "intercept", "ferry" or "" (nothing to do), the place it
## flies to, and the building it is after (an enemy unit is in `target`).
var mission := ""
var aim := Vector2.ZERO
var target_building: Facility = null

# --- supply (see Supply), in percent of a full load
var ammo := 100.0
var fuel := 100.0
## True from running out of ammunition until it has some again.
var ran_out := false
## Ran out while surrounded: it pulls back as soon as there is a way.
var cut_off := false
## Pulled back to fetch ammunition; then it returns to where it was.
var resupplying := false
var came_from := Vector2.ZERO
var old_target: Unit = null
## Sim time of its last volley.
var last_fired := -1.0e9

# --- combat
## False once destroyed (strength 0); Army then removes it.
var alive := true
## The enemy unit it was ordered to attack, or null.
var target: Unit = null
## Sim seconds until the next volley.
var cooldown := 0.0
## Sim time (Army.time) when it was last hit.
var last_hit := -1.0e9
## Where the fight it is in caught it. While it is under fire near there it
## moves only slowly (see Army.in_battle).
var battle_at := Vector2.INF
## AI: keep pressing this attack until this sim time.
var push_until := 0.0
## The enemy it last fired at: it keeps firing at it while it can.
var firing_at: Unit = null
## Sim time when it took on its present target, and when it last lost one.
## (The generals use them so that units do not change their minds all the time.)
var target_since := -1.0e9
var target_lost := -1.0e9
# Sim time of its last route request while chasing a target.
var chase_requested := -1.0e9
# Marching speed in the cell it is in, kept until it enters another cell.
var speed_cell := -1
var speed_here := 0.0

# --- newer weapons (see Production)
## The model it is being given ("" if none), and the days that still takes.
var refit_to := ""
var refit_days := 0.0

# --- orders
## The points still to travel through, in km; the last one is the destination.
var path := PackedVector2Array()
## One entry per point of `path`: 1 if the way to that point is by ship.
var path_sea := PackedByteArray()
## One entry per point of `path`: the speed in km/h if the way to that point
## is along a road or railway, 0 if it is across open land (or by ship).
var path_speed := PackedFloat32Array()
## Game hours left before the unit moves on (boarding a ship).
var wait_hours := 0.0
## True while a route is being worked out on a background thread.
var waiting_for_route := false
## Where the unit was ordered to go (only meaningful while moving).
var destination := Vector2.ZERO
## Places to go to after this one, in order (Shift+right-click adds them).
var orders := PackedVector2Array()
## Expected travel time for the current route, in game hours.
var route_hours := 0.0

# --- acting by itself (see ArmyAI)
var stance := Stance.DEFEND
## True while it carries out an order of the player; the helper leaves it alone.
var player_order := false
## The player gave it an order or a stance: it ignores the alert level until
## it is handed back (see Alerts).
var by_hand := false
## Where it lives in peace; at a low alert level it goes back there.
var garrison := Vector2.ZERO
## At the attack level: march to its post at the border first, if there is
## nothing to attack from where it is.
var to_post := false
## Fell back badly hurt; it returns to its post once it is fit again.
var recovering := false
## The unit it covers after a call for backup (or null), where, and until when.
var helping: Unit = null
var help_at := Vector2.ZERO
var help_until := 0.0
## Sim time from which it may call for backup again, and from which the
## player is told again that nobody can come.
var next_call := 0.0
var next_complaint := 0.0

# --- what the player knows about this unit (for other countries' units)
## True while one of the player's sensors can see it.
var visible := false
## True once the player has ever seen it; it is then shown faded where it was last seen.
var seen := false
var last_seen := Vector2.ZERO


## Turn the picture towards the east (1) or the west (-1), but not again within
## three hours: with enemies on both sides it would flip all the time.
func face(way: int, now: float) -> void:
	if way != facing and now - faced_at > 36.0:
		facing = way
		faced_at = now


## True if the unit can fire at all.
func fights() -> bool:
	return damage_per_day > 0.0


## Take a new route (all three arrays have the same length).
func set_route(points: PackedVector2Array, sea: PackedByteArray, speeds: PackedFloat32Array) -> void:
	path = points
	path_sea = sea
	path_speed = speeds


## The first point of the route is reached: on to the next.
func next_point() -> void:
	path.remove_at(0)
	path_sea.remove_at(0)
	path_speed.remove_at(0)


func is_moving() -> bool:
	return flying or not path.is_empty() or waiting_for_route


## True while the unit is aboard a ship (sailing, or boarding).
func at_sea() -> bool:
	return not path_sea.is_empty() and path_sea[0] == 1
