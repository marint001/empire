## StartScreen: choose when to begin and the country to lead, before the clock
## starts.
##
## Above the list are the dates: each decade from 1900, and moments in history
## such as 1914 (see Starts). The cards show the countries as they are then.
## A column on the left lists every country on a card: its capital, people,
## towns, army, natural resources, neighbours and equipment. The map
## stays visible on the right in the political view. Clicking a card (or a
## country on the map) picks it and moves the camera there; "Begin" starts
## the game.
class_name StartScreen
extends PanelContainer

## The player chose this country and this date (an id from data/starts.json) and
## pressed Begin.
signal chosen(country_id: int, start_id: String)
## A card was picked: Main moves the camera to the country.
signal picked(country_id: int)
## A ready-made situation (see Situations).
signal test_chosen(id: String)
## Play on another map (an id from data/maps.json).
signal map_chosen(id: String)
## On the Earth another date means other countries: Main sets the map up again.
signal date_wanted(id: String)
## The buttons above the list of countries.
signal continue_requested(header: Dictionary)
signal load_requested
signal settings_requested
signal quit_requested

const DIM := Color(0.56, 0.64, 0.68)

var politics: PoliticalMap
var army: Army
var economy: Economy
var world: WorldMap
## The newest saved game that can be loaded ({} if there is none).
var newest := {}
## The country picked so far.
var pick := 0
## The date picked so far.
var start_id := "1900"

var _cards := {}
var _texts := {}  # country id -> the text on its card
var _dates := {}  # start id -> its button
var _intro := Label.new()
var _resources := {}
# Resource bit -> average number of hexes with it per country.
var _average := {}
var _begin: Button
## Start the new game in sandbox mode?
var sandbox := TickBox.new()
var _new_page := VBoxContainer.new()
var _test_page := VBoxContainer.new()
var _tests := {}  # situation id -> its button
# On the Earth: a list instead of cards.
var _nations: NationList


func _ready() -> void:
	theme_type_variation = "WindowPanel"


## Fill in the cards (call once the map, countries, army and economy exist).
func setup() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	add_child(column)
	var title := Label.new()
	title.text = "EMPIRE"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1, 0.77, 0.3))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	top.add_child(title)
	var buttons := _menu_buttons()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(buttons)
	column.add_child(top)
	var kinds := HBoxContainer.new()
	column.add_child(kinds)
	var group := ButtonGroup.new()
	for pair: Array in [["New game", _new_page, "Choose a date and a country"],
			["Quick test", _test_page, "Ready-made situations: a border war, an air war, a late game with 4,000 units..."]]:
		var button := _menu_button(pair[0], func() -> void:
				_new_page.visible = pair[1] == _new_page
				_test_page.visible = pair[1] == _test_page)
		button.tooltip_text = pair[2]
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = pair[1] == _new_page
		kinds.add_child(button)
	for page: VBoxContainer in [_new_page, _test_page]:
		page.add_theme_constant_override("separation", 7)
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(page)
	_test_page.visible = false
	_fill_test_page()
	column = _new_page
	column.add_child(_map_buttons())
	column.add_child(_label("When does it begin?", 15, Color(1, 0.77, 0.3)))
	for event: bool in [false, true]:
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 4 if event else 0)
		row.add_theme_constant_override("v_separation", 4)
		for start: Dictionary in Starts.data().starts:
			if start.get("event", false) == event:
				row.add_child(_date_button(start))
		column.add_child(row)
	_intro.add_theme_font_size_override("font_size", 14)
	_intro.add_theme_color_override("font_color", Color(0.85, 0.89, 0.9))
	_intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro.custom_minimum_size = Vector2(500, 42)
	column.add_child(_intro)
	if MapPlan.is_earth():
		_nations = NationList.new()
		_nations.setup(politics)
		_nations.picked.connect(choose)
		column.add_child(_nations)
	else:
		_add_cards(column)
	sandbox.text = "Sandbox mode: units, money, land and rules as you like"
	sandbox.add_theme_font_size_override("font_size", 13)
	sandbox.tooltip_text = "You can also switch it on later, in the menu"
	sandbox.focus_mode = Control.FOCUS_NONE
	column.add_child(sandbox)
	_begin = Button.new()
	_begin.theme_type_variation = "MainButton"
	_begin.custom_minimum_size = Vector2(0, 46)
	_begin.add_theme_font_size_override("font_size", 19)
	_begin.focus_mode = Control.FOCUS_NONE
	_begin.pressed.connect(func() -> void: chosen.emit(pick, start_id))
	column.add_child(_begin)
	if _nations == null:
		column.add_child(_label("You can also click a country on the map.", 13, DIM))
	choose(pick if pick > 0 else 1 if _nations == null else _nations.in_order()[0].id)
	_show_date(start_id)


