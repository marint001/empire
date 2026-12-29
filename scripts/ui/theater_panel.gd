## TheaterPanel: the window on the left for theaters and battle zones (Z). Two
## pages with the same controls, one for the battle zone and one for the theater
## picked by a click on the map (or in the list): priority, focus, releasing
## land, garrisons and repairs. A theater also has a diplomatic focus and an
## espionage priority. See Theaters and ForeignAffairs for what they do.
class_name TheaterPanel
extends PanelContainer

signal closed
signal show_requested(at: Vector2)
## Something was set: the army takes up new posts.
signal changed
## A few words for the player.
signal said(text: String, tone: String)

const WIDTH := 430.0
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
var whole := false

var _pages: Array[Button] = []
var _text := RichTextLabel.new()
var _controls := VBoxContainer.new()
var _only_theaters := VBoxContainer.new()
# What is set: "priority", "focus", "garrison", "repair", "envoys", "spies" -> { value: Button }.
var _choices := {}
var _release: Button
var _rows := VBoxContainer.new()
var _theater_buttons := {}  # theater -> Button
var _theater_counts := {}  # theater -> Label
var _note := Label.new()
var _shown := []
var _timer := 0.0


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	visible = false
	custom_minimum_size.x = WIDTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var title := Label.new()
	title.text = "Theaters and battle zones"
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Close (Z)", "", func() -> void: closed.emit()))

	var pages := HBoxContainer.new()
	for i in 2:
		var page := _button(["Battle zone", "Theater"][i], ["One battle zone: click it on the map", "A whole theater: all of its battle zones"][i],
				func() -> void: show_page(i == 1))
		page.toggle_mode = true
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pages.add_child(page)
		_pages.append(page)
	column.add_child(pages)
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size.x = WIDTH - 40.0
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 14)
	column.add_child(_text)

	_controls.add_theme_constant_override("separation", 5)
	column.add_child(_controls)
	var priorities := []
	for i in Theaters.PRIORITY_NAMES.size():
		priorities.append([i, Theaters.PRIORITY_NAMES[i], PRIORITY_HINTS[i]])
	_choice(_controls, "priority", "Military priority", priorities)
	_choice(_controls, "focus", "Military focus", FOCUSES)
	_only_theaters.add_theme_constant_override("separation", 5)
	_controls.add_child(_only_theaters)
	_choice(_only_theaters, "envoys", "Diplomatic focus", _numbered(ENVOYS))
	_choice(_only_theaters, "spies", "Espionage", _numbered(SPIES))
	_choice(_controls, "garrison", "Garrisons", GARRISONS)
	_choice(_controls, "repair", "Auto repair", [[1, "On", "Bombed buildings here are repaired; that costs money"],
			[0, "Off", "Bombed buildings here stay as they are"]])
	_release = _button("Release all disloyal land", "Land that was another country's at the start goes back to it. A country that had surrendered lives again, and will be grateful.",
			_release_land)
	_controls.add_child(_release)

	column.add_child(_heading("Theaters"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 2)
	scroll.add_child(_rows)
	column.add_child(scroll)
	_note.theme_type_variation = "DimLabel"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = WIDTH - 40.0
	column.add_child(_note)
	column.add_child(_button("Everything as usual again", "Forget all that was set in every theater and battle zone", func() -> void:
			theaters.clear(army.player)
			changed.emit()
			refresh()))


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


func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "GoldLabel"
	return label


func _word(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 112.0
	label.add_theme_font_size_override("font_size", 14)
	return label


## A click on the map: that battle zone, and its theater.
func pick(at: Vector2) -> void:
	zone = theaters.zone_at(at)
	if zone >= 0:
		theater = theaters.zones[zone].theater
	refresh()


func show_page(for_theaters: bool) -> void:
	whole = for_theaters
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
	out.sort_custom(func(a: int, b: int) -> bool: return land[a] > land[b] if land[a] != land[b] else a < b)
	return out


func refresh() -> void:
	if not visible or theaters == null:
		return
	_timer = 0.7
	var side := army.player
	var counts := army.sync().count_by_area(theaters.zone_of_hex, theaters.zones.size(), side)
	layer.picked = zone
	layer.refresh(counts)
	var list := _which()
	if list != _shown:
		_shown = list
		_build(list)
	for t: int in list:
		var units := _count(counts, theaters.theaters[t].zones)
		(_theater_counts[t] as Label).text = "%d yours%s   %s" % [units[0], " · %d enemy" % units[1] if units[1] > 0 else "",
				Theaters.PRIORITY_NAMES[theaters.priority_of_theater(side, t)]]
		(_theater_buttons[t] as Button).set_pressed_no_signal(t == theater)
	_pages[0].set_pressed_no_signal(not whole)
	_pages[1].set_pressed_no_signal(whole)
	_only_theaters.visible = whole
	var which := chosen_zones()
	_controls.visible = not which.is_empty()
	if which.is_empty():
		_text.text = "[color=#8fa3ad]Click on the map to pick a battle zone and its theater.[/color]"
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
	_note.text = "%d units are on your own orders and do not take part." % following[1]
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
		_text.text += "\n[color=#8fa3ad]Other countries here: %s%s[/color]" % [", ".join(names) if not names.is_empty() else "none",
				" · all envoys and spies: %s a day" % CountryEconomy.money(money) if money > 0.0 else ""]


func _build(list: Array) -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_theater_buttons.clear()
	_theater_counts.clear()
	for t: int in list:
		var row := HBoxContainer.new()
		var title := _button(theaters.theaters[t].name, "Pick this theater and show it on the map", func() -> void:
				theater = t
				whole = true
				zone = -1
				show_requested.emit(theaters.theaters[t].middle)
				refresh())
		title.toggle_mode = true
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(title)
		var count := Label.new()
		count.theme_type_variation = "DimLabel"
		row.add_child(count)
		_theater_counts[t] = count
		_theater_buttons[t] = title
		_rows.add_child(row)
