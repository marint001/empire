## SelectionPanel: shows what is selected in the top right corner: a unit or
## several (a UnitCard), a city, a village or a building.
class_name SelectionPanel
extends PanelContainer

@onready var _text: RichTextLabel = $Text
# Seconds until the text is brought up to date.
var _timer := 0.0

var army: Army
var politics: PoliticalMap
var economy: Economy
## The units' picture and numbers.
var card := UnitCard.new(WIDTH)
const WIDTH := 424.0
const AIR_HELP := "[color=#8fa3ad]Right-click inside the ring: patrol there. On an enemy unit or building: attack it, again and again until it is gone. On another airfield of yours: move there. H calls them home.[/color]"

var _flag := TextureRect.new()
var _units: Array[Unit] = []
var _city: City
var _facility: Facility
var _village: Population.Place


func _ready() -> void:
	# The country's flag in the top right corner of the panel.
	_flag.size_flags_horizontal = Control.SIZE_SHRINK_END
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	remove_child(_text)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(card)
	_text.custom_minimum_size.x = WIDTH
	column.add_child(_text)
	add_child(column)
	add_child(_flag)


## The country that owns what is shown (null for units of several countries).
func _owner() -> Country:
	if _village:
		return politics.country_at(_village.hex)
	if _facility:
		return politics.countries[_facility.owner]
	if _city:
		return politics.countries[_city.owner]
	return politics.countries[_units[0].side] if _units.all(func(u: Unit) -> bool:
			return u.side == _units[0].side) else null


func show_units(units: Array[Unit]) -> void:
	_units = units
	_city = null
	_facility = null
	_village = null
	_refresh()


func show_city(city: City) -> void:
	_units = []
	_city = city
	_facility = null
	_village = null
	_refresh()


func show_facility(f: Facility) -> void:
	_units = []
	_city = null
	_facility = f
	_village = null
	_refresh()


## The building shown now, or null.
func shown_facility() -> Facility:
	return _facility if visible else null


func show_village(place: Population.Place) -> void:
	_units = []
	_city = null
	_facility = null
	_village = place
	_refresh()


func _process(delta: float) -> void:
	_timer -= delta
	# Moving units change their status all the time; a village can become a town.
	if visible and (_timer <= 0.0 or (_village != null and _village.city != null)):
		_refresh()


## Write a text, but only if it is a new one: laying it out takes a while.
func _say(text: String) -> void:
	if _text.text != text:
		_text.text = text


func _refresh() -> void:
	_timer = 0.1
	if _village != null and _village.city != null:
		show_city(_village.city)  # it has just become a town
		return
	visible = not _units.is_empty() or _city != null or _facility != null or _village != null
	if not visible:
		return
	card.visible = not _units.is_empty()
	var country := _owner() if _units.is_empty() else null  # (a unit's flag is on its card)
	_flag.visible = country != null
	if country != null:
		_flag.texture = Flags.of(country)
	if card.visible and card.show_units(_units, 12):
		reset_size()
	if _village:
		_say(_village_text(_village))
	elif _facility:
		_say(_facility_text(_facility))
	elif _city:
		_say(_city_text(_city))
	else:
		_say(_unit_text())


## Under the card: about its weapons, and what the player can do.
func _unit_text() -> String:
	var u := _units[0]
	var own := u.side == army.player
	var lines := PackedStringArray()
	if _units.size() == 1:
		var kind: Dictionary = army.types.kinds[u.kind]
		var gear := army.types.equipment(u.kind, politics.countries[u.side].bloc)
		if not gear.is_empty():
			lines.append("[color=#8fa3ad]%s: %s[/color]" % [kind.name, gear.specs])
		if kind.has("note"):
			lines.append("[i]%s[/i]" % kind.note)
		if own and u.refit_to != "":
			lines.append("[color=#7ddc6b]Getting new weapons (%s): %d days%s[/color]" % [army.types.kinds[u.refit_to].name, ceili(u.refit_days),
					"" if economy.production.can_work_on(u) else ", waits until it stands still on your own land, out of battle"])
		elif own and economy.production.newer_for(u) != "":
			lines.append("[color=#ffc44d]Newer weapons are ready for it: Production (B).[/color]")
	if own and u.mobile:
		if _units.all(func(q: Unit) -> bool: return q.domain == "air"):
			lines.append(AIR_HELP)
		elif _units.size() == 1:
			lines.append("[color=#8fa3ad]Right-click: march there, or attack an enemy. With Shift: and then there. H: halt. T: what it does by itself. Double-click: all of this type.[/color]")
		else:
			lines.append("[color=#8fa3ad]Right-click: they go there together, up to four in one hex. With Shift: and then there. H: halt. T: what they do by themselves. Click a stack again for its units one by one.[/color]")
	return "\n".join(lines)


