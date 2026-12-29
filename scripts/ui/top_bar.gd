## TopBar: the bar along the top: whom you play, the numbers that matter most (a
## click on one opens its page), the speed and the date. Main says what happens
## when a button is pressed.
class_name TopBar
extends PanelContainer

## A number was clicked: open this page of the command bar.
signal page_wanted(id: String)
signal menu_wanted

const HEIGHT := 45.0
const HELP := """Left-click: select a unit, city or building · again on a stack: pick its units one by one, then the building under them · Shift+click: add to the selection
Point at a unit: everything about it, and about every unit it stands with
Shift+drag: select a group · Ctrl+A: select all field units
Double-click a unit, or the Forces tab: all units of that type
Right-click: move there, or attack an enemy · Shift+right-click: and then there
Aircraft: right-click inside the ring to patrol, on an enemy or its building to attack, on your airfield to move there
H: halt · T: what the selected units do by themselves · Esc: clear the selection, then the menu · Ctrl+S: quick save
Space: pause · 1 to 8: speed (1×, 2×, 5×, 10×, 50×, 100×, 500×, 1000×)
Tab: hide or show the command bar
E: economy · B: build units · R: research · L: government · G: diplomacy · Z: battle zones · C: sandbox · X: measure
F1 to F4: map views · V: supply · P: population · M: grid · F: fog of war · F10: frames per second
Mouse wheel: zoom · Drag, WASD or the mini map: move the map"""
## Number, icon, what it is called, the page it belongs to, and what it means.
const NUMBERS := [
	["treasury", "coin", "Treasury", "money", "The money you have"],
	["net", "chart", "Each day", "money", "What is left over of the budget each day"],
	["approval", "people", "Approval", "state", "What your people think of you"],
	["stability", "state", "Stability", "state", "How firmly the state holds. When it is low there are strikes, then coups"],
	["work", "hammer", "Without work", "land", "Unemployment: people without work are unhappy"],
	["reserve", "man", "Reserve", "forces", "Men who can be called up to fill your units and to build new ones"],
]
const GOOD := Color(0.647, 0.847, 0.416)
const FAIR := Color(1.0, 0.72, 0.26)
const BAD := Color(1.0, 0.49, 0.4)
const DIM := Color(0.663, 0.678, 0.576)

var _flag := TextureRect.new()
var _country := Label.new()
var _day := Label.new()
var _hour := Label.new()
var _pause := Button.new()
var _speeds := {}  # speed -> Button
var _numbers := {}  # id -> [Label, box]
var _playing: Array[Control] = []  # only there while a game is on


func _ready() -> void:
	theme_type_variation = "TopPanel"
	custom_minimum_size.y = HEIGHT
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	var who := PanelContainer.new()
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color(0.165, 0.176, 0.133)
	ground.content_margin_left = 14.0
	ground.content_margin_right = 16.0
	who.add_theme_stylebox_override("panel", ground)
	var in_it := HBoxContainer.new()
	in_it.add_theme_constant_override("separation", 10)
	who.add_child(in_it)
	_flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	in_it.add_child(_flag)
	_country.add_theme_font_size_override("font_size", 17)
	_country.text = "Empire"
	_country.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_country.mouse_filter = Control.MOUSE_FILTER_PASS
	in_it.add_child(_country)
	row.add_child(who)
	for number: Array in NUMBERS:
		var box := _number(number)
		row.add_child(box)
		_playing.append(box)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(space)

	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 3)
	_pause = _button("", "Pause and go on (Space)", func() -> void: GameClock.set_paused(not GameClock.paused))
	_pause.custom_minimum_size.x = 38.0
	speeds.add_child(_pause)
	for i in GameClock.SPEEDS.size():
		var speed: int = GameClock.SPEEDS[i]
		var button := _button(str(speed) if speed < 1000 else "1k", "%d times as fast (key %d)" % [speed, i + 1], func() -> void: GameClock.set_speed(speed))
		button.toggle_mode = true
		button.theme_type_variation = "SmallButton"
		button.custom_minimum_size.x = 30.0
		speeds.add_child(button)
		_speeds[speed] = button
	for button: Button in speeds.get_children():
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.custom_minimum_size.y = 30.0
	row.add_child(speeds)
	var date := VBoxContainer.new()
	date.add_theme_constant_override("separation", -3)
	date.alignment = BoxContainer.ALIGNMENT_CENTER
	date.custom_minimum_size.x = 122.0
	for pair: Array in [[_day, 16], [_hour, 11]]:
		pair[0].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pair[0].add_theme_font_size_override("font_size", pair[1])
		date.add_child(pair[0])
	_hour.add_theme_color_override("font_color", DIM)
	row.add_child(date)
	var help := _button("", HELP, func() -> void: pass)
	Icons.put_on(help, "help", 20)
	row.add_child(help)
	var menu := _button("", "Save, load, settings and quit (Esc)", func() -> void: menu_wanted.emit())
	Icons.put_on(menu, "menu", 22)
	menu.custom_minimum_size.x = 48.0
	row.add_child(menu)
	_playing.append_array([_flag, speeds, date, menu])
	show_playing(false)


