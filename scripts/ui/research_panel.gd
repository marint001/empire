## ResearchPanel: the window for research, opened with the Research button or
## the R key. Two trees (see ResearchTree): Technology and Arms,
## and a table that compares the countries (see NationsTable). On the right:
## what the research centres are working on, the money, and the details of the
## technology that was clicked.
class_name ResearchPanel
extends PanelContainer

## The player wants to place this kind of building.
signal place_requested(kind: String)

const DIM := Color(0.663, 0.678, 0.576)
const WARN := Color(1.0, 0.72, 0.26)

var economy: Economy
var politics: PoliticalMap
var army: Army
## The technology whose details are shown ("" for none).
var chosen := ""

var _tabs := TabContainer.new()
var _trees: Array[ResearchTree] = []
var _nations := NationsTable.new()
var _title := Label.new()
var _work := VBoxContainer.new()
var _waiting := Label.new()
var _slider := HSlider.new()
var _money := Label.new()
var _auto := {}  # half of the tree (Research.TABS) -> TickBox
var _more := Button.new()
var _details := RichTextLabel.new()
var _start := Button.new()
var _first := Button.new()
var _timer := 0.0
# What is being worked on, as shown: rows are made again only when it changes.
var _shown: Array[String] = []
var _bars := {}  # technology -> [ProgressBar, Label]


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	var column := VBoxContainer.new()
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_title.text = "Research"
	_title.add_theme_font_size_override("font_size", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := Button.new()
	close.text = "Close (R)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	header.add_child(close)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	_tabs.focus_mode = Control.FOCUS_NONE
	_tabs.custom_minimum_size = Vector2(1186, 726)
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_tabs)

	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(320, 0)
	side.add_theme_constant_override("separation", 7)
	row.add_child(side)
	var auto_row := HBoxContainer.new()
	auto_row.add_theme_constant_override("separation", 8)
	auto_row.add_child(_label("Auto research", WARN, 16))
	for tab: String in Research.TABS:
		var tick := TickBox.new()
		tick.text = Research.TABS[tab]
		tick.tooltip_text = "Research centres with nothing to do choose something from %s by themselves.\n%s\nWith both ticked they share the work. What you put on the list yourself still goes first." % [
				Research.TABS[tab], "New weapons often need some technology too: they learn that as well." if tab == "units"
				else "Better farms, mines, factories, transport, medicine and schools."]
		tick.toggled.connect(func(on: bool) -> void:
				economy.research.set_auto(army.player, tab, on)
				refresh())
		auto_row.add_child(tick)
		_auto[tab] = tick
	side.add_child(auto_row)
	side.add_child(HSeparator.new())
	side.add_child(_label("Working on", WARN, 16))
	side.add_child(_work)
	_wrap(_waiting)
	side.add_child(_waiting)
	side.add_child(HSeparator.new())
	var spending_title := _label("Research spending", WARN, 16)
	spending_title.mouse_filter = Control.MOUSE_FILTER_STOP
	spending_title.tooltip_text = "The share of your economy (everything your country makes) that you are ready to spend on research.\nThe money is divided over the technologies your centres are working on.\nEach can use only so much a day, so it always takes some time. What cannot be used stays in the treasury.\nMore centres work on more technologies at once, and can use more money."
	side.add_child(spending_title)
	_slider.min_value = 0.0
	_slider.max_value = 15.0
	_slider.step = 0.25
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.value_changed.connect(func(value: float) -> void:
			economy.set_rate(army.player, "rnd", value / 100.0)
			refresh())
	side.add_child(_slider)
	_wrap(_money)
	side.add_child(_money)
	_more.focus_mode = Control.FOCUS_NONE
	_more.pressed.connect(func() -> void:
			visible = false
			place_requested.emit("lab"))
	side.add_child(_more)
	side.add_child(HSeparator.new())
	_details.bbcode_enabled = true
	_details.fit_content = true
	_details.scroll_active = false
	_details.add_theme_font_size_override("normal_font_size", 14)
	_details.add_theme_font_size_override("bold_font_size", 16)
	_details.add_theme_font_size_override("italics_font_size", 14)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()  # long texts scroll, so the window keeps its size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_details)
	side.add_child(scroll)
	for button: Button in [_start, _first]:
		button.focus_mode = Control.FOCUS_NONE
		side.add_child(button)
	_start.pressed.connect(func() -> void: want(chosen))
	_first.text = "Work on this first"
	_first.pressed.connect(func() -> void:
			economy.research.put_first(army.player, chosen)
			refresh())
	visible = false


