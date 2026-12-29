## LandDesk: the page Land of the command bar: what is under the mouse, the
## country in short, and what the map can show on top of the land.
class_name LandDesk
extends DeskPage

## The buttons of the mini map do the same.
var filter: MapFilter
var _here: RichTextLabel
var _people: Label
var _growth: Label
var _towns: Label
var _work: Label
var _land: Label


func _build() -> void:
	_here = rich(section("Under the mouse"))
	var on := section("Your country", 300.0)
	_people = line(on, "People")
	_growth = line(on, "Growth")
	_towns = line(on, "Live in towns")
	_work = line(on, "Without work", "People without work are unhappy. Mines, factories and big farms give work.")
	_land = line(on, "Land", "Compared with the start")
	on = section("Show on the map", 330.0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	on.add_child(grid)
	for entry: Array in [["Where people live", "people", filter.people], ["Supply of armies", "supply", filter.supply],
			["Whose sea it is", "waves", filter.waters], ["Fog of war", "fog", filter.fog],
			["Hexes", "grid", filter.grid], ["Measure distance", "ruler", filter.measure]]:
		var original: Button = entry[2]
		var one := button(entry[0], entry[1], original.tooltip_text, func() -> void: original.button_pressed = not original.button_pressed)
		one.toggle_mode = true
		one.set_pressed_no_signal(original.button_pressed)
		original.toggled.connect(one.set_pressed_no_signal)
		one.alignment = HORIZONTAL_ALIGNMENT_LEFT
		one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		one.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(one)
	windows([["Towns and people", "people", "economy", 4, "Every town and village, how fast they grow and why (E, People)"]])


## What is under the mouse: a line for each fact, the most important first.
func show_place(facts: PackedStringArray) -> void:
	if is_visible_in_tree():
		say(_here, "" if facts.is_empty() else "[b]%s[/b]\n%s" % [facts[0], "\n".join(facts.slice(1))])


func refresh() -> void:
	var e := economy.of(army.player)
	var c := politics.countries[army.player]
	var people := economy.people
	put(_people, Population.text(e.population * 1.0e6))
	var growth := people.growth_rate(army.player) * 100.0
	put(_growth, "%+.1f%% a year" % growth, GOOD if growth > 0.0 else BAD)
	put(_towns, "%d%%" % roundi(people.in_places(army.player, people.data.town) / maxf(e.population, 0.01) * 100.0))
	put(_work, "%.1f%%" % (e.unemployment * 100.0), GOOD if e.unemployment < 0.06 else GOLD if e.unemployment < 0.12 else BAD)
	put(_land, "%d%%" % roundi(c.land_share() * 100.0), TEXT if c.land_share() > 0.995 else BAD)
