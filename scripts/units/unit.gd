## Unit: one military unit or installation on the map: an infantry division,
## a cavalry division, an artillery regiment, a fort or an observation balloon.
##
## Units are plain data. Army moves them; UnitLayer draws them.
##
## The numbers that the simulation reads all the time (position, side, strength,
## target, path...) are in the class this one builds on, which is written in C++:
## see the list in native/src/unit_data.h. Everything else is here. `path`,
## `path_sea` and `path_speed` are copies: change them with set_route().
class_name Unit
extends UnitData

## What one of the player's units does by itself, without orders (see ArmyAI):
## HOLD: nothing: it stays put and fires at what comes in range.
## DEFEND: attacks invaders near its post, falls back when badly hurt.
## ATTACK: the same, and marches on enemy units and cities by itself.
## RESERVE: waits at its post until another unit calls for backup.
## Computer countries' units always act as DEFEND; their generals attack too.
enum Stance { HOLD, DEFEND, ATTACK, RESERVE }

## What sort of unit it is, whatever its model: "infantry", "cavalry",
## "artillery", "tank" or "airdef" (the kind itself for forts and balloons).
var line := ""
## How it is drawn (see UnitArt).
var picture := ""
var name := ""
## The unit's post: where it was placed at the start, or where the player last
## sent it. It returns there when it has nothing else to do.
var home := Vector2.ZERO

# --- from data/units.json
## The military goods in a full load, and the petroleum in a full tank.
var ammo_goods := 0.0
var fuel_goods := 0.0
## Aircraft: strength taken off another aircraft in an hour of fighting, and
## strength taken off a ground target by one load of bombs.
var damage_air := 0.0
var bomb := 0.0
## Stands in one place for good, though its model could march: an air-defence
## site or a fort that was built (see Economy).
var fixed := false

# --- aircraft (see AirForce)
## The airfield it lives at.
var base: Facility = null
var going_home := false
## "patrol", "strike", "intercept", "ferry" or "" (nothing to do), the place it
## flies to, and the building it is after (an enemy unit is in `target`).
var mission := ""
var aim := Vector2.ZERO
var target_building: Facility = null

# --- supply (see Supply)
## True from running out of ammunition until it has some again.
var ran_out := false
## Ran out while surrounded: it pulls back as soon as there is a way.
var cut_off := false
## Where it was, and its target, when it pulled back to fetch ammunition.
var came_from := Vector2.ZERO
var old_target: Unit = null

# --- combat
## AI: keep pressing this attack until this sim time.
var push_until := 0.0
## Sim time when it took on its present target, and when it last lost one.
## (The generals use them so that units do not change their minds all the time.)
var target_since := -1.0e9
var target_lost := -1.0e9

# --- newer weapons (see Production)
## The model it is being given ("" if none), and the days that still takes.
var refit_to := ""
var refit_days := 0.0

# --- orders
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
## The unit it covers after a call for backup (or null), where, and until when.
var helping: Unit = null
var help_at := Vector2.ZERO
var help_until := 0.0
## Sim time from which it may call for backup again, and from which the
## player is told again that nobody can come.
var next_call := 0.0
var next_complaint := 0.0
