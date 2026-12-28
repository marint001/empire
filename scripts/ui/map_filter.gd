## MapFilter: the panel in the bottom right corner that chooses what the map
## shows. The first row picks the map (terrain, political, elevation,
## resources); the second switches things on top of it on and off: fog of war,
## supply, people, and the grid with a slider for how strong its lines are (moving the slider
## switches the grid on).
class_name MapFilter
extends PanelContainer

signal mode_picked(mode: int)
signal grid_changed(on: bool, strength: float)

const MODES := [["Terrain", "Terrain map (F1)"], ["Political", "Political map (F2)"],
		["Elevation", "Elevation map (F3)"], ["Resources", "Resources map (F4)"]]

var fog := _switch("Fog", "Fog of war on the terrain map (F)")
var supply := _switch("Supply", "How well your armies are supplied: green good, yellow thin, red none (V)")
var people := _switch("People", "Where people live: pale yellow is empty land, dark red a town (P)")
var grid := _switch("Grid", "Lines around the hexes and every 100 km (M)")
## How strong the grid lines are, from faint to clear.
var grid_strength := HSlider.new()

var _mode_buttons: Array[Button] = []


func _ready() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.09, 0.1, 0.85)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(5)
	add_theme_stylebox_override("panel", box)
	var rows := VBoxContainer.new()
	add_child(rows)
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
	for button: Button in [fog, supply, people, grid]:
		below.add_child(button)
	grid_strength.min_value = 0.1
	grid_strength.max_value = 0.9
	grid_strength.step = 0.01
	grid_strength.value = 0.25
	grid_strength.custom_minimum_size = Vector2(90, 20)
	grid_strength.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_strength.focus_mode = Control.FOCUS_NONE
	grid_strength.tooltip_text = "Drag: how strong the grid lines are"
	# Godot's own track can hardly be seen on the dark panel.
	for part: Array in [["slider", Color(0.36, 0.42, 0.47)], ["grabber_area", Color(0.45, 0.72, 0.9)],
			["grabber_area_highlight", Color(0.55, 0.82, 1.0)]]:
		var track := StyleBoxFlat.new()
		track.bg_color = part[1]
		track.set_corner_radius_all(3)
		track.content_margin_top = 3.0
		track.content_margin_bottom = 3.0
		grid_strength.add_theme_stylebox_override(part[0], track)
	below.add_child(grid_strength)
	grid.toggled.connect(func(on: bool) -> void: grid_changed.emit(on, grid_strength.value))
	grid_strength.value_changed.connect(func(value: float) -> void:
			if grid.button_pressed:
				grid_changed.emit(true, value)
			else:
				grid.button_pressed = true)  # which tells the map as well


## Show which map is on (without choosing it again).
func show_mode(mode: int) -> void:
	_mode_buttons[mode].set_pressed_no_signal(true)
	for i in _mode_buttons.size():
		if i != mode:
			_mode_buttons[i].set_pressed_no_signal(false)


static func _switch(text: String, hint: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	return button
