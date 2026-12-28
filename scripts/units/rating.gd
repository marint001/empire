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
const GROUPS := {"ground": "ground unit", "airdef": "air defence", "fighter": "fighter unit",
		"bomber": "bomber unit", "recon": "scout aircraft unit"}

var _army: Army
# What an average ground unit is like: how armoured, and how well its weapons
# work on armour.
var _armour := 0.0
var _piercing := 0.1
# Group -> the power of the strongest unit in the world at full strength.
var _best := {}
var _worked_out := -INF


func _init(army: Army) -> void:
	_army = army


## With whom a unit is compared ("" if it does not fight).
static func group_of(u: Unit) -> String:
	if u.range_air_km > 0.0:
		return "airdef"
	if u.domain == "air":
		return u.line
	return "ground" if u.fights() else ""


## 1 to 4 dots (0 for a unit that does not fight, such as a balloon).
func dots(u: Unit) -> int:
	_refresh()
	var best: float = _best.get(group_of(u), 0.0)
	if best <= 0.0:
		return 0
	return clampi(floori(power(u) / best * MOST + 0.001) + 1, 1, MOST)


## Its fighting power now, next to other units of its group.
func power(u: Unit) -> float:
	return _full_power(u) * u.strength / 100.0


func _full_power(u: Unit) -> float:
	match group_of(u):
		"ground":
			var firepower := lerpf(u.damage_per_day, u.damage_hard, _armour)
			var toughness := u.defence / lerpf(1.0, _piercing, u.armour)
			return sqrt(firepower * toughness)
		"airdef":
			return sqrt(u.damage_air * u.range_air_km * u.defence)
		"fighter":
			return sqrt(u.damage_air * u.defence)
		"bomber":
			return sqrt(u.bomb * u.defence)
		"recon":
			return sqrt(u.sight_km * u.speed_kmh)
	return 0.0


## Look at all units of the world, at most once an hour of the game.
func _refresh() -> void:
	if _army.time - _worked_out < 12.0 and _army.time >= _worked_out:
		return
	_worked_out = _army.time
	var count := 0
	var armour := 0.0
	var soft := 0.0
	var hard := 0.0
	for u in _army.units:
		if u.alive and group_of(u) == "ground":
			count += 1
			armour += u.armour
			soft += u.damage_per_day
			hard += u.damage_hard
	_armour = armour / maxf(count, 1.0)
	_piercing = clampf(hard / maxf(soft, 1.0), 0.05, 1.5)
	_best.clear()
	for u in _army.units:
		if u.alive:
			var group := group_of(u)
			_best[group] = maxf(_best.get(group, 0.0), _full_power(u))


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


## The dots of several units drawn as one picture: their average.
func dots_of_all(units: Array[Unit]) -> int:
	var sum := 0
	var count := 0
	for u in units:
		var n := dots(u)
		if n > 0:
			sum += n
			count += 1
	return roundi(float(sum) / count) if count > 0 else 0


## How strong ground units are together, next to others: 2.0 is twice as strong.
func compare(ours: Array[Unit], theirs: Array[Unit]) -> float:
	_refresh()
	var a := 0.0
	var b := 0.0
	for u in ours:
		if group_of(u) == "ground":
			a += power(u)
	for u in theirs:
		if group_of(u) == "ground":
			b += power(u)
	return a / b if a > 0.0 and b > 0.0 else 0.0