func toggle() -> void:
	visible = not visible
	refresh()


func _process(delta: float) -> void:
	_timer -= delta
	if visible and _timer <= 0.0:
		_timer = 0.3
		refresh()


## Click on a card: show its details.
func choose(id: String) -> void:
	chosen = id
	refresh()


## Put a technology on the list, or take it off again.
func want(id: String) -> void:
	chosen = id
	if id in economy.of(army.player).research_queue:
		economy.research.remove(army.player, id)
	else:
		var refused := economy.research.add(army.player, id)
		if refused != "":
			economy.message.emit(refused, "warn")
	refresh()


func _build_trees() -> void:
	for pair: Array in [["Technology", economy.research.data.technology, 44.0], ["Arms", economy.research.data.units, 68.0]]:
		var tree := ResearchTree.new()
		tree.economy = economy
		tree.politics = politics
		tree.army = army
		tree.setup(pair[1], pair[2])
		tree.picked.connect(choose)
		tree.wanted.connect(want)
		var scroll := ScrollContainer.new()
		scroll.name = pair[0]
		scroll.add_child(tree)
		_tabs.add_child(scroll)
		_trees.append(tree)
	_nations.economy = economy
	_nations.politics = politics
	_nations.army = army
	_nations.setup()
	_nations.picked.connect(choose)
	var nations_scroll := ScrollContainer.new()
	nations_scroll.name = "Nations"
	nations_scroll.add_child(_nations)
	_tabs.add_child(nations_scroll)


func refresh() -> void:
	if not visible or economy == null:
		return
	if _trees.is_empty():
		_build_trees()
	var side := army.player
	var research := economy.research
	var e := economy.of(side)
	for tree in _trees:
		tree.chosen = chosen
		tree.queue_redraw()
	_nations.chosen = chosen
	_nations.queue_redraw()
	var places := research.centres(side)
	_title.text = "Research   ·   %d of %d technologies known" % [e.known.size(), research.open_techs]

	# What is being worked on.
	var working := research.active(side)
	if working != _shown or _work.get_child_count() == 0:
		_shown = working.duplicate()
		_bars.clear()
		for child in _work.get_children():
			_work.remove_child(child)
			child.queue_free()
		for id in working:
			_work.add_child(_label(research.techs[id].name))
			var line := HBoxContainer.new()
			var bar := ProgressBar.new()
			bar.custom_minimum_size = Vector2(190, 14)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.show_percentage = false
			var fill := StyleBoxFlat.new()
			fill.bg_color = ResearchTree.WORKING
			fill.set_corner_radius_all(4)
			bar.add_theme_stylebox_override("fill", fill)
			line.add_child(bar)
			var left := _label("", DIM, 13)
			line.add_child(left)
			_work.add_child(line)
			_bars[id] = [bar, left]
		if working.is_empty():
			var nothing := _label("You know everything there is to know." if research.knows_all(side) else "Nothing. Click a technology, then \"Research this\" (or double-click it). Or tick Auto research."
					if places > 0 else "You have no research centre: build one.", WARN, 14)
			_wrap(nothing)
			_work.add_child(nothing)
	for id: String in _bars:
		(_bars[id][0] as ProgressBar).value = research.progress(side, id) * 100.0
		var days := research.days_left(side, id)
		(_bars[id][1] as Label).text = "no money" if days == INF else "%d days" % ceili(days)
	var later := PackedStringArray()
	for id in e.research_queue:
		if id not in working:
			later.append(research.techs[id].name)
	_waiting.text = "" if later.is_empty() else "Then: " + ", ".join(later)
	_waiting.visible = not later.is_empty()

	# Money.
	_slider.set_value_no_signal(e.spending.rnd * 100.0)
	var budget: float = e.gdp * e.spending.rnd
	var could := 0.0
	for id in working:
		could += research.most_a_day(side, id)
	_money.text = "%.2f%% of the economy: at most %s a day. Really spent now: %s a day.%s" % [e.spending.rnd * 100.0,
			CountryEconomy.money(budget), CountryEconomy.money(research.spending(side)),
			"" if working.is_empty()
			else " Too little: your centres could use %s. Set it to %.2f%% for full speed." % [CountryEconomy.money(could),
					ceilf(could / e.gdp * 400.0) / 4.0] if could > budget + 0.005
			else " That is full speed: more money changes nothing, another centre does."]
	var lab: Dictionary = economy.kinds.lab
	_more.text = "Build a research centre (%s) · you have %d" % [CountryEconomy.money(lab.cost), places]
	for tab: String in _auto:
		(_auto[tab] as TickBox).set_pressed_no_signal(e.auto_research[tab])
	_show_details(side)


