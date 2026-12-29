## SandboxPanel: the window of sandbox mode, on the left (C). At the top: for
## which country. Under it eight pages: units, money and goods, research, land,
## the world, people, rules, and time. Sandbox does the work.
##
## Some buttons start a tool for the map: click where the units should come, or
## drag to paint land. Esc or a right-click ends it.
class_name SandboxPanel
extends PanelContainer

signal closed
## Something changed that other windows show too.
signal changed
## A few words for the player.
signal said(text: String, tone: String)
signal see_all_toggled(on: bool)
## Let so many days pass at once.
signal jump_wanted(days: int)

const WIDTH := 430.0
const PAGES := ["Units", "Money", "Research", "Land", "World", "People", "Rules", "Time"]
const COUNTS := [1, 4, 10, 40, 100]
## How much land one click claims: name, radius in km (INF: a whole country), hint.
const BRUSHES := [["One hex", 5.0, "Click hexes one by one, or drag over them"], ["Small", 25.0, "Click or drag: a circle of 50 km"],
		["Middle", 70.0, "Click or drag: a circle of 140 km"], ["Large", 180.0, "Click or drag: a circle of 360 km"],
		["Country", INF, "Click a country: all of it. Its army is disbanded."]]

var sandbox: Sandbox
var politics: PoliticalMap
var economy: Economy
var army: Army
## Gives the units the player has selected (set by Main).
var selection: Callable
## What a click on the map does now: "" (nothing special), "units", "building",
## "move" or "paint".
var tool := ""

var _side := OptionButton.new()
var _page_buttons: Array[Button] = []
var _pages: Array[VBoxContainer] = []
var _tool_buttons := {}
var _tool_note := Label.new()
var _count := 1
## How much land one click claims now, in km.
var brush := 5.0
var _brush_buttons: Array[Button] = []
var _line := OptionButton.new()
var _model := OptionButton.new()
var _building := OptionButton.new()
var _goods := OptionButton.new()
var _era := OptionButton.new()
var _tech := OptionButton.new()
var _other := OptionButton.new()
var _other_land := OptionButton.new()
var _relation := HSlider.new()
var _facts := RichTextLabel.new()
var _rule_boxes := {}
var _see_all := TickBox.new()
var _millions := SpinBox.new()
var _kinds := OptionButton.new()  # governments
var _missing := OptionButton.new()  # countries that may be created
var _text_of_rule := Label.new()
var _held_boxes := {}
var _held_sliders := {}
var _selected_note := Label.new()
var _timer := 0.0
var _filling := false


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	visible = false
	custom_minimum_size.x = WIDTH


## Fill in the window (once the game is ready).
func setup() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var title := Label.new()
	title.text = "Sandbox"
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Close (C)", "", func() -> void: closed.emit()))
	var row := _row(column)
	row.add_child(_word("For"))
	_side.add_item("All countries", 0)
	for c in politics.country_list():
		_side.add_icon_item(Flags.of(c), c.name, c.id)
		for list: OptionButton in [_other, _other_land]:
			list.add_icon_item(Flags.of(c), c.name, c.id)
	_side.item_selected.connect(func(_i: int) -> void:
			_fill_models()
			refresh())
	_plain(_side)
	row.add_child(_side)
	var pages := GridContainer.new()
	pages.columns = 4
	column.add_child(pages)
	var group := ButtonGroup.new()
	for i in PAGES.size():
		var button := _button(PAGES[i], "", show_page.bind(i))
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(94, 26)
		pages.add_child(button)
		_page_buttons.append(button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var all := VBoxContainer.new()
	all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(all)
	for i in PAGES.size():
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 7)
		page.visible = false
		all.add_child(page)
		_pages.append(page)
	_tool_note.theme_type_variation = "GoldLabel"
	_tool_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tool_note.custom_minimum_size.x = WIDTH - 40.0
	_tool_note.visible = false
	column.add_child(_tool_note)
	_units_page(_pages[0])
	_money_page(_pages[1])
	_research_page(_pages[2])
	_land_page(_pages[3])
	_world_page(_pages[4])
	_people_page(_pages[5])
	_rules_page(_pages[6])
	_time_page(_pages[7])
	pick_side(army.player)
	show_page(0)


