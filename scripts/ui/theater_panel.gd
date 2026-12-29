## TheaterPanel: the page Battle zones of the command bar (Z). First the
## theaters: pick one on the map or in the list. The second list has the battle
## zones of that theater, with the numbers and colours they have on the map (see
## TheaterLayer). Both have the same controls: priority, focus, releasing
## land, garrisons and repairs. A theater also has a diplomatic focus and an
## espionage priority. See Theaters and ForeignAffairs for what they do.
class_name TheaterPanel
extends HBoxContainer

## Show this place, and so many km around it.
signal show_requested(at: Vector2, km: float)
## Something was set: the army takes up new posts.
signal changed
## A few words for the player.
signal said(text: String, tone: String)

const PRIORITY_HINTS := ["No guards at all", "Half as many guards as elsewhere", "As many guards as elsewhere",
		"Four times as many guards as elsewhere"]
## In the order of the buttons: the focus, its name, what it does.
const FOCUSES := [[Theaters.Focus.DEFENSIVE, "Defensive", "Units guard the towns as well as the border, and never march out to attack"],
		[Theaters.Focus.BALANCED, "Balanced", "Units do what the alert level says"],
		[Theaters.Focus.OFFENSIVE, "Offensive", "Units gather at the border near it. In a war they march in and take it."]]
const GARRISONS := [[Theaters.Garrison.MOST, "Maximize", "Two units in every town here, on any alert level"],
		[Theaters.Garrison.USUAL, "As usual", "The alert level decides"],
		[Theaters.Garrison.CLEARED, "Clear all", "No unit stands or rests in the towns here"]]
const ENVOYS := [["None", "No envoys"], ["Limited", "A few offers: relations rise slowly, to 25 at most"],
		["Balanced", "Relations rise by about 6 a month, to 45 at most"],
		["Aggressive", "Many offers: relations rise by about 12 a month, to 65 at most. Costs the most."]]
const SPIES := [["None", "No spies"], ["Cautious", "They watch one battle zone a day and are seldom caught"],
		["Moderate", "They watch two battle zones a day, and now and then bring home a technology"],
		["Aggressive", "They watch five battle zones a day and steal more, but are caught often: relations drop"]]

var theaters: Theaters
var politics: PoliticalMap
var army: Army
## Tells which units follow the alert level.
var alerts: Alerts
var affairs: ForeignAffairs
var layer: TheaterLayer
## The battle zone and the theater picked (-1: none).
var zone := -1
var theater := -1
## Is the page for whole theaters open?
var whole := true

var _pages: Array[Button] = []
var _text := RichTextLabel.new()
var _controls := VBoxContainer.new()
var _only_theaters := VBoxContainer.new()
var _more := VBoxContainer.new()
# What is set: "priority", "focus", "garrison", "repair", "envoys", "spies" -> { value: Button }.
var _choices := {}
var _release: Button
var _rows := VBoxContainer.new()
var _list_title: Label
var _buttons := {}  # theater or zone -> Button
var _counts := {}  # theater or zone -> Label
var _note := Label.new()
var _shown := []
var _timer := 0.0


