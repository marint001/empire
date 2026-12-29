## StartScreen: where, when, who and how: everything is chosen here first, and
## only "Begin" (or a quick test) makes the map and sets up the game.
##
## Left: the maps, the dates (each decade from 1900, and moments in history such
## as 1914, see Starts) and the countries of that date. Right: a map of them (an
## Atlas, which is read from ready-made data and there at once), and below it how
## often things happen by themselves (see Chances) and sandbox mode.
class_name StartScreen
extends PanelContainer

## Begin was pressed: { "map", "start", "player" (a number), "code", "sandbox", "chances" }.
signal chosen(what: Dictionary)
## A ready-made situation (see Situations), or a map to try things out on.
signal test_chosen(id: String)
signal map_test_chosen(map: String)
## The buttons above the list of countries.
signal continue_requested(header: Dictionary)
signal load_requested
signal settings_requested
signal quit_requested

const DIM := Color(0.663, 0.678, 0.576)
const GOLD := Color(1, 0.77, 0.3)
const LEFT_WIDTH := 560.0

## What was chosen last time, for the next time the screen opens.
static var last := {}

## The newest saved game that can be loaded ({} if there is none).
var newest := {}
## The country picked so far (its number at that date), and the map and date.
var pick := 0
var map_id := MapPlan.USUAL
var start_id := "1900"
## How often things happen: see Chances.
var chances := Chances.usual()
var atlas: Atlas
## How long the last change of map or date took (ms), for the tests.
var took := 0.0

var _maps := {}  # map id -> its button
var _dates := {}  # start id -> its button
var _intro := Label.new()
var _summary := Label.new()
var _begin: Button
## Start the new game in sandbox mode?
var sandbox := TickBox.new()
var _new_page := VBoxContainer.new()
var _test_page := VBoxContainer.new()
var _tests := {}  # situation id -> its button
var _nations := NationList.new()
var _view := AtlasView.new()


func _ready() -> void:
	theme_type_variation = "WindowPanel"


## Fill in the screen (call once).
func setup() -> void:
	map_id = last.get("map", MapPlan.current.id)
	if MapPlan.find(map_id).get("test", false):
		map_id = MapPlan.USUAL
	start_id = last.get("start", start_id)
	chances.merge(last.get("chances", {}), true)
	sandbox.button_pressed = last.get("sandbox", false)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 12)
	add_child(both)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = LEFT_WIDTH
	column.add_theme_constant_override("separation", 7)
	both.add_child(column)
	both.add_child(_right_side())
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
	column.add_child(_label("When does it begin?", 15, GOLD))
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
	column.add_child(_label("Who do you lead?", 15, GOLD))
	_nations.picked.connect(choose)
	column.add_child(_nations)
	_open(int(last.get("code", 0)))


## The map of the choice, and under it how it is played.
func _right_side() -> Control:
	var out := VBoxContainer.new()
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.add_theme_constant_override("separation", 10)
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.picked.connect(choose.bind(false))
	out.add_child(_view)
	var below := HBoxContainer.new()
	below.add_theme_constant_override("separation", 24)
	out.add_child(below)
	var often := VBoxContainer.new()
	often.add_theme_constant_override("separation", 4)
	often.add_child(_label("How often do these happen?", 15, GOLD))
	often.add_child(Chances.rows(chances))
	below.add_child(often)
	var go := VBoxContainer.new()
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.alignment = BoxContainer.ALIGNMENT_END
	go.add_theme_constant_override("separation", 8)
	below.add_child(go)
	_summary.add_theme_font_size_override("font_size", 14)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	go.add_child(_summary)
	sandbox.text = "Sandbox mode: units, money, land and rules as you like"
	sandbox.add_theme_font_size_override("font_size", 13)
	sandbox.tooltip_text = "You can also switch it on later, in the menu"
	sandbox.focus_mode = Control.FOCUS_NONE
	go.add_child(sandbox)
	_begin = Button.new()
	_begin.theme_type_variation = "MainButton"
	_begin.custom_minimum_size = Vector2(0, 46)
	_begin.add_theme_font_size_override("font_size", 19)
	_begin.focus_mode = Control.FOCUS_NONE
	_begin.pressed.connect(func() -> void:
			last = {"map": map_id, "start": start_id, "player": pick, "code": atlas.countries[pick].code if atlas.countries[pick].code > 0 else pick,
					"sandbox": sandbox.button_pressed, "chances": chances.duplicate()}
			chosen.emit(last))
	go.add_child(_begin)
	return out


## Read the countries of the map and the date, and pick one: the one with this
## code (on the Earth) or number, or else the first in the list.
func _open(code: int) -> void:
	var began := Time.get_ticks_usec()
	if MapPlan.find(map_id).get("land", "") == "earth" and not Nations.has_date(start_id):
		start_id = "1900"
	var other: bool = atlas == null or MapPlan.current.id != map_id
	var start := Starts.find(start_id)
	atlas = Atlas.open(map_id, start)
	_nations.show_atlas(atlas, start)
	_view.show_atlas(atlas)
	for id: String in _maps:
		(_maps[id] as Button).set_pressed_no_signal(id == map_id)
	for id: String in _dates:
		(_dates[id] as Button).set_pressed_no_signal(id == start_id)
	_intro.text = "%s: %s. %s" % [date_text(start), start.name, Starts.text_of(start)]
	var who := 0
	for c in atlas.country_list():
		if (c.code if c.code > 0 else c.id) == code:
			who = c.id
	choose(who if who > 0 else _nations.in_order()[0].id, other or who == 0)
	took = (Time.get_ticks_usec() - began) / 1000.0


## Which map: those in data/maps.json that are not only for trying things out.
func _map_buttons() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_label("Where?  ", 15, GOLD))
	for plan: Dictionary in MapPlan.list():
		if plan.get("test", false):
			continue
		var button := _choice_button(plan.name)
		button.tooltip_text = plan.text
		button.custom_minimum_size = Vector2(150, 30)
		button.pressed.connect(choose_map.bind(String(plan.id)))
		_maps[plan.id] = button
		row.add_child(button)
	return row


func choose_map(id: String) -> void:
	if id != map_id:
		map_id = id
		_open(0)
	else:
		(_maps[id] as Button).set_pressed_no_signal(true)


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
		if plan.get("test", false):
			_test_card(list, "Map: " + String(plan.name), plan.text, "Open", func() -> void: map_test_chosen.emit(plan.id))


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


## Pick a date: other countries on the Earth, and the same ones, but older, on the
## continent.
func choose_date(id: String) -> void:
	if Starts.find(id).is_empty() or (MapPlan.is_earth() and not Nations.has_date(id)):
		return
	start_id = id
	var c := atlas.countries[pick]
	_open(c.code if c.code > 0 else c.id)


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


## Pick a country (in the list, or on the map).
func choose(country_id: int, go_there := true) -> void:
	if country_id <= 0 or country_id >= atlas.countries.size():
		return
	pick = country_id
	var c := atlas.countries[pick]
	_nations.choose(pick)
	_view.choose(pick, go_there)
	_begin.text = "Begin as %s" % c.name
	_summary.text = "%s, %s. The map and everything on it is made when you press Begin." % [MapPlan.current.name, date_text(Starts.find(start_id))]