func _show_details(side: int) -> void:
	var research := economy.research
	_start.visible = chosen != ""
	_first.visible = false
	if chosen == "":
		_details.text = "[color=#a9ad93]Click a technology to see what it brings. Green: known. Blue: being worked on. Orange: on your list. White: you can start it now.[/color]"
		return
	var tech: Dictionary = research.techs[chosen]
	var lines := PackedStringArray(["[b]%s[/b]" % tech.name])
	if tech.has("why"):
		lines.append("[i]%s[/i]" % tech.why)
	if tech.has("milestone"):
		lines.append("[color=#ffc44d]Milestone:[/color] %s" % tech.milestone)
	lines.append("[color=#a9ad93]In the real world: about %d.[/color]" % tech.year)
	var gives := research.gives_text(chosen)
	if gives != "":
		lines.append("[color=#ffc44d]%s[/color]" % gives)
	for kind: String in tech.gives.get("unit", []):
		lines.append_array(_unit_lines(kind, side))
	var known := research.is_known(side, chosen)
	var missing := research.missing(side, chosen)
	if known:
		lines.append("[color=#7ddc6b]You know this.[/color]")
	elif research.is_soon(chosen):
		lines.append("[color=#a9ad93]Not in the game yet: these units come with a later step (ships).[/color]")
	else:
		var price := research.cost(side, chosen)
		var era: Dictionary = research.data.eras[int(tech.era) - 1]
		lines.append("Costs %s, at least %d days" % [CountryEconomy.money(price),
				ceili(float(era.days) * float(tech.get("size", 1.0)) / research.speed(side))])
		if price > float(era.cost) * float(tech.get("size", 1.0)) * 1.02:
			lines.append("[color=#a9ad93]Dearer because the world is not that far yet.[/color]")
		if not missing.is_empty():
			var names := PackedStringArray()
			for id in missing:
				names.append(research.techs[id].name)
			lines.append("First: %s" % ", ".join(names))
	var text := "\n".join(lines)
	if _details.text != text:
		_details.text = text
	var listed: bool = chosen in economy.of(side).research_queue
	_start.visible = not known and not research.is_soon(chosen)
	_start.text = "Take off the list" if listed else "Research this" if missing.is_empty() \
			else "Research this and %d before it" % missing.size()
	_first.visible = listed and economy.of(side).research_queue[0] != chosen


