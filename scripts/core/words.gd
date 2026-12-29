## Words: small helpers for texts that both the simulation and the pictures use.
class_name Words


## "an army base", "a missile plant".
static func a(name: String) -> String:
	return ("an " if name.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a ") + name


## Game hours as "2 d 5 h", "5 h 20 min" or "40 min".
static func duration(hours: float) -> String:
	var m := roundi(hours * 60.0)
	var d := m / 1440
	var h := (m % 1440) / 60
	var mm := m % 60
	if d > 0:
		return "%d d %d h" % [d, h]
	if h > 0:
		return "%d h %d min" % [h, mm] if mm else "%d h" % h
	return "%d min" % mm