func _ready() -> void:
	visible = false
	add_theme_constant_override("separation", 14)
	# Left: which one. Middle and right: what to do there.
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 400.0
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	var pages := HBoxContainer.new()
	for i in 2:
		var page := _button(["1  Theaters", "2  Battle zones"][i], ["The big parts of the world: click one on the map", "The parts of the theater you picked: click one on the map"][i],
				func() -> void: show_page(i == 0))
		page.toggle_mode = true
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pages.add_child(page)
		_pages.append(page)
	column.add_child(pages)
	_list_title = DeskPage.heading("")
	column.add_child(_list_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 2)
	scroll.add_child(_rows)
	column.add_child(scroll)

	add_child(VSeparator.new())
	column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	_text.bbcode_enabled = true
	_text.scroll_active = false
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 15)
	column.add_child(_text)
	_controls.add_theme_constant_override("separation", 5)
	column.add_child(_controls)
	var priorities := []
	for i in Theaters.PRIORITY_NAMES.size():
		priorities.append([i, Theaters.PRIORITY_NAMES[i], PRIORITY_HINTS[i]])
	_choice(_controls, "priority", "Priority", priorities)
	_choice(_controls, "focus", "Focus", FOCUSES)
	_choice(_controls, "garrison", "Garrisons", GARRISONS)

	add_child(VSeparator.new())
	column = VBoxContainer.new()
	column.custom_minimum_size.x = 420.0
	column.add_theme_constant_override("separation", 5)
	add_child(column)
	column.add_child(_more)
	_more.add_theme_constant_override("separation", 5)
	_only_theaters.add_theme_constant_override("separation", 5)
	_more.add_child(_only_theaters)
	_choice(_only_theaters, "envoys", "Envoys", _numbered(ENVOYS))
	_choice(_only_theaters, "spies", "Spies", _numbered(SPIES))
	_choice(_more, "repair", "Auto repair", [[1, "On", "Bombed buildings here are repaired; that costs money"],
			[0, "Off", "Bombed buildings here stay as they are"]])
	var row := HBoxContainer.new()
	_release = _button("Release all disloyal land", "Land that was another country's at the start goes back to it. A country that had surrendered lives again, and will be grateful.",
			_release_land)
	_release.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_release)
	row.add_child(_button("All as usual again", "Forget all that was set in every theater and battle zone", func() -> void:
			theaters.clear(army.player)
			changed.emit()
			refresh()))
	_more.add_child(row)
	_note.theme_type_variation = "DimLabel"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = 420.0
	column.add_child(_note)


## Names and hints as choices 0, 1, 2...
static func _numbered(list: Array) -> Array:
	var out := []
	for i in list.size():
		out.append([i, list[i][0], list[i][1]])
	return out