## The numbers of a unit model next to the one the country has now.
func _unit_lines(kind: String, side: int) -> PackedStringArray:
	var entry: Dictionary = army.types.kinds[kind]
	var out := PackedStringArray()
	var gear := army.types.equipment(kind, politics.countries[side].bloc)
	out.append("%s\n[color=#a9ad93]%s[/color]" % [gear.get("name", ""), gear.get("specs", "")])
	if entry.has("note"):
		out.append("[color=#a9ad93]%s[/color]" % entry.note)
	var now := economy.production.newest(side, entry.line)
	var plain := func(value: float) -> String:
		return str(int(value)) if value == roundf(value) else str(snappedf(value, 0.1))
	var compare := func(what: String, unit: String) -> String:
		var usual := 1.0 if what == "defence" else 0.0
		var text: String = plain.call(float(entry.get(what, usual))) + unit
		if now != "" and now != kind:
			text += " [color=#a9ad93](yours now: %s)[/color]" % plain.call(float(army.types.kinds[now].get(what, usual)))
		return text
	if entry.get("domain", "land") == "air":
		out.append("Against aircraft %s\nBombs %s\nToughness %s" % [compare.call("damage_air", ""), compare.call("bomb", ""),
				compare.call("defence", "")])
		if entry.has("missile_km"):
			out.append("Fires missiles at aircraft within %s" % compare.call("missile_km", " km"))
		out.append("Speed %s\nRange %s\nSees %s" % [compare.call("speed_kmh", " km/h"), compare.call("fuel_km", " km"),
				compare.call("sight_km", " km")])
		out.append("Price %s and %d goods, needs fuel and an airfield" % [CountryEconomy.money(entry.cost), entry.goods])
		return out
	if entry.get("domain", "land") == "sea":
		out.append_array(_ship_lines(entry, compare))
		return out
	if entry.has("strike_km"):
		out.append("Missiles fly %s\nDamage of one missile %s\nMissiles in a salvo %s\nUsual miss %s" % [compare.call("strike_km", " km"),
				compare.call("strike", ""), compare.call("salvo", ""), "%d m" % roundi(float(entry.miss_km) * 1000.0)])
		out.append("Speed %s\nPrice %s and %d goods, needs fuel" % [compare.call("speed_kmh", " km/h"), CountryEconomy.money(entry.cost), entry.goods])
		return out
	if entry.has("radar_km"):
		out.append("Sees aircraft and missiles within %s" % compare.call("radar_km", " km"))
		out.append("Price %s with its building, built under Economy" % CountryEconomy.money(float(entry.cost) + float(economy.kinds.radar_site.cost)))
		return out
	if entry.has("range_air_km"):
		if entry.has("stops_cruise"):
			out.append("Chance to shoot down a missile: cruise %d%%, ballistic %d%%" % [roundi(float(entry.stops_cruise) * 100.0),
					roundi(float(entry.get("stops_ballistic", 0.0)) * 100.0)])
		out.append("Fires at aircraft within %s" % compare.call("range_air_km", " km"))
		out.append("Speed %s\nPrice %s and %d goods%s" % [compare.call("speed_kmh", " km/h"), CountryEconomy.money(entry.cost), entry.goods,
				", needs fuel" if entry.has("fuel_km") else ""])
		return out
	out.append("Firepower %s\nAgainst armour %s\nToughness %s" % [compare.call("damage_per_day", ""), compare.call("damage_hard", ""),
			compare.call("defence", "")])
	out.append("Speed %s\nRange %s" % [compare.call("speed_kmh", " km/h"), compare.call("range_km", " km")])
	out.append("Price %s and %d goods%s" % [CountryEconomy.money(entry.cost), entry.goods,
			", needs fuel" if entry.has("fuel_km") else ""])
	return out


## The weapons of a ship; only those it has.
func _ship_lines(entry: Dictionary, compare: Callable) -> PackedStringArray:
	var out := PackedStringArray()
	for each: Array in [["guns", "Guns", ""], ["guns_km", "Guns reach", " km"], ["shore", "Against troops on the coast", ""],
			["torpedo", "Torpedoes", ""], ["torpedo_km", "Torpedoes reach", " km"], ["sea_missile", "Missiles against ships", ""],
			["sea_missile_km", "They fly", " km"], ["depth", "Depth charges", ""], ["sonar_km", "Hears submarines within", " km"],
			["damage_air", "Against aircraft", ""], ["aircraft", "Aircraft units on board", ""], ["strike_km", "Cruise missiles fly", " km"]]:
		if entry.has(each[0]):
			out.append("%s %s" % [each[1], compare.call(each[0], each[2])])
	out.append("Toughness %s\nSpeed %s" % [compare.call("defence", ""), compare.call("speed_kmh", " km/h")])
	out.append("Price %s and %d goods, %s" % [CountryEconomy.money(entry.cost), entry.goods,
			"needs fuel" if entry.has("fuel_km") else "runs for years on its reactor"])
	return out


static func _wrap(label: Label) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)


func _label(text: String, colour := Color.WHITE, size_of_text := 15) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_of_text)
	label.add_theme_color_override("font_color", colour)
	return label