## What a unit is doing, in a few words.
func status(u: Unit) -> String:
	return card.status(u)


func _city_text(city: City) -> String:
	var country := politics.countries[city.owner]
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [city.name, country.colour.lightened(0.3).to_html(false), country.name])
	var place := economy.people.place_of(city)
	if place != null:
		lines.append_array(_place_lines(place))
	lines.append("[color=#8fa3ad]Sees %d km around it, supplies armies, and factories can be built within %d km.[/color]" % [
			army.types.city_sight_km, economy.data.city_radius_km])
	return "\n".join(lines)


func _village_text(place: Population.Place) -> String:
	var country := politics.country_at(place.hex)
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [place.name, country.colour.lightened(0.3).to_html(false), country.name])
	lines.append_array(_place_lines(place))
	var years := economy.people.years_to_town(place)
	if years == INF:
		lines.append("[color=#8fa3ad]Too little work here to become a town. More buildings nearby, or a railway, would help.[/color]")
	else:
		lines.append("[color=#8fa3ad]Becomes a town (%s people) in about %s.[/color]" % [
				Population.text(economy.people.data.town), "%.1f years" % years if years < 3.0 else "%d years" % roundi(years)])
	return "\n".join(lines)


## Size, growth and work of a town or village.
func _place_lines(place: Population.Place) -> PackedStringArray:
	var out := PackedStringArray([economy.people.size_name(place)])
	out.append("%s people   ·   %s" % [Population.text(place.people()), growth_text(place.growth)])
	out.append("Lives on: %s" % economy.people.reasons(place))
	return out


static func growth_text(growth: float) -> String:
	if absf(growth) < 0.0005:
		return "stable"
	return "%s %.1f%% a year" % ["growing" if growth > 0.0 else "[color=#ff7a6b]shrinking[/color]", absf(growth) * 100.0]


func _facility_text(f: Facility) -> String:
	var country := politics.countries[f.owner]
	var k: Dictionary = economy.kinds[f.kind]
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [f.name, country.colour.lightened(0.3).to_html(false), country.name])
	if not f.done:
		lines.append("[color=#ffc44d]Under construction: %d of %d days done[/color]" % [int(f.progress), k.days])
	elif k.has("trains"):
		if f.owner == army.player:
			lines.append(queue_text(f))
			if k.has("room"):
				lines.append(_living_at(f, int(k.room)))
	elif f.owner == army.player:
		var working := roundi(f.rate * 100.0)
		lines.append("Working at %d%%%s" % [working, "" if working >= 90 else
				" [color=#ffc44d](short of inputs, or low approval and spending)[/color]"])
	if f.strength < 99.0:
		lines.append("[color=#ff7a6b]Bombed: %d%% left[/color]; it is being repaired" % ceili(f.strength))
	lines.append(economy.purpose_text(f.kind, f.owner) + (" at full speed" if not k.out.is_empty() else ""))
	if k.has("trains") and f.done and f.owner == army.player:
		lines.append("[color=#ffc44d]Click it again, or press B, to train units here.[/color]")
	lines.append("[color=#8fa3ad]%d jobs · upkeep %s a day[/color]" % [k.jobs, CountryEconomy.money(k.upkeep)])
	return "\n".join(lines)


## The aircraft units of an airfield, in a line.
func _living_at(f: Facility, most: int) -> String:
	var names := PackedStringArray()
	for u in army.units:
		if u.base == f and u.alive:
			names.append(u.name)
	return "Home of %d of at most %d aircraft units%s" % [names.size(), most, "" if names.is_empty() else ": " + ", ".join(names)]


## What a building that trains units is doing now, in a line.
func queue_text(f: Facility) -> String:
	if f.queue.is_empty():
		return "Not training anyone"
	var first: String = army.types.kinds[f.queue[0]].name
	var after := " · %d more" % (f.queue.size() - 1) if f.queue.size() > 1 else ""
	if f.paid:
		return "Training: %s, day %d of %d%s" % [first.to_lower(), int(f.training) + 1,
				int(economy.production.days_of(f.queue[0])), after]
	return "[color=#ffc44d]%s waits for %s[/color]%s" % [first, economy.production.waiting_for(f), after]
