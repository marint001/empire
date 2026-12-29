## MapFilter: the left end of the command bar: the mini map, and under it
## what the large map shows. The first row picks the map (terrain, political, elevation,
## resources); the second switches things on top of it on and off: fog of war,
## supply, people, and the grid with a slider for how strong its lines are (moving the slider
## switches the grid on). The legend says what the colours of the map mean; Main puts
## it on the map above the bar.
class_name MapFilter
extends VBoxContainer

signal mode_picked(mode: int)
signal grid_changed(on: bool, strength: float)

const MODES := [["Terrain", "Terrain map (F1)"], ["Political", "Political map (F2)"],
		["Height", "Elevation map (F3)"], ["Resources", "Resources map (F4)"]]

var fog := _toggle("fog", "Fog of war on the terrain map (F)")
var supply := _toggle("supply", "How well your armies are supplied: green good, yellow thin, red none (V)")
var people := _toggle("people", "Where people live: pale yellow is empty land, dark red a town (P)")
var grid := _toggle("grid", "Lines around the hexes and every 100 km (M)")
var waters := _toggle("waves", "Whose sea it is: territorial waters (12 nautical miles) and economic zones (200 nautical miles) (N)")
var measure := _toggle("ruler", "Measure distances: click from point to point (X)")
var mini := MiniMap.new()
var legend := MapLegend.new()
## How strong the grid lines are, from faint to clear.
var grid_strength := HSlider.new()

var _mode_buttons: Array[Button] = []


func _ready() -> void:
	var rows := self
	alignment = BoxContainer.ALIGNMENT_CENTER
	legend.visible = false
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(mini)
	var top := HBoxContainer.new()
	var below := HBoxContainer.new()
	for row: HBoxContainer in [top, below]:
		row.add_theme_constant_override("separation", 4)
		rows.add_child(row)
	var group := ButtonGroup.new()
	for i in MODES.size():
		var button := _switch(MODES[i][0], MODES[i][1])
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void: mode_picked.emit(i))
		top.add_child(button)
		_mode_buttons.append(button)
	fog.button_pressed = true
	waters.button_pressed = true
	for button: Button in [measure, fog, waters, supply, people, grid]:
		below.add_child(button)
	grid_strength.min_value = 0.1
	grid_strength.max_value = 0.9
	grid_strength.step = 0.01
	grid_strength.value = 0.25
	grid_strength.custom_minimum_size = Vector2(40, 20)
	grid_strength.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_strength.focus_mode = Control.FOCUS_NONE
	grid_strength.tooltip_text = "Drag: how strong the grid lines are"
	below.add_child(grid_strength)
	grid.toggled.connect(func(on: bool) -> void: grid_changed.emit(on, grid_strength.value))
	grid_strength.value_changed.connect(func(value: float) -> void:
			if grid.button_pressed:
				grid_changed.emit(true, value)
			else:
				grid.button_pressed = true)  # which tells the map as well


## Show which map is on (without choosing it again).
func show_mode(mode: int) -> void:
	legend.set_mode(mode as MapView.Mode)
	_mode_buttons[mode].set_pressed_no_signal(true)
	for i in _mode_buttons.size():
		if i != mode:
			_mode_buttons[i].set_pressed_no_signal(false)


static func _toggle(icon: String, hint: String) -> Button:
	var button := _switch("", hint)
	Icons.put_on(button, icon, 18)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = Vector2(36, 26)
	return button


static func _switch(text: String, hint: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = "SmallButton"
	return button
