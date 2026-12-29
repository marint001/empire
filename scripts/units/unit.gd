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
## RESERVE: goes back to its garrison and waits there until another unit calls for backup.
## Computer countries' units always act as DEFEND; their generals attack too.
enum Stance { HOLD, DEFEND, ATTACK, RESERVE }

var name := ""

# --- from data/units.json
## The military goods in a full load, and the petroleum in a full tank.
var ammo_goods := 0.0
var fuel_goods := 0.0
## Stands in one place for good, though its model could march: an air-defence
## site or a fort that was built (see Economy).
var fixed := false
## How far its missiles fly at targets on the ground, in km (see Missiles).
var strike_km := 0.0
## How far it sees aircraft and missiles, in km: a radar station.
var radar_km := 0.0

# --- aircraft (see AirForce)
# (`mission`, `aim` and `going_home` are in native/src/unit_data.h.)
## The airfield it lives at.
var base: Facility = null:
	set(value):
		base = value
		look_at_base()
## The building its mission is for, or that a ship shells (an enemy unit is in `target`).
var target_building: Facility = null

# --- ships (see Navy)
## The flight deck of an aircraft carrier: aircraft live there as at an airfield.
var deck: Facility = null

# --- supply (see Supply)
## True from running out of ammunition until it has some again.
var ran_out := false
## Ran out while surrounded: it pulls back as soon as there is a way.
var cut_off := false
## Where it was, and its target, when it pulled back to fetch ammunition.
var came_from := Vector2.ZERO
var old_target: Unit = null

# --- combat
## Sim time when it took on its present target.
var target_since := -1.0e9

## Enemy units it has destroyed.
var kills := 0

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
# (`stance`, `home`, `helping` and more are in native/src/unit_data.h.)
## Where it lives in peace; at a low alert level it goes back there.
var garrison := Vector2.ZERO
## At the attack level: march to its post at the border first, if there is
## nothing to attack from where it is.
var to_post := false
## Where it covers the unit it helps (`helping`), and until when.
var help_at := Vector2.ZERO
var help_until := 0.0
## Sim time from which the player is told again that nobody can come.
var next_complaint := 0.0


## Tell the C++ part where its airfield is, and whether it is still its own.
func look_at_base() -> void:
	based = base != null and base.done and base.owner == side
	if base != null:
		base_at = base.position
