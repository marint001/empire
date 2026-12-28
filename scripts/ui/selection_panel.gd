## SelectionPanel: shows what is selected (a unit, several units, a city or
## a building) in the top right corner, with real equipment names and specs.
class_name SelectionPanel
extends PanelContainer

@onready var _text: RichTextLabel = $Text
# Seconds until the text is brought up to date.
var _timer := 0.0

var army: Army
var politics: PoliticalMap
var economy: Economy
var supply: Supply
const AIR_HELP := "[color=#8fa3ad]Right-click inside the ring: patrol there. On an enemy unit or building: attack it, again and again until it is gone. On another airfield of yours: move there. H calls them home.[/color]"

## Knows how strong units are next to each other.
var rating: Rating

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
	var country := _owner()
	_flag.visible = country != null
	if country != null:
		_flag.texture = Flags.of(country)
	if _village:
		_say(_village_text(_village))
	elif _facility:
		_say(_facility_text(_facility))
	elif _city:
		_say(_city_text(_city))
	elif _units.size() == 1:
		_say(_unit_text(_units[0]))
	else:
		var lines := PackedStringArray(["[b]%d units selected[/b]" % _units.size()])
		for u in _units.slice(0, 14):
			var low := " · [color=#ff7a6b]ammunition %d%%[/color]" % roundi(u.ammo) if u.ammo < Supply.LOW and u.ammo_days > 0.0 else ""
			lines.append("%s %s · %s%s" % [rating.dots_text(u), u.name, status(u), low])
		if _units.size() > 14:
			lines.append("… and %d more" % (_units.size() - 14))
		lines.append("")
		lines.append(AIR_HELP if _units[0].side == army.player and _units.all(func(u: Unit) -> bool: return u.domain == "air")
				else "[color=#8fa3ad]Right-click on the map: they go there together, up to four in one hex. Shift+right-click adds a further stop. H halts them, T changes what they do by themselves. Click a stack again to pick its units one by one.[/color]"
				if _units[0].side == army.player else "[color=#8fa3ad]Not your units.[/color]")
		_say("\n".join(lines))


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
	var level := rating.explained(u)
	if level != "":
		lines.append("Fighting power %s [color=#8fa3ad](next to the strongest %s in the world)[/color]" % [level, Rating.GROUPS[rating.group_of(u)]])
	var facts := "Strength %d%%   ·   Sees %d km" % [u.strength, roundi(u.sight_km * float(army.sight_factor.get(u.side, 1.0)))]
	if u.fights():
		facts += "   ·   Fires %s km" % str(u.range_km)
	if u.range_air_km > 0.0:
		facts += "   ·   Fires at aircraft within %d km (the ring)" % u.range_air_km
	if u.domain == "air":
		facts += "   ·   Flies %d km/h, works up to %d km from its airfield" % [u.speed_kmh, army.air.radius_km(u)]
		if u.damage_air > 0.0 or u.bomb > 0.0:
			facts += "\nAgainst aircraft %d   ·   Bombs %d" % [u.damage_air, u.bomb]
	elif u.mobile:
		facts += "   ·   Marches %d km/h, by train %d km/h" % [u.speed_kmh, army.roads.kind(true, 1).speed_kmh]
	lines.append(facts)
	if u.armour >= 0.5:
		lines.append("[color=#8fa3ad]Armoured: rifles and machine guns hardly hurt it.[/color]")
	if u.side == army.player and u.refit_to != "":
		lines.append("[color=#7ddc6b]Getting new weapons (%s): %d days%s[/color]" % [army.types.kinds[u.refit_to].name, ceili(u.refit_days),
				"" if economy.production.can_work_on(u) else ", waits until it stands still on your own land, out of battle"])
	elif u.side == army.player and economy.production.newer_for(u) != "":
		lines.append("[color=#ffc44d]Newer weapons are ready for it: Production (B).[/color]")
	if u.side != army.player:
		var relation := "[color=#ff7a6b]At war with you[/color]" if politics.at_war(army.player, u.side) \
				else "[color=#7ddc6b]At peace with you[/color]"
		if u.mobile:
			relation += " · " + ("seen by your sensors now" if u.visible else "[color=#ffc44d]last seen here; it may have moved[/color]")
		lines.append(relation)
	else:
		lines.append(_supply_text(u))
		lines.append(status(u))
		if u.base != null:
			lines.append("Lives at %s" % u.base.name)
		if u.mobile and (u.fights() or u.domain == "air"):
			lines.append("By itself: [b]%s[/b]%s" % [ForcesBar.stance_name(u.stance),
					" (after your order)" if u.player_order and u.stance != Unit.Stance.HOLD \
					else "" if u.by_hand or u.player_order else " (alert level)"])
	if u.side == army.player and u.mobile:
		lines.append("")
		lines.append(AIR_HELP if u.domain == "air" else "[color=#8fa3ad]Right-click on the map to move, on an enemy to attack. Shift+right-click adds a further stop. H halts, T changes what it does by itself, Esc deselects. Double-click selects all units of this type.[/color]")
	return "\n".join(lines)