# ---------------------------------------------------------------- building blocks

func _button(text: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = "SmallButton"
	button.pressed.connect(action)
	return button


## A button that does something at once and says so.
func _do(on: Container, text: String, hint: String, action: Callable) -> Button:
	var button := _button(text, hint, func() -> void:
			var answer: Variant = action.call()
			if answer is String and answer != "":
				said.emit(answer, "good")
			changed.emit()
			refresh())
	on.add_child(button)
	return button


## A button that starts a tool for the map.
func _tool_button(on: Container, text: String, hint: String, which: String) -> void:
	var button := _button(text, hint, func() -> void: set_tool("" if tool == which else which))
	button.toggle_mode = true
	on.add_child(button)
	_tool_buttons[which] = button


func _row(on: Container) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	on.add_child(row)
	return row


func _word(text: String, wide := 62.0) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = wide
	label.add_theme_font_size_override("font_size", 14)
	return label


func _heading(on: Container, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "GoldLabel"
	on.add_child(label)


func _hint(on: Container, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "DimLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH - 50.0
	on.add_child(label)


func _plain(list: OptionButton) -> void:
	list.focus_mode = Control.FOCUS_NONE
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.clip_text = true
	list.fit_to_longest_item = false
	list.add_theme_font_size_override("font_size", 14)
	list.add_theme_constant_override("icon_max_width", 24)
	list.get_popup().add_theme_constant_override("icon_max_width", 24)
	list.get_popup().max_size.y = 560


# ---------------------------------------------------------------- the pages

func show_page(i: int) -> void:
	for k in _pages.size():
		_pages[k].visible = k == i
		_page_buttons[k].set_pressed_no_signal(k == i)
	set_tool("")
	refresh()


## The country the window works on (0: all).
func side() -> int:
	return _side.get_selected_id()


func pick_side(id: int) -> void:
	_side.select(_side.get_item_index(id))
	_fill_models()
	for list: OptionButton in [_other, _other_land]:
		if list.get_selected_id() == id:
			list.select((list.selected + 1) % list.item_count)
	refresh()


func _of() -> String:
	return "all countries" if side() == 0 else politics.countries[side()].name


func _units_page(page: Container) -> void:
	_heading(page, "New units")
	var row := _row(page)
	for line: String in ForcesBar.LINES:
		_line.add_item(ForcesBar.LINES[line])
		_line.set_item_metadata(_line.item_count - 1, line)
	_line.add_item("Forts and balloons")
	_line.set_item_metadata(_line.item_count - 1, "")
	_line.item_selected.connect(func(_i: int) -> void: _fill_models())
	_plain(_line)
	_line.custom_minimum_size.x = 130.0
	_line.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(_line)
	_plain(_model)
	row.add_child(_model)
	row = _row(page)
	row.add_child(_word("How many"))
	var group := ButtonGroup.new()
	for n: int in COUNTS:
		var button := _button(str(n), "", func() -> void: _count = n)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = n == 1
		row.add_child(button)
	_tool_button(row, "Place on the map", "Then click where they should come, as often as you like", "units")
	_heading(page, "A finished building")
	row = _row(page)
	for kind: String in economy.kinds:
		_building.add_item(economy.kinds[kind].name)
		_building.set_item_metadata(_building.item_count - 1, kind)
	_plain(_building)
	row.add_child(_building)
	_tool_button(row, "Place on the map", "It comes to the nearest hex of the country where it can stand", "building")
	_heading(page, "The units you have selected")
	_selected_note.theme_type_variation = "DimLabel"
	page.add_child(_selected_note)
	row = _row(page)
	_do(row, "Heal", "Back to full strength", func() -> void: sandbox.heal(_selected()))
	_do(row, "Refill", "All ammunition and fuel", func() -> void: sandbox.refill(_selected()))
	_do(row, "Hurt", "Down to 30% strength", func() -> void: sandbox.set_strength(_selected(), 30.0))
	_tool_button(row, "Move", "Then click where they should be, at once", "move")
	_do(row, "Remove", "Take them off the map", func() -> void: sandbox.remove(_selected()))
	_hint(page, "Works on the units of any country: click one on the map, or Shift+click several.")


func _money_page(page: Container) -> void:
	_facts.bbcode_enabled = true
	_facts.fit_content = true
	_facts.scroll_active = false
	_facts.add_theme_font_size_override("normal_font_size", 14)
	page.add_child(_facts)
	_heading(page, "Money")
	var row := _row(page)
	for amount: float in [1000.0, 10000.0, 100000.0]:
		_do(row, "+ " + CountryEconomy.money(amount), "", func() -> String:
				sandbox.add_money(side(), amount)
				return "%s for %s." % [CountryEconomy.money(amount), _of()])
	_do(row, "Empty the treasury", "", func() -> void: sandbox.set_money(side(), 0.0))
	_heading(page, "Goods")
	row = _row(page)
	_goods.add_item("All goods")
	_goods.set_item_metadata(0, "")
	for commodity: String in economy.commodities:
		_goods.add_item(economy.names[commodity])
		_goods.set_item_metadata(_goods.item_count - 1, commodity)
	_plain(_goods)
	row.add_child(_goods)
	for amount: float in [1000.0, 10000.0]:
		_do(row, "+ %s" % UnitCard.grouped(amount), "", func() -> void:
				sandbox.add_goods(side(), _goods.get_selected_metadata(), amount))
	_do(row, "None", "Empty the stores", func() -> void: sandbox.set_goods(side(), _goods.get_selected_metadata(), 0.0))
	_heading(page, "Under construction and in training")
	_do(page, "Finish everything now", "Buildings, units in training, new weapons, railways and roads", func() -> String:
			sandbox.finish_all(side())
			return "Everything is finished for %s." % _of())


func _research_page(page: Container) -> void:
	var research := economy.research
	_heading(page, "Everything up to an age")
	var row := _row(page)
	for i in (research.data.eras as Array).size():
		_era.add_item("%s: %s" % [research.data.eras[i].years, research.data.eras[i].name], i + 1)
	_plain(_era)
	row.add_child(_era)
	_do(row, "Learn", "", func() -> String:
			return "%d technologies for %s." % [sandbox.learn_era(side(), _era.get_selected_id()), _of()])
	_heading(page, "One technology, with all it needs")
	row = _row(page)
	var names := {}
	for id: String in research.techs:
		if not research.is_soon(id):
			names[research.techs[id].name] = id
	var sorted := names.keys()
	sorted.sort()
	for title: String in sorted:
		_tech.add_item(title)
		_tech.set_item_metadata(_tech.item_count - 1, names[title])
	_plain(_tech)
	row.add_child(_tech)
	_do(row, "Learn", "", func() -> String:
			sandbox.learn(side(), _tech.get_selected_metadata())
			return "%s know %s now." % [_of().capitalize() if side() == 0 else "The people of " + _of(), _tech.text])
	_heading(page, "Weapons")
	_do(page, "Newest weapons for all its units", "Every unit becomes the newest model the country knows", func() -> String:
			return "%d units have new weapons." % sandbox.modernise(side()))


func _land_page(page: Container) -> void:
	_heading(page, "Claim land by clicking on the map")
	var row := _row(page)
	for each: Array in BRUSHES:
		var button := _button(each[0], each[2], func() -> void:
				var again: bool = tool == "paint" and brush == each[1]
				brush = each[1]
				set_tool("" if again else "paint"))
		button.toggle_mode = true
		row.add_child(button)
		_brush_buttons.append(button)
	_hint(page, "Press one, then click on the map. The land, its towns and its buildings go to the country at the top of this window. The units on it stay.")
	_heading(page, "A whole country")
	row = _row(page)
	row.add_child(_word("Gets all of", 76.0))
	_plain(_other_land)
	row.add_child(_other_land)
	_do(row, "Take over", "That country surrenders to the one at the top", func() -> String:
			if not _pair_is_fine(_other_land):
				return ""
			sandbox.give_country(_other_land.get_selected_id(), side())
			return "")


func _world_page(page: Container) -> void:
	var row := _row(page)
	row.add_child(_word("And", 46.0))
	_other.item_selected.connect(func(_i: int) -> void: refresh())
	_plain(_other)
	row.add_child(_other)
	row = _row(page)
	_do(row, "War", "These two are at war", func() -> void:
			if _pair_is_fine(_other):
				sandbox.war(side(), _other.get_selected_id()))
	_do(row, "Peace", "These two make peace", func() -> void:
			if _pair_is_fine(_other):
				sandbox.peace(side(), _other.get_selected_id()))
	_do(row, "Peace with everybody", "An end to all its wars (all countries: all wars in the world)", func() -> void:
			sandbox.peace_with_all(side()))
	_heading(page, "What they think of each other")
	_relation.min_value = -100.0
	_relation.max_value = 100.0
	_relation.step = 5.0
	_relation.focus_mode = Control.FOCUS_NONE
	_relation.value_changed.connect(func(value: float) -> void:
			if not _filling and _pair_is_fine(_other):
				sandbox.set_relations(side(), _other.get_selected_id(), value)
				changed.emit())
	page.add_child(_relation)
	_hint(page, "Left: they hate each other. Right: good friends. Below −45 a stronger neighbour may attack.")
	_heading(page, "How the country at the top is ruled")
	row = _row(page)
	var kinds: Dictionary = sandbox.governments().data.governments
	for id: String in kinds:
		_kinds.add_item(kinds[id].name)
		_kinds.set_item_metadata(-1, id)
	_plain(_kinds)
	row.add_child(_kinds)
	_do(row, "Change", "It has this government at once, without a reform", func() -> void:
			sandbox.set_government(side(), _kinds.get_selected_metadata())
			changed.emit())
	_do(row, "New leader", "Somebody else leads it, picked by chance", func() -> void:
			sandbox.replace_leader(side())
			changed.emit())
	_text_of_rule.add_theme_color_override("font_color", Color(0.663, 0.678, 0.576))
	_text_of_rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_of_rule.custom_minimum_size.x = WIDTH - 40.0
	page.add_child(_text_of_rule)
	_heading(page, "How often things happen by themselves")
	page.add_child(Chances.rows(sandbox.chances()))
	_heading(page, "Countries that do not exist")
	row = _row(page)
	_plain(_missing)
	row.add_child(_missing)
	_do(row, "Create", "It gets its real land, as far as the country that holds its capital has it", func() -> void:
			if _missing.selected >= 0:
				var failed := sandbox.create_country(_missing.get_selected_id())
				if failed != "":
					said.emit(failed, "warn")
				changed.emit())
	fill_missing()


func fill_missing() -> void:
	_missing.clear()
	for c in sandbox.missing_countries():
		_missing.add_icon_item(Flags.of(c), c.name, c.id)


## A country is born: it can be picked in the lists.
func country_born(id: int) -> void:
	if _pages.is_empty():
		return  # the window has never been opened
	var c := politics.countries[id]
	for list: OptionButton in [_side, _other, _other_land]:
		if list.get_item_index(id) < 0:
			list.add_icon_item(Flags.of(c), c.name, id)
	fill_missing()


func _people_page(page: Container) -> void:
	_heading(page, "People")
	var row := _row(page)
	_millions.min_value = 0.1
	_millions.max_value = 2000.0
	_millions.step = 0.1
	_millions.suffix = "million"
	_millions.custom_minimum_size.x = 150.0
	row.add_child(_millions)
	_do(row, "Set", "Every town and village grows or shrinks alike", func() -> void:
			sandbox.set_population(side(), _millions.value))
	_heading(page, "Held where you put them")
	for entry: Array in [["approval", "Approval", 0.0, 100.0, 1.0], ["stability", "Stability", 0.0, 100.0, 1.0], ["unemployment", "Unemployment", 0.0, 50.0, 0.5],
			["gdp_times", "GDP, times", 0.1, 10.0, 0.1]]:
		var what: String = entry[0]
		row = _row(page)
		var box := TickBox.new()
		box.text = entry[1]
		box.custom_minimum_size.x = 134.0
		row.add_child(box)
		var slider := HSlider.new()
		slider.min_value = entry[2]
		slider.max_value = entry[3]
		slider.step = entry[4]
		slider.value = 1.0 if what == "gdp_times" else 5.0
		slider.focus_mode = Control.FOCUS_NONE
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(slider)
		var value_text := _word("", 48.0)
		row.add_child(value_text)
		var put := func() -> void:
			value_text.text = ("%.1f×" if what == "gdp_times" else "%d%%") % slider.value
			if _filling:
				return
			if box.button_pressed:
				sandbox.hold(side(), what, slider.value / (100.0 if what == "unemployment" else 1.0))
			else:
				sandbox.release(side(), what)
			changed.emit()
		put.call_deferred()
		box.toggled.connect(func(_on: bool) -> void: put.call())
		slider.value_changed.connect(func(_value: float) -> void:
				if not _filling:
					box.set_pressed_no_signal(true)
				put.call())
		_held_boxes[what] = box
		_held_sliders[what] = slider
	_hint(page, "Ticked: the number stays there, whatever happens. Without the tick the game works it out again.")


func _rules_page(page: Container) -> void:
	_heading(page, "For the country at the top")
	for rule: Array in Cheats.RULES:
		var box := TickBox.new()
		box.text = rule[1]
		box.tooltip_text = rule[2]
		box.toggled.connect(func(on: bool) -> void:
				sandbox.set_rule(rule[0], side(), on)
				changed.emit())
		page.add_child(box)
		_rule_boxes[rule[0]] = box
	_heading(page, "For you")
	_see_all.text = "See everything"
	_see_all.tooltip_text = "Every unit in the world, and no fog"
	_see_all.toggled.connect(func(on: bool) -> void:
			sandbox.set_see_all(on)
			see_all_toggled.emit(on))
	page.add_child(_see_all)


func _time_page(page: Container) -> void:
	_heading(page, "Jump ahead")
	var rows := GridContainer.new()
	rows.columns = 3
	page.add_child(rows)
	for pair: Array in [["1 day", 1], ["1 week", 7], ["1 month", 30], ["3 months", 91], ["1 year", 365], ["5 years", 1826]]:
		var button := _button(pair[0], "", func() -> void: jump_wanted.emit(pair[1]))
		button.custom_minimum_size.x = 120.0
		rows.add_child(button)
	_hint(page, "The game works as fast as your computer can, and shows how far it is. You can stop it at any moment. Everything happens as it would have: battles, buildings, research.")


# ---------------------------------------------------------------- what it shows

func _fill_models() -> void:
	var line: String = _line.get_selected_metadata()
	var kinds := army.types.kinds
	var list := kinds.keys().filter(func(kind: String) -> bool:
			return kinds[kind].get("line", "") == line if line != "" else not kinds[kind].get("mobile", false))
	list.sort_custom(func(a: String, b: String) -> bool: return int(kinds[a].get("era", 0)) < int(kinds[b].get("era", 0)))
	_model.clear()
	var bloc: String = politics.countries[maxi(side(), 1)].bloc
	for kind: String in list:
		var gear := army.types.equipment(kind, bloc)
		_model.add_item("%s (%s)" % [kinds[kind].name, gear.name] if not gear.is_empty() else String(kinds[kind].name))
		_model.set_item_metadata(_model.item_count - 1, kind)
	# The newest this country can make.
	var newest := economy.production.newest(side(), line) if side() > 0 and line != "" else ""
	if newest in list:
		_model.select(list.find(newest))


func _selected() -> Array[Unit]:
	var out: Array[Unit] = []
	out.assign(selection.call())
	return out


func _pair_is_fine(list: OptionButton) -> bool:
	if side() == 0 or side() == list.get_selected_id():
		said.emit("Pick two different countries: one at the top of the window, one here.", "warn")
		return false
	return true


func _process(delta: float) -> void:
	_timer -= delta
	if visible and _timer <= 0.0 and not _pages.is_empty():
		refresh()


func refresh() -> void:
	if not visible or _pages.is_empty():
		return
	_timer = 0.5
	_filling = true
	var ids := sandbox.countries(side())
	if ids.is_empty():
		ids = [army.player] as Array[int]
	var one := ids[0] if side() != 0 else army.player
	var e := economy.of(one)
	for rule: String in _rule_boxes:
		(_rule_boxes[rule] as TickBox).set_pressed_no_signal(ids.all(func(id: int) -> bool: return sandbox.cheats.has(rule, id)))
	_see_all.set_pressed_no_signal(sandbox.cheats.see_all)
	var number := _selected().size()
	_selected_note.text = "%d selected" % number if number > 0 else "None selected"
	for what: String in _held_boxes:
		var held := ids.all(func(id: int) -> bool: return sandbox.cheats.is_held(id, what))
		(_held_boxes[what] as TickBox).set_pressed_no_signal(held)
		var now: float = {"approval": e.approval, "stability": politics.countries[one].stability, "unemployment": e.unemployment, "gdp_times": 1.0}[what]
		_held_sliders[what].value = sandbox.cheats.hold_or(one, what, now) * (100.0 if what == "unemployment" else 1.0)
	if not _millions.get_line_edit().has_focus():
		_millions.value = economy.people.total(one)
	_text_of_rule.text = "%s: %s under %s." % [politics.countries[one].name, sandbox.governments().kind(one).name, politics.countries[one].leader.name]
	if side() > 0:
		_relation.value = _sandbox_relations()
	_facts.text = "%s: treasury [b]%s[/b], %s a day, GDP %s a day" % [politics.countries[one].name,
			CountryEconomy.money(e.treasury), CountryEconomy.money(e.net), CountryEconomy.money(e.gdp)]
	_filling = false


func _sandbox_relations() -> float:
	return 0.0 if side() == _other.get_selected_id() else sandbox.relations(side(), _other.get_selected_id())


# ---------------------------------------------------------------- tools for the map

func set_tool(which: String) -> void:
	tool = which
	for each: String in _tool_buttons:
		(_tool_buttons[each] as Button).set_pressed_no_signal(each == which)
	for i in _brush_buttons.size():
		_brush_buttons[i].set_pressed_no_signal(which == "paint" and brush == BRUSHES[i][1])
	_tool_note.visible = which != ""
	_tool_note.text = {"units": "Click on the map: the units come there. Right-click or Esc: stop.",
			"building": "Click on the map, on land of the country. Right-click or Esc: stop.",
			"move": "Click on the map: the selected units are there at once.",
			"paint": "Click a country on the map: all of it is claimed. Right-click or Esc: stop." if brush == INF \
					else "Click on the map, or drag. Right-click or Esc: stop."}.get(which, "")


## Does dragging with the left button use the tool?
func paints() -> bool:
	return visible and tool == "paint" and brush != INF


## A click (or a drag, for painting) on the map while a tool is on.
func use(at: Vector2) -> void:
	if tool in ["units", "building", "paint"] and side() == 0:
		said.emit("Pick one country at the top of the sandbox window first.", "warn")
		return
	match tool:
		"units":
			var made := sandbox.place_units(side(), _model.get_selected_metadata(), at, _count)
			if made.is_empty():
				said.emit("There is no land near there.", "warn")
		"building":
			if sandbox.place_building(side(), _building.get_selected_metadata(), at) == null:
				said.emit("%s has no room for that." % _of(), "warn")
		"move":
			var units := _selected()
			if units.is_empty():
				said.emit("Select the units first, then press Move.", "warn")
			else:
				sandbox.move(units, at)
			set_tool("")
		"paint":
			if brush != INF:
				sandbox.paint(side(), at, brush)
				changed.emit()
				return
			var there := politics.country_at(HexGrid.hex_at(at.x, at.y))
			if there == null or there.id == side():
				said.emit("Click on another country.", "warn")
			elif there.id == army.player:
				said.emit("That is your own country: the game would be over.", "warn")
			else:
				sandbox.give_country(there.id, side())
	changed.emit()