func _button(text: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button


## An icon, a small name and the number under it. A click opens its page.
func _number(what: Array) -> Control:
	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = Color(0.27, 0.282, 0.22)
	style.border_width_right = 1
	style.content_margin_left = 13.0
	style.content_margin_right = 15.0
	frame.add_theme_stylebox_override("panel", style)
	frame.tooltip_text = what[4]
	frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				page_wanted.emit(what[3]))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(Icons.picture(what[1], 19.0, DIM))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", -3)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := Label.new()
	title.text = what[2]
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", DIM)
	column.add_child(title)
	var value := Label.new()
	value.add_theme_font_size_override("font_size", 15)
	value.custom_minimum_size.x = 58.0
	column.add_child(value)
	row.add_child(column)
	frame.add_child(row)
	_numbers[what[0]] = [value, frame]
	return frame


## The numbers are only there while a game is on, not on the start screen.
func show_playing(on: bool) -> void:
	for part in _playing:
		part.visible = on


func show_country(country: Country) -> void:
	_flag.texture = Flags.of(country)
	_country.text = country.name
	# (The numbers leave little room for "Dominican Republic".)
	var wide := _country.get_theme_font("font").get_string_size(country.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	_country.custom_minimum_size.x = minf(ceilf(wide) + 1.0, 150.0)
	_country.tooltip_text = country.name


## The numbers of the player's country.
func show_numbers(e: CountryEconomy, stability: float) -> void:
	_write("treasury", CountryEconomy.money(e.treasury), FAIR if e.treasury >= 0.0 else BAD)
	_write("net", ("+" if e.net > 0.05 else "") + CountryEconomy.money(e.net), GOOD if e.net >= -0.05 else BAD)
	_write("approval", "%d%%" % roundi(e.approval), GOOD if e.approval >= 55.0 else FAIR if e.approval >= 35.0 else BAD)
	_write("stability", "%d%%" % roundi(stability), GOOD if stability >= 50.0 else FAIR if stability >= 35.0 else BAD)
	_write("work", "%.1f%%" % (e.unemployment * 100.0), GOOD if e.unemployment < 0.06 else FAIR if e.unemployment < 0.12 else BAD)
	_write("reserve", Population.text(e.reserve), Color(0.925, 0.922, 0.894) if e.reserve > 0.0 else BAD)


func _write(id: String, text: String, colour: Color) -> void:
	DeskPage.put(_numbers[id][0], text, colour)


func refresh() -> void:
	var text := GameClock.date_text()
	_put(_day, text.get_slice(" · ", 0))
	var hour := text.get_slice(" · ", 1)
	if GameClock.paused:
		hour += " · paused"
	elif GameClock.speed > GameClock.SURE_SPEED and GameClock.real_speed < GameClock.speed * 0.9:
		hour += " · really %d×" % (roundi(GameClock.real_speed / 10.0) * 10)  # the computer cannot keep up
	_put(_hour, hour)
	for speed: int in _speeds:
		(_speeds[speed] as Button).set_pressed_no_signal(speed == GameClock.speed and not GameClock.paused)
	Icons.put_on(_pause, "play" if GameClock.paused else "pause", 16)
	_pause.modulate = FAIR if GameClock.paused else Color.WHITE


static func _put(label: Label, text: String) -> void:
	if label.text != text:
		label.text = text
