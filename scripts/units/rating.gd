## Rating: how strong a unit is next to the others, as one to four dots.
##
## A unit's fighting power is worked out from its firepower, its toughness and
## its armour, against the average ground unit in the world today, and it falls
## with its strength: a unit at half strength has half the power. Four dots means
## at least three quarters of the power of the strongest unit in the world, three
## dots at least half, two at least a quarter, one less than that. So the same
## unit loses dots over the years, when others get better weapons.
##
## Only like is compared with like: ground units with ground units, fighters with
## fighters, bombers with bombers, air defence with air defence.
class_name Rating
extends RefCounted

const MOST := 4
const COLOURS := [Color(1.0, 0.3, 0.26), Color(1.0, 0.3, 0.26), Color(1.0, 0.85, 0.25), Color(0.45, 0.88, 0.4)]
const EMPTY := Color(0.36, 0.39, 0.42)
const WORDS := ["very weak", "weak", "strong", "very strong"]
## The names of UnitRating.Group.
const GROUPS := ["", "ground unit", "air defence", "fighter unit", "bomber unit", "scout aircraft unit"]

var _army: Army
## Does the sums (native/src/unit_rating.h).
var native := UnitRating.new()
var _worked_out := -INF


func _init(army: Army) -> void:
	_army = army


## With whom a unit is compared: a place in GROUPS (0 if it does not fight).
func group_of(u: Unit) -> int:
	return native.group_of(u) if u.domain != "sea" else 0


## 1 to 4 dots (0 for a unit that does not fight, such as a balloon).
func dots(u: Unit) -> int:
	refresh()
	return native.dots(u) if u.domain != "sea" else 0


## Its fighting power now, next to other units of its group.
func power(u: Unit) -> float:
	return native.power(u)


## Look at all units of the world, at most once an hour of the game.
func refresh() -> void:
	if _army.time - _worked_out < 12.0 and _army.time >= _worked_out:
		return
	_worked_out = _army.time
	# Ships are not compared with anything: a field of all other units.
	var others := _army.sync()
	if not _army.ships().is_empty():
		others = WarField.new()
		others.set_units(_army.units.filter(func(u: Unit) -> bool: return u.domain != "sea"))
	native.look(others)


## The dots as coloured text for the windows, for example "●●●○".
func dots_text(u: Unit) -> String:
	var n := dots(u)
	if n == 0:
		return ""
	return "[color=#%s]%s[/color][color=#%s]%s[/color]" % [COLOURS[n - 1].to_html(false), "●".repeat(n),
			EMPTY.to_html(false), "●".repeat(MOST - n)]


## "●●●○ strong, next to the strongest ground unit in the world".
func explained(u: Unit) -> String:
	var n := dots(u)
	return "" if n == 0 else "%s %s" % [dots_text(u), WORDS[n - 1]]


## How strong ground units are together, next to others: 2.0 is twice as strong.
func compare(ours: Array[Unit], theirs: Array[Unit]) -> float:
	refresh()
	var a := native.ground_power(ours)
	var b := native.ground_power(theirs)
	return a / b if a > 0.0 and b > 0.0 else 0.0