## Which map: those in data/maps.json that are not only for trying things out.
func _map_buttons() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_label("Where?  ", 15, Color(1, 0.77, 0.3)))
	for plan: Dictionary in MapPlan.list():
		if plan.get("test", false) and plan.id != MapPlan.current.id:
			continue
		var button := _choice_button(plan.name)
		button.tooltip_text = plan.text
		button.custom_minimum_size = Vector2(150, 30)
		button.button_pressed = plan.id == MapPlan.current.id
		button.pressed.connect(func() -> void:
				button.set_pressed_no_signal(plan.id == MapPlan.current.id)
				if plan.id != MapPlan.current.id:
					map_chosen.emit(plan.id))
		row.add_child(button)
	return row


## One card for each country, with its army and resources.
func _add_cards(column: Control) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	_resources = _resources_by_country()
	# The average holding of each resource, to call a country rich or poor in it.
	for bit: int in [1, 2, 4, 16]:
		var total := 0
		for c in politics.country_list():
			total += _resources.get(c.id, {}).get(bit, 0)
		_average[bit] = float(total) / politics.country_list().size()
	for c in politics.country_list():
		var card := _card(c)
		cards.add_child(card)
		_cards[c.id] = card


## The ready-made situations: one button each.
func _fill_test_page() -> void:
	_test_page.add_child(_label("Straight into the action. The sandbox window (C) is there too.", 14, DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_test_page.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for situation: Dictionary in Situations.list():
		_tests[situation.id] = _test_card(list, situation.name, situation.text, "Start",
				func() -> void: test_chosen.emit(situation.id))
	for plan: Dictionary in MapPlan.list():
		if plan.get("test", false) and plan.id != MapPlan.current.id:
			_test_card(list, "Map: " + String(plan.name), plan.text, "Open", func() -> void: map_chosen.emit(plan.id))


func _test_card(list: Control, title: String, about: String, button: String, action: Callable) -> Button:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	words.add_child(_label(title, 16, Color.WHITE))
	var text := _label(about, 13, DIM)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 380.0
	words.add_child(text)
	var start := _menu_button(button, action)
	start.size_flags_horizontal = Control.SIZE_SHRINK_END
	start.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	start.custom_minimum_size.x = 84.0
	row.add_child(start)
	return start


func _label(text: String, size_of_text: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_of_text)
	label.add_theme_color_override("font_color", colour)
	return label


## A decade: just the year. A moment in history: the year and its name.
func _date_button(start: Dictionary) -> Button:
	var button := _choice_button("%d %s" % [start.date[0], start.name] if start.get("event", false) else str(int(start.date[0])))
	button.tooltip_text = start.name
	button.custom_minimum_size = Vector2(0 if start.get("event", false) else 40, 26)
	button.pressed.connect(choose_date.bind(String(start.id)))
	_dates[start.id] = button
	return button


## A small button that stays down, golden, while it is the choice.
func _choice_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	var picked_box := StyleBoxFlat.new()
	picked_box.bg_color = Color(1, 0.77, 0.3, 0.25)
	picked_box.border_color = Color(1, 0.77, 0.3)
	picked_box.set_border_width_all(1)
	picked_box.set_corner_radius_all(3)
	picked_box.set_content_margin_all(3)
	for state in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, picked_box)
	var plain := picked_box.duplicate() as StyleBoxFlat
	plain.bg_color = Color(0.13, 0.16, 0.18)
	plain.border_color = Color(0.25, 0.3, 0.33)
	button.add_theme_stylebox_override("normal", plain)
	return button


## Pick a date: the cards show the countries as they are then.
func choose_date(id: String) -> void:
	if MapPlan.is_earth() and id != start_id:
		_show_date(id)
		date_wanted.emit(id)
	elif not Starts.find(id).is_empty():
		_show_date(id)


func _show_date(id: String) -> void:
	var start := Starts.find(id)
	start_id = id
	for each: String in _dates:
		(_dates[each] as Button).set_pressed_no_signal(each == id)
	_intro.text = "%s: %s. %s" % [date_text(start), start.name, Starts.text_of(start)]
	if _nations != null:
		return
	for c in politics.country_list():
		(_texts[c.id] as RichTextLabel).text = _describe(c, _resources.get(c.id, {}))


static func date_text(start: Dictionary) -> String:
	return "%d %s %d" % [start.date[2], ["January", "February", "March", "April", "May", "June", "July", "August",
			"September", "October", "November", "December"][int(start.date[1]) - 1], start.date[0]]


## Continue, load, settings and quit.
func _menu_buttons() -> Control:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	if not newest.is_empty():
		var go_on := _menu_button("Continue: %s, %s" % [newest.country_name, newest.date],
				func() -> void: continue_requested.emit(newest))
		go_on.custom_minimum_size = Vector2(0, 46)
		rows.add_child(go_on)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	rows.add_child(row)
	row.add_child(_menu_button("Load game", func() -> void: load_requested.emit()))
	row.add_child(_menu_button("Settings", func() -> void: settings_requested.emit()))
	row.add_child(_menu_button("Quit", func() -> void: quit_requested.emit()))
	return rows


func _menu_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 38)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 17)
	button.pressed.connect(action)
	return button