## "Ammunition 62% · Supply good, 5 h from the nearest depot".
func _supply_text(u: Unit) -> String:
	var parts := PackedStringArray()
	if u.ammo_days > 0.0:
		var ammo := "Ammunition %d%%" % roundi(u.ammo)
		parts.append(ammo if u.ammo >= Supply.LOW else "[color=#ff7a6b]%s[/color]" % ammo)
	if u.fuel_km > 0.0:
		parts.append("Fuel %d%%" % roundi(u.fuel))
	if u.at_sea() or u.flying:
		return "   ·   ".join(parts)
	var hours := supply.hours_to(u.side, u.position)
	var good := supply.quality_of(hours)
	if hours == INF:
		parts.append("[color=#ff7a6b]Cut off from supply[/color]")
	else:
		var word := "[color=#7ddc6b]good[/color]" if good > 0.7 else "[color=#ffc44d]thin[/color]" if good > 0.0 \
				else "[color=#ff7a6b]none: too far from a railway or town[/color]"
		parts.append("Supply %s, %s from a depot" % [word, UnitLayer.format_hours(hours)])
	return "   ·   ".join(parts)


## What a unit is doing, in a few words.
func status(u: Unit) -> String:
	if u.domain == "air":
		return army.air.status(u)
	if u.recovering:
		return "[color=#ffc44d]Badly hurt: %s[/color]" % ("falling back to recover" if u.is_moving() else "recovering") \
				+ (" · under fire, slow to get away" if u.is_moving() and army.in_battle(u) else "")
	if u.is_moving() and army.in_battle(u) and u.target == null:
		return "[color=#ffc44d]In a fight: moves slowly until it is out of this hex[/color]"
	if u.resupplying:
		return "[color=#ffc44d]Pulled back to resupply[/color]" + ("" if u.is_moving() else ": filling up")
	if u.range_air_km > 0.0 and army.time - u.last_fired < 2.0:
		return "[color=#ffc44d]Firing at enemy aircraft[/color]"
	if not u.mobile:
		return "Fixed installation" + (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if u.at_sea():
		return "At sea, on troop ships" if u.wait_hours <= 0.0 else "Boarding ships"
	if u.target != null:
		var what := "Covering %s: attacking" % u.helping.name if u.helping != null else "Attacking"
		return what + " the %s %s" % [politics.countries[u.target.side].name, u.target.name] \
				+ (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if army.time - u.last_hit < 2.0:
		return "Under fire"
	if u.helping != null:
		return "Covering %s" % u.helping.name + (": on the way" if u.is_moving() else "")
	if u.waiting_for_route:
		return "Working out a route…"
	if u.path.is_empty():
		return "Holding position"
	var text := "Moving: about %s to go" % UnitLayer.format_hours(army.hours_left(u))
	if not u.orders.is_empty():
		text += ", then %d more stop%s" % [u.orders.size(), "" if u.orders.size() == 1 else "s"]
	return text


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
