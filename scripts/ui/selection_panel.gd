## SelectionPanel: what is selected on the map, on the command bar: a unit with all
## its numbers, or several units side by side, and the player's orders for them
## (ForcesBar.orders); or a town, a village or a building.
class_name SelectionPanel
extends HBoxContainer

## Something is shown now that belongs on this page of the command bar ("forces" or
## "land"), or nothing is ("").
signal shown(tab: String)
## Select only this unit.
signal picked(u: Unit)

const AIR_HELP := "[color=#a9ad93]Right-click inside the ring: patrol there. On an enemy unit or building: attack it, again and again until it is gone. On another airfield of yours: move there. H calls them home.[/color]"
const MISSILE_HELP := "[color=#a9ad93]Right-click an enemy building or unit inside the ring: fire a salvo at it. A regiment on vehicles set to Attack fires by itself at what matters most to the enemy.[/color]"
const SHIP_HELP := "[color=#a9ad93]Right-click the sea: sail there. On an enemy ship, or on troops or a building near the coast: attack it. On your own port: go in for fuel, ammunition and repairs. Off an enemy port ships let nothing in or out, and your troops can land there.[/color]"
const DECK_HELP := "[color=#a9ad93]Right-click it with aircraft to station them on board.[/color]"
const RADAR_HELP := "[color=#a9ad93]The ring shows how far it sees high-flying aircraft.[/color]"
## So many units have a card of their own; more are a table.
const MOST_CARDS := 4
const MOST_ROWS := 60

var army: Army
var politics: PoliticalMap
var economy: Economy
## Knows the words and numbers of units.
var card := UnitCard.new()

# Seconds until the text is brought up to date.
var _timer := 0.0
var _flag := TextureRect.new()
var _picture := UnitArt.Picture.new("infantry", null)
var _text: RichTextLabel
var _data: RichTextLabel
var _cards: Array[UnitMiniCard] = []
var _orders := MarginContainer.new()
var _line := VSeparator.new()
var _units: Array[Unit] = []
var _city: City
var _facility: Facility
var _village: Population.Place


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	visible = false
	card.visible = false  # (only its words are used here)
	add_child(card)
	var left := VBoxContainer.new()
	for each: Control in [_flag, _picture]:
		each.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		each.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left.add_child(each)
	add_child(left)
	_text = DeskPage.rich(self)
	_text.add_theme_font_size_override("bold_font_size", 16)
	_data = DeskPage.rich(self)
	_data.add_theme_font_size_override("normal_font_size", 13)
	_data.add_theme_constant_override("table_h_separation", 10)
	_data.add_theme_constant_override("table_v_separation", 3)
	for i in MOST_CARDS:
		var one := UnitMiniCard.new()
		one.pressed.connect(func() -> void: picked.emit(one.unit))
		add_child(one)
		_cards.append(one)
	add_child(_line)
	_orders.custom_minimum_size.x = 300.0
	add_child(_orders)


## The order buttons (ForcesBar.orders).
func set_orders(box: Control) -> void:
	_orders.add_child(box)


## The country that owns what is shown (null for units of several countries).
func _owner() -> Country:
	if _village:
		return politics.country_at(_village.hex)
	if _facility:
		return politics.countries[_facility.owner]
	if _city:
		return politics.countries[_city.owner]
	return null if _units.is_empty() else politics.countries[_units[0].side] if _units.all(func(u: Unit) -> bool:
			return u.side == _units[0].side) else null


func show_units(units: Array[Unit]) -> void:
	_show(units, null, null, null)


func show_city(city: City) -> void:
	_show([] as Array[Unit], city, null, null)


func show_facility(f: Facility) -> void:
	_show([] as Array[Unit], null, f, null)


func show_village(place: Population.Place) -> void:
	_show([] as Array[Unit], null, null, place)


func _show(units: Array[Unit], city: City, f: Facility, village: Population.Place) -> void:
	_units = units
	_city = city
	_facility = f
	_village = village
	_refresh()
	shown.emit("forces" if not units.is_empty() else "land" if has_place() else "")


## Is a town, a village or a building shown?
func has_place() -> bool:
	return _city != null or _facility != null or _village != null


## The building shown now, or null.
func shown_facility() -> Facility:
	return _facility


func _process(delta: float) -> void:
	_timer -= delta
	# Moving units change their status all the time; a village can become a town.
	if (visible and _timer <= 0.0) or (_village != null and _village.city != null):
		_refresh()