## Pick a country (a card or the map was clicked).
func choose(country_id: int) -> void:
	if country_id <= 0 or country_id >= politics.countries.size() or politics.countries[country_id] == null:
		return
	pick = country_id
	if _nations != null:
		_nations.choose(country_id)
	for id: int in _cards:
		var card: Button = _cards[id]
		card.set_pressed_no_signal(id == country_id)
	_begin.text = "Begin as %s" % politics.countries[country_id].name
	picked.emit(country_id)


func _card(c: Country) -> Button:
	# A toggle button (so it highlights when picked) with rich text on it.
	var card := Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(0, 190)
	card.pressed.connect(choose.bind(c.id))
	var picked_box := StyleBoxFlat.new()
	picked_box.bg_color = Color(c.colour, 0.22)
	picked_box.border_color = c.colour.lightened(0.2)
	picked_box.set_border_width_all(2)
	picked_box.set_corner_radius_all(5)
	card.add_theme_stylebox_override("pressed", picked_box)
	card.add_theme_stylebox_override("hover_pressed", picked_box)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.11, 0.13, 0.14)
	normal.border_color = Color(c.colour, 0.6)
	normal.border_width_left = 5
	normal.set_corner_radius_all(5)
	card.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.15, 0.18, 0.19)
	card.add_theme_stylebox_override("hover", hover)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.scroll_active = false
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text.offset_left = 14
	text.offset_top = 8
	text.offset_right = -8
	text.add_theme_font_size_override("normal_font_size", 14)
	text.add_theme_font_size_override("bold_font_size", 19)
	_texts[c.id] = text
	card.add_child(text)
	var flag := TextureRect.new()
	flag.texture = Flags.of(c)
	flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 10)
	card.add_child(flag)
	return card