## A row of buttons of which one is on: [value, name, hint] each.
func _choice(on: Container, what: String, title: String, values: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(_word(title))
	_choices[what] = {}
	for value: Array in values:
		var button := _button(value[1], value[2], func() -> void: _put(what, value[0]))
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		_choices[what][value[0]] = button
	on.add_child(row)


func _button(text: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = "SmallButton"
	button.pressed.connect(action)
	return button


func _word(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 84.0
	label.add_theme_font_size_override("font_size", 14)
	return label


## A click on the map: that battle zone, and its theater.
func pick(at: Vector2) -> void:
	zone = theaters.zone_at(at)
	if zone >= 0:
		theater = theaters.zones[zone].theater
	refresh()


## Pick a theater, or one of its battle zones, and look at it.
func choose_theater(t: int) -> void:
	theater = t
	zone = -1
	show_requested.emit(theaters.theaters[t].middle, _across(theaters.theaters[t].zones))
	refresh()


func choose_zone(z: int) -> void:
	zone = z
	theater = theaters.zones[z].theater
	refresh()


# About how many km across these zones are together.
func _across(which: Array) -> float:
	var hexes := 0
	var middle: Vector2 = theaters.zones[which[0]].middle if not which.is_empty() else Vector2.ZERO
	var far := 0.0
	for z: int in which:
		hexes += theaters.zones[z].hexes.size()
		far = maxf(far, Globe.distance(middle, theaters.zones[z].middle))
	return maxf(far * 1.3, sqrt(hexes) * HexGrid.WIDTH * 1.6)


## Open the window: at the theater of the capital, if none was picked yet.
func open() -> void:
	if theater < 0:
		var home := politics.capital_of(army.player)
		if home != null:
			theater = theaters.zones[theaters.zone_of_hex[home.hex]].theater
	refresh()


func show_page(for_theaters: bool) -> void:
	whole = for_theaters
	if not whole and theater >= 0:
		if zone < 0 or theaters.zones[zone].theater != theater:
			zone = -1 if theaters.theaters[theater].zones.is_empty() else theaters.theaters[theater].zones[0]
		show_requested.emit(theaters.theaters[theater].middle, _across(theaters.theaters[theater].zones))
	refresh()


## The battle zones that the controls are about.
func chosen_zones() -> Array[int]:
	var out: Array[int] = []
	if whole and theater >= 0:
		out.assign(theaters.theaters[theater].zones)
	elif not whole and zone >= 0:
		out.append(zone)
	return out


func _put(what: String, value: int) -> void:
	var side := army.player
	var which := chosen_zones()
	if which.is_empty():
		return
	match what:
		"priority":
			if whole:
				theaters.set_theater(side, theater, value as Theaters.Priority)
			else:
				theaters.set_zone(side, zone, value as Theaters.Priority, theaters.focus_of(side, zone))
		"focus":
			theaters.set_focus(side, which, value as Theaters.Focus)
		"garrison":
			theaters.set_garrison(side, which, value as Theaters.Garrison)
		"repair":
			theaters.set_repairs(side, which, value == 1)
		"envoys":
			theaters.set_envoys(side, theater, value)
		"spies":
			theaters.set_spies(side, theater, value)
	changed.emit()
	refresh()


## What is set now. For a whole theater: what all its zones have, or null.
func _value(what: String) -> Variant:
	var side := army.player
	if what == "priority":
		return theaters.priority_of_theater(side, theater) if whole else theaters.priority_of_zone(side, zone)
	if what == "envoys":
		return theaters.envoys_of(side, theater)
	if what == "spies":
		return theaters.spies_of(side, theater)
	var found: Variant = null
	for z in chosen_zones():
		var value := 0
		match what:
			"focus": value = theaters.focus_of(side, z)
			"garrison": value = theaters.garrison_of(side, z)
			"repair": value = int(theaters.repairs(side, z))
		if found != null and found != value:
			return null
		found = value
	return found


func _release_land() -> void:
	var done := affairs.release(army.player, chosen_zones())
	var names := PackedStringArray()
	for id: int in done.to:
		names.append(politics.countries[id].name)
	if done.hexes > 0:
		said.emit("%d hexes given back to %s." % [done.hexes, " and ".join(names)], "good")
	if done.at_war > 0:
		said.emit("%d hexes were kept: you are at war with the country they came from." % done.at_war, "warn")
	changed.emit()
	refresh()


func _process(delta: float) -> void:
	_timer -= delta
	if visible and _timer <= 0.0:
		refresh()


## The theaters that matter to the player: with land of theirs or of an enemy.
func _which() -> Array:
	var sides := PackedByteArray()
	sides.resize(politics.countries.size())
	sides[army.player] = 1
	for c in politics.country_list():
		if politics.at_war(army.player, c.id):
			sides[c.id] = 1
	var held := MapTables.zones_held(politics.owner, theaters.zone_of_hex, theaters.zones.size(), sides, army.player)
	var land := {}
	for zone_id in held.size():
		if held[zone_id] >= 0:
			var t: int = theaters.zones[zone_id].theater
			land[t] = land.get(t, 0) + held[zone_id]
	var out := land.keys()
	var home := politics.capital_of(army.player)
	var first: int = theaters.zones[theaters.zone_of_hex[home.hex]].theater if home != null else -1
	out.sort_custom(func(a: int, b: int) -> bool:
			if (a == first) != (b == first):
				return a == first
			return land[a] > land[b] if land[a] != land[b] else a < b)
	return out


func refresh() -> void:
	if not visible or theaters == null:
		return
	_timer = 0.7
	var side := army.player
	var counts := army.sync().count_by_area(theaters.zone_of_hex, theaters.zones.size(), side)
	layer.whole = whole
	layer.theater = theater
	layer.picked = zone
	layer.refresh(counts)
	var list: Array = _which() if whole else theaters.theaters[theater].zones.duplicate() if theater >= 0 else []
	if [whole, list] != _shown:
		_shown = [whole, list]
		_build(list)
	for each: int in list:
		var units := _count(counts, theaters.theaters[each].zones if whole else [each])
		(_counts[each] as Label).text = "%d yours%s   %s" % [units[0], " · %d enemy" % units[1] if units[1] > 0 else "",
				Theaters.PRIORITY_NAMES[theaters.priority_of_theater(side, each) if whole else theaters.priority_of_zone(side, each)]]
		(_buttons[each] as Button).set_pressed_no_signal(each == (theater if whole else zone))
	_list_title.text = "YOURS, AND THOSE WITH ENEMIES" if whole else "" if theater < 0 else ("%s: %d battle zones" % [
			theaters.theaters[theater].name, list.size()]).to_upper()
	_pages[0].set_pressed_no_signal(whole)
	_pages[1].set_pressed_no_signal(not whole)
	_pages[1].disabled = theater < 0
	_only_theaters.visible = whole
	var which := chosen_zones()
	_controls.visible = not which.is_empty()
	_more.visible = not which.is_empty()
	if which.is_empty():
		_text.text = "[color=#a9ad93]Click on the map to pick %s.[/color]" % ("a theater" if whole else "a battle zone")
	else:
		_describe(which, _count(counts, which))
		for what: String in _choices:
			if whole or what not in ["envoys", "spies"]:
				var now: Variant = _value(what)
				for value: int in _choices[what]:
					(_choices[what][value] as Button).set_pressed_no_signal(now != null and value == now)
		var foreign := theaters.foreign_land(side, which).size()
		_release.disabled = foreign == 0
		_release.text = "Release all disloyal land (%d hexes)" % foreign if foreign > 0 else "Release all disloyal land (none here)"
	var following := army.sync().readiness(side)
	var level: Alerts.Level = politics.countries[side].alert.land
	_note.text = "%d units are on your own orders and do not take part." % following[1] if following[1] > 0 else ""
	if level < Alerts.Level.MEDIUM:
		_note.text += " Your ground forces are on %s alert: nobody stands guard at the border. Set Medium or higher." % AlertPanel.level_name(level)


static func _count(counts: PackedInt32Array, which: Array) -> Array[int]:
	var out: Array[int] = [0, 0]
	for z: int in which:
		out[0] += counts[z * 2]
		out[1] += counts[z * 2 + 1]
	return out


func _describe(which: Array[int], units: Array[int]) -> void:
	var side := army.player
	var all := 0
	var own := 0
	var hostile := 0
	for z in which:
		all += theaters.zones[z].hexes.size()
		hostile += theaters.enemy_land(side, z)
		for h: int in theaters.zones[z].hexes:
			own += int(politics.owner[h] == side)
	var title := "[b]%s[/b]" % theaters.theaters[theater].name if whole \
			else "[b]%s[/b], %s" % [theaters.zones[zone].name, theaters.theaters[theater].name]
	_text.text = "%s\n%d of your units · %d enemies seen · you hold %d%%%s" % [title, units[0], units[1],
			roundi(100.0 * own / all), ", enemies %d%%" % roundi(100.0 * hostile / all) if hostile > 0 else ""]
	if whole:
		var names := PackedStringArray()
		for id in affairs.countries_in(side, theater):
			names.append(politics.countries[id].name)
		var money := affairs.cost(side)
		_text.text += "\n[color=#a9ad93]Other countries here: %s%s[/color]" % [", ".join(names) if not names.is_empty() else "none",
				" · all envoys and spies: %s a day" % CountryEconomy.money(money) if money > 0.0 else ""]


func _build(list: Array) -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_buttons.clear()
	_counts.clear()
	for i in list.size():
		var each: int = list[i]
		var row := HBoxContainer.new()
		var swatch := ColorRect.new()
		swatch.color = layer.colour_of_theater(each) if whole else layer.colour_of_zone(each)
		swatch.custom_minimum_size = Vector2(14, 14)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)
		var title := _button(theaters.theaters[each].name if whole else "%d  %s" % [i + 1, theaters.zones[each].name],
				"Pick it and show it on the map", choose_theater.bind(each) if whole else choose_zone.bind(each))
		title.toggle_mode = true
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.clip_text = true
		row.add_child(title)
		var count := Label.new()
		count.theme_type_variation = "DimLabel"
		row.add_child(count)
		_counts[each] = count
		_buttons[each] = title
		_rows.add_child(row)
