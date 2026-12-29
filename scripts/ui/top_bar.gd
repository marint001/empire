## TopBar: the bar along the top: whom you play, the date, the speed, the
## treasury and approval, and a button for each window. Main says what happens
## when a button is pressed.
class_name TopBar
extends PanelContainer

signal window_wanted(which: String)
signal treasury_pressed
signal menu_wanted

const HEIGHT := 44.0
const HELP := """Left-click: select a unit, city or building · again on a stack: pick its units one by one, then the building under them · Shift+click: add to the selection
Point at a unit: everything about it, and about every unit it stands with
Shift+drag: select a group · Ctrl+A: select all field units
Double-click a unit, or the bar at the bottom: all units of that type
Right-click: move there, or attack an enemy · Shift+right-click: and then there
Aircraft: right-click inside the ring to patrol, on an enemy or its building to attack, on your airfield to move there
H: halt · T: what the selected units do by themselves · Esc: clear the selection, then the menu · Ctrl+S: quick save
Space: pause · 1 to 8: speed (1×, 2×, 5×, 10×, 50×, 100×, 500×, 1000×)
E: economy · B: train units · R: research · L: government · G: diplomacy · Z: theaters · C: sandbox · X: measure
F1 to F4: map views · V: supply · P: population · M: grid · F: fog of war · F10: frames per second
Mouse wheel: zoom · Drag, WASD or the mini map: move the map"""
## Window, the button's text, what it is for.
const WINDOWS := [
	["economy", "Economy", "Budget, taxes, goods and building (E)"],
	["production", "Production", "Train new units (B)"],
	["research", "Research", "New technologies and units (R)"],
	["government", "Government", "Your leader, how firmly the state holds, elections and reforms (L)"],
	["diplomacy", "Diplomacy", "Relations, war and peace (G)"],
	["theaters", "Theaters", "Which parts of the world matter most to your army, and where it attacks (Z)"],
	["sandbox", "Sandbox", "Put units on the map, give money, change countries... (C)"],
]

## The buttons of WINDOWS by name.
var buttons := {}
## The treasury and approval (press it to open the economy).
var treasury := Button.new()

var _flag := TextureRect.new()
var _country := Label.new()
var _date := Label.new()
var _speed := Label.new()
var _pause := Button.new()
var _playing: Array[Control] = []  # only there while a game is on


func _ready() -> void:
	theme_type_variation = "TopPanel"
	custom_minimum_size.y = HEIGHT
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	_flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(_flag)
	_country.add_theme_font_size_override("font_size", 16)
	_country.add_theme_color_override("font_color", Color(1.0, 0.77, 0.3))
	_country.text = "Empire"
	row.add_child(_country)
	row.add_child(VSeparator.new())
	_date.add_theme_font_size_override("font_size", 16)
	_date.custom_minimum_size.x = 150.0
	row.add_child(_date)
	var slower := _button("−", "Slower", func() -> void: _change_speed(-1))
	_pause = _button("II", "Pause and go on (Space)", func() -> void: GameClock.set_paused(not GameClock.paused))
	_pause.custom_minimum_size.x = 34.0
	var faster := _button("+", "Faster (or 1 to 8)", func() -> void: _change_speed(1))
	_speed.custom_minimum_size.x = 50.0
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed.add_theme_font_size_override("font_size", 14)
	for part: Control in [_pause, slower, _speed, faster]:
		row.add_child(part)
	var line := VSeparator.new()
	row.add_child(line)
	treasury.flat = true
	treasury.add_theme_font_size_override("font_size", 14)
	treasury.focus_mode = Control.FOCUS_NONE
	treasury.pressed.connect(func() -> void: treasury_pressed.emit())
	row.add_child(treasury)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(space)
	for window: Array in WINDOWS:
		var button := _button(window[1], window[2], func() -> void: window_wanted.emit(window[0]))
		button.toggle_mode = true
		buttons[window[0]] = button
		row.add_child(button)
		_playing.append(button)
	var menu := _button("Menu", "Save, load, settings and quit (Esc)", func() -> void: menu_wanted.emit())
	row.add_child(menu)
	var help := _button("?", HELP, func() -> void: pass)
	row.add_child(help)
	_playing.append_array([_flag, _pause, slower, _speed, faster, line, treasury, menu])
	show_playing(false)


func _button(text: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(action)
	return button


## The buttons are only there while a game is on, not on the start screen.
func show_playing(on: bool, sandbox := false) -> void:
	for part in _playing:
		part.visible = on
	(buttons.sandbox as Button).visible = on and sandbox


func show_country(country: Country) -> void:
	_flag.texture = Flags.of(country)
	_country.text = country.name
	# (Eight buttons leave little room for "Dominican Republic".)
	var wide := _country.get_theme_font("font").get_string_size(country.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_country.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_country.custom_minimum_size.x = minf(ceilf(wide) + 1.0, 116.0)
	_country.tooltip_text = country.name
	_country.mouse_filter = Control.MOUSE_FILTER_PASS


## Which windows are open now: their buttons stay pressed.
func show_open(open: Dictionary) -> void:
	for window: String in buttons:
		(buttons[window] as Button).set_pressed_no_signal(open.get(window, false))


func refresh() -> void:
	_put(_date, GameClock.date_text())
	var text := "%d×" % GameClock.speed
	if GameClock.paused:
		text = "paused"
	elif GameClock.speed > GameClock.SURE_SPEED and GameClock.real_speed < GameClock.speed * 0.9:
		text = "~%d×" % (roundi(GameClock.real_speed / 10.0) * 10)  # the computer cannot keep up
	_put(_speed, text)
	_speed.tooltip_text = "%d× is chosen" % GameClock.speed
	_speed.modulate = Color(1.0, 0.77, 0.3) if GameClock.paused else Color.WHITE
	if _pause.text != ("▶" if GameClock.paused else "II"):
		_pause.text = "▶" if GameClock.paused else "II"


static func _put(label: Label, text: String) -> void:
	if label.text != text:
		label.text = text


func _change_speed(by: int) -> void:
	var now := GameClock.SPEEDS.find(GameClock.speed)
	var was_paused := GameClock.paused
	GameClock.set_speed(GameClock.SPEEDS[clampi(now + by, 0, GameClock.SPEEDS.size() - 1)])
	if was_paused:
		GameClock.set_paused(true)