func _refresh() -> void:
	_timer = 0.15
	if _village != null and _village.city != null:
		show_city(_village.city)  # it has just become a town
		return
	if _units.is_empty() and not has_place():
		return
	var country := _owner()
	var one := _units.size() == 1
	var few := _units.size() > 1 and _units.size() <= MOST_CARDS
	_flag.visible = country != null and not few
	if country != null:
		_flag.texture = Flags.of(country)
	_flag.get_parent().visible = not few
	_picture.visible = one
	_text.visible = not few
	_data.visible = one or _units.size() > MOST_CARDS
	_data.size_flags_stretch_ratio = 2.4 if one else 1.35
	for i in MOST_CARDS:
		_cards[i].visible = few and i < _units.size()
		if _cards[i].visible:
			_cards[i].show_unit(_units[i], card)
	var own := _units.any(func(u: Unit) -> bool: return u.side == army.player and u.mobile)
	_orders.visible = own
	_line.visible = own
	if few:
		return
	if _village:
		DeskPage.say(_text, _village_text(_village))
	elif _facility:
		DeskPage.say(_text, _facility_text(_facility))
	elif _city:
		DeskPage.say(_text, _city_text(_city))
	elif one:
		var u := _units[0]
		var picture: String = army.types.kinds[u.kind].get("picture", u.kind)
		if _picture.kind != picture or _picture.country != country:
			_picture.kind = picture
			_picture.country = country
			_picture.queue_redraw()
		DeskPage.say(_text, "%s\n%s" % [card.title_of(u), _unit_text()])
		DeskPage.say(_data, card.numbers(u))
	else:
		DeskPage.say(_text, card.title_of_many(_units, country != null) + "\n" + card.sums(_units))
		DeskPage.say(_data, card.table_of_many(_units, MOST_ROWS))


## About one unit: what it is doing and what its weapons are.
func _unit_text() -> String:
	var u := _units[0]
	var own := u.side == army.player
	var lines := PackedStringArray()
	if not card.is_known(u):
		lines.append("[color=#ffb842]Last seen here; it may have moved.[/color]")
	var level := card.rating.explained(u)
	if level != "":
		lines.append(level)
	if card.is_open(u):
		lines.append(card.status(u))
	if own and u.refit_to != "":
		lines.append("[color=#a5d86a]Getting new weapons (%s): %d days%s[/color]" % [army.types.kinds[u.refit_to].name, ceili(u.refit_days),
				"" if economy.production.can_work_on(u) else ", waits until it stands still on your own land, out of battle"])
	elif own and economy.production.newer_for(u) != "":
		lines.append("[color=#ffb842]Newer weapons are ready for it: Production (B).[/color]")
	var kind: Dictionary = army.types.kinds[u.kind]
	var gear := army.types.equipment(u.kind, politics.countries[u.side].bloc)
	if not gear.is_empty():
		lines.append("[color=#a9ad93]%s: %s[/color]" % [kind.name, gear.specs])
	if kind.has("note"):
		lines.append("[i]%s[/i]" % kind.note)
	if own and u.domain == "air":
		lines.append(AIR_HELP)
	if own and u.domain == "sea":
		lines.append(SHIP_HELP)
	if own and u.deck != null:
		lines.append(DECK_HELP)
	if own and u.strike_km > 0.0:
		lines.append(MISSILE_HELP)
	if own and u.radar_km > 0.0:
		lines.append(RADAR_HELP)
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
	lines.append("[color=#a9ad93]Sees %d km around it, supplies armies, and factories can be built within %d km.[/color]" % [
			army.types.city_sight_km, economy.data.city_radius_km])
	return "\n".join(lines)


func _village_text(place: Population.Place) -> String:
	var country := politics.country_at(place.hex)
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   [color=#%s]%s[/color]" % [place.name, country.colour.lightened(0.3).to_html(false), country.name])
	lines.append_array(_place_lines(place))
	var years := economy.people.years_to_town(place)
	if years == INF:
		lines.append("[color=#a9ad93]Too little work here to become a town. More buildings nearby, or a railway, would help.[/color]")
	else:
		lines.append("[color=#a9ad93]Becomes a town (%s people) in about %s.[/color]" % [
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
		lines.append("[color=#ffc44d]Click it again, or press B, to build units here.[/color]")
	lines.append("[color=#a9ad93]%d jobs · upkeep %s a day[/color]" % [k.jobs, CountryEconomy.money(k.upkeep)])
	return "\n".join(lines)


## The aircraft units of an airfield, in a line.
func _living_at(f: Facility, most: int) -> String:
	var names := PackedStringArray()
	for u in army.units:
		if u.base == f and u.alive:
			names.append(u.name)
	return "Home of %d of at most %d aircraft units%s" % [names.size(), most, "" if names.is_empty() else ": " + ", ".join(names)]


## What a building that makes units is doing now, in a line.
func queue_text(f: Facility) -> String:
	if f.queue.is_empty():
		return "Not building anything"
	var first: String = army.types.kinds[f.queue[0]].name
	var after := " · %d more" % (f.queue.size() - 1) if f.queue.size() > 1 else ""
	if f.paid:
		return "Building: %s, day %d of %d%s" % [first.to_lower(), int(f.training) + 1,
				int(economy.production.days_of(f.queue[0])), after]
	return "[color=#ffc44d]%s waits for %s[/color]%s" % [first, economy.production.waiting_for(f), after]
