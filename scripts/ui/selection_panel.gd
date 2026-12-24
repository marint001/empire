## SelectionPanel: shows what is selected (a unit, several units, a city or
## a building) in the top right corner, with real equipment names and specs.
extends PanelContainer

@onready var _text: RichTextLabel = $Text

var army: Army
var politics: PoliticalMap
var economy: Economy
var _units: Array[Unit] = []
var _city: City
var _facility: Facility


func show_units(units: Array[Unit]) -> void:
	_units = units
	_city = null
	_facility = null
	_refresh()


func show_city(city: City) -> void:
	_units = []
	_city = city
	_facility = null
	_refresh()


func show_facility(f: Facility) -> void:
	_units = []
	_city = null
	_facility = f
	_refresh()


func _process(_delta: float) -> void:
	if visible:
		_refresh()  # moving units change their status every frame


func _refresh() -> void:
	visible = not _units.is_empty() or _city != null or _facility != null
	if not visible:
		return
	if _facility:
		_text.text = _facility_text(_facility)
	elif _city:
		_text.text = _city_text(_city)
	elif _units.size() == 1:
		_text.text = _unit_text(_units[0])
	else:
		var lines := PackedStringArray(["[b]%d units selected[/b]" % _units.size()])
		for u in _units:
			lines.append("%s · %s" % [u.name, _status(u)])
		lines.append("")
		lines.append("[color=#8fa3ad]Right-click on the map: they form a line there. Shift+right-click adds a further stop. H halts them.[/color]")
		_text.text = "\n".join(lines)


func _unit_text(u: Unit) -> String:
	var country := politics.countries[u.side]
	var kind: Dictionary = army.types.kinds[u.kind]
	var gear := army.types.equipment(u.kind, country.bloc)
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [u.name, country.colour.lightened(0.3).to_html(false), country.name])
	lines.append(kind.name)
	if not gear.is_empty():
		lines.append("[color=#ffc44d]%s[/color]" % gear.name)
		lines.append("[color=#8fa3ad]%s[/color]" % gear.specs)
	if kind.has("note"):
		lines.append("[i]%s[/i]" % kind.note)
	lines.append("")
	var facts := "Strength %d%%   ·   Sees %d km" % [u.strength, u.sight_km]
	if u.fights():
		facts += "   ·   Fires %s km" % str(u.range_km)
	if u.mobile:
		facts += "   ·   Marches %d km/h, by train %d km/h" % [u.speed_kmh, army.types.rail_speed_kmh]
	lines.append(facts)
	if u.side != army.player:
		var relation := "[color=#ff7a6b]At war with you[/color]" if politics.at_war(army.player, u.side) \
				else "[color=#7ddc6b]At peace with you[/color]"
		if u.mobile:
			relation += " · " + ("seen by your sensors now" if u.visible else "[color=#ffc44d]last seen here; it may have moved[/color]")
		lines.append(relation)
	else:
		lines.append(_status(u))
	if u.side == army.player and u.mobile:
		lines.append("")
		lines.append("[color=#8fa3ad]Right-click on the map to move, on an enemy to attack. Shift+right-click adds a further stop. H halts, Esc deselects.[/color]")
	return "\n".join(lines)


func _status(u: Unit) -> String:
	if not u.mobile:
		return "Fixed installation" + (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if u.at_sea():
		return "At sea, on troop ships" if u.wait_hours <= 0.0 else "Boarding ships"
	if u.target != null:
		return "Attacking the %s %s" % [politics.countries[u.target.side].name, u.target.name] \
				+ (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if army.time - u.last_hit < 2.0:
		return "Under fire"
	if u.waiting_for_route:
		return "Working out a route…"
	if u.path.is_empty():
		return "Holding position"
	var text := "Moving: about %s to go" % UnitLayer.format_hours(army.travel_hours(u, u.position, u.path, u.path_sea))
	if not u.orders.is_empty():
		text += ", then %d more stop%s" % [u.orders.size(), "" if u.orders.size() == 1 else "s"]
	return text


func _city_text(city: City) -> String:
	var country := politics.countries[city.owner]
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [city.name, country.colour.lightened(0.3).to_html(false), country.name])
	lines.append("Capital city" if city.is_capital else "Town")
	lines.append("Population about %.1f million" % city.population)
	lines.append("Sees %d km around it" % army.types.city_sight_km)
	return "\n".join(lines)


func _facility_text(f: Facility) -> String:
	var country := politics.countries[f.owner]
	var k: Dictionary = economy.kinds[f.kind]
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [f.name, country.colour.lightened(0.3).to_html(false), country.name])
	if not f.done:
		lines.append("[color=#ffc44d]Under construction: %d of %d days done[/color]" % [int(f.progress), k.days])
	elif f.owner == army.player:
		var working := roundi(f.rate * 100.0)
		lines.append("Working at %d%%%s" % [working, "" if working >= 90 else
				" [color=#ffc44d](short of inputs, or low approval and spending)[/color]"])
	var makes := PackedStringArray()
	for c: String in k.out:
		makes.append("%s %s" % [str(k.out[c]), String(economy.names[c]).to_lower()])
	var uses := PackedStringArray()
	for c: String in k["in"]:
		uses.append("%s %s" % [str(k["in"][c]), String(economy.names[c]).to_lower()])
	lines.append("Makes %s a day at full speed" % ", ".join(makes))
	if not uses.is_empty():
		lines.append("Uses %s a day" % ", ".join(uses))
	lines.append("[color=#8fa3ad]%d jobs · upkeep %s a day[/color]" % [k.jobs, CountryEconomy.money(k.upkeep)])
	return "\n".join(lines)