func _describe(c: Country, resources: Dictionary) -> String:
	var e := economy.of(c.id)
	var capital := politics.capital_of(c.id)
	var towns := PackedStringArray()
	for city in c.cities:
		if not city.is_capital:
			towns.append(city.name)
	var start := Starts.find(start_id)
	var units := Starts.army_at(start, c.id, army, economy, politics)
	var growth := Starts.growth_at(start)
	var in_cities := 0.0
	for city in c.cities:
		in_cities += city.population
	var people := (e.population - in_cities) * growth[0] + in_cities * growth[1]
	var forces := PackedStringArray()
	for line: String in ["infantry", "cavalry", "tank", "artillery", "recon", "fighter", "bomber", "airdef", "fort", "balloon"]:
		if units.has(line):
			forces.append("%d %s" % [units[line][1], _plural(line, units[line][1])])
	var rich := PackedStringArray()
	for bit: int in [WorldMap.Deposit.COAL, WorldMap.Deposit.ORE, WorldMap.Deposit.OIL, WorldMap.Deposit.RUBBER]:
		var n: int = resources.get(bit, 0)
		if n > 0:
			rich.append("%s %s" % [String(WorldMap.DEPOSIT_NAMES[bit]).to_lower(), _amount(n, bit)])
	var near := PackedStringArray()
	for id: int in politics.neighbours[c.id]:
		near.append(politics.countries[id].name)
	var rifle: String = army.types.equipment(units.infantry[0], c.bloc).get("name", "")
	return "\n".join([
		"[b][color=#%s]%s[/color][/b]%s" % [c.colour.lightened(0.35).to_html(false), c.name,
				"   [color=#8fa3ad]island nation[/color]" if c.island else ""],
		"Capital [b]%s[/b] · %.1f million people · towns: %s" % [capital.name if capital else "—", people,
				", ".join(towns) if not towns.is_empty() else "none"],
		"Army: %s · %s" % [", ".join(forces), rifle],
		"Resources: %s" % (", ".join(rich) if not rich.is_empty() else "few"),
		"Borders: %s" % (", ".join(near) if not near.is_empty() else "the sea only"),
		_history(c, start),
	])


## How far a country is compared with the world, and why.
func _history(c: Country, start: Dictionary) -> String:
	var parts := PackedStringArray()
	var ahead := Starts.years_ahead(start, c)
	if absf(ahead) >= 0.05:
		var wars := PackedStringArray()
		for war: Dictionary in Starts.wars_before(start, c):
			wars.append(war.name)
		parts.append("[color=#%s]%.1f years %s[/color] (%s)" % ["7ddc6b" if ahead > 0.0 else "ff7a6b", absf(ahead),
				"ahead" if ahead > 0.0 else "behind", ", ".join(wars) if not wars.is_empty() else "a long peace"])
	var first := PackedStringArray()
	for id in Starts.breakthroughs(start, economy.research, c):
		first.append(String(economy.research.techs[id].name).to_lower())
	if not first.is_empty():
		parts.append("[color=#ffc44d]has %s before the others[/color]" % ", ".join(first))
	return "Technology: %s" % (" · ".join(parts) if not parts.is_empty() else "as far as the world")


## How many hexes of each resource each country holds: id -> {bit: count}.
func _resources_by_country() -> Dictionary:
	var out := {}
	for h in HexGrid.COUNT:
		var side: int = politics.owner[h]
		if side <= 0:
			continue
		var bits: int = world.hex_deposits[h]
		if bits == 0:
			continue
		if not out.has(side):
			out[side] = {}
		var mine: Dictionary = out[side]
		for bit: int in [1, 2, 4, 16]:
			if bits & bit:
				mine[bit] = mine.get(bit, 0) + 1
	return out


## Compared with the other countries: rich, some or little.
func _amount(hexes: int, bit: int) -> String:
	var share := hexes / maxf(1.0, _average[bit])
	return "(rich)" if share > 1.4 else ("(some)" if share > 0.6 else "(little)")


func _plural(kind: String, n: int) -> String:
	var names := {"infantry": ["infantry", "infantry"], "artillery": ["artillery", "artillery"],
			"cavalry": ["cavalry", "cavalry"] if Starts.find(start_id).date[0] < 1916 else ["scouts", "scouts"],
			"tank": ["tanks", "tanks"], "recon": ["scout aircraft", "scout aircraft"],
			"airdef": ["air-defence site", "air-defence sites"],
			"fort": ["fort", "forts"], "balloon": ["balloon post", "balloon posts"]}
	var pair: Array = names.get(kind, [kind, kind + "s"])
	return pair[0] if n == 1 else pair[1]
