## Makes theme/empire.tres: how every button, window, list and slider of the game
## looks. Change the colours here and run it again:
##   godot --headless --path . --script res://tools/make_theme.gd
## The project settings (gui/theme/custom) hand the theme to the whole game.
extends SceneTree

const GROUND := Color(0.106, 0.114, 0.09, 0.95)
const WINDOW := Color(0.106, 0.114, 0.09, 0.98)
const EDGE := Color(0.27, 0.282, 0.22)
const BUTTON := Color(0.2, 0.216, 0.165)
const BRIGHT := Color(0.28, 0.3, 0.23)
const GOLD := Color(1.0, 0.69, 0.18)
const TEXT := Color(0.925, 0.922, 0.894)
const DIM := Color(0.663, 0.678, 0.576)
## Letters on something golden.
const DARK := Color(0.125, 0.086, 0.0)

var _theme := Theme.new()


func _initialize() -> void:
	_theme.default_font_size = 15
	# Blocks at the edges of the screen, windows, the bars along the top and bottom.
	_theme.set_stylebox("panel", "PanelContainer", _box(GROUND, EDGE, 3, 8, 7))
	_variation("WindowPanel", _box(WINDOW, EDGE, 3, 16, 14))
	_variation("CardPanel", _box(Color(0.149, 0.161, 0.125, 0.95), EDGE, 3, 10, 8))
	var top := _box(Color(0.106, 0.114, 0.09, 0.97), EDGE, 0, 0, 0)
	top.set_border_width_all(0)
	top.border_width_bottom = 1
	_variation("TopPanel", top)
	var bottom := _box(Color(0.106, 0.114, 0.09, 0.97), EDGE, 0, 16, 10)
	bottom.set_border_width_all(0)
	bottom.border_width_top = 1
	_variation("DeskPanel", bottom)
	var strip := bottom.duplicate() as StyleBoxFlat
	strip.set_content_margin_all(0)
	_variation("TabsPanel", strip)
	# The tabs of the command bar.
	_theme.set_type_variation("TabButton", "Button")
	for state: Array in [["normal", Color(0, 0, 0, 0)], ["hover", BRIGHT], ["pressed", GOLD], ["hover_pressed", GOLD]]:
		var tab := _box(state[1], EDGE, 0, 13, 4)
		tab.set_border_width_all(0)
		tab.border_width_right = 1
		_theme.set_stylebox(state[0], "TabButton", tab)
	_theme.set_font_size("font_size", "TabButton", 14)
	_theme.set_color("font_color", "TabButton", Color(0.78, 0.79, 0.71))
	# Round buttons: the notifications.
	_theme.set_type_variation("RoundButton", "Button")
	for state: Array in [["normal", GROUND], ["hover", BRIGHT], ["pressed", GOLD], ["hover_pressed", GOLD], ["disabled", Color(GROUND, 0.6)]]:
		var ring := _box(state[1], Color(0.43, 0.443, 0.345), 21, 0, 0)
		ring.set_border_width_all(2)
		_theme.set_stylebox(state[0], "RoundButton", ring)
	_variation("TipPanel", _box(Color(0.08, 0.086, 0.066, 0.97), Color(0.45, 0.47, 0.37), 3, 10, 9))

	for kind in ["Button", "OptionButton", "MenuButton"]:
		_theme.set_stylebox("normal", kind, _box(BUTTON, EDGE, 3, 9, 4))
		_theme.set_stylebox("hover", kind, _box(BRIGHT, Color(0.5, 0.52, 0.4), 3, 9, 4))
		_theme.set_stylebox("pressed", kind, _box(GOLD, GOLD, 3, 9, 4))
		_theme.set_stylebox("hover_pressed", kind, _box(Color(1.0, 0.77, 0.36), GOLD, 3, 9, 4))
		_theme.set_stylebox("disabled", kind, _box(Color(0.15, 0.16, 0.125, 0.6), Color(0.2, 0.21, 0.165, 0.6), 3, 9, 4))
		_theme.set_stylebox("focus", kind, StyleBoxEmpty.new())
		_theme.set_color("font_color", kind, TEXT)
		_theme.set_color("font_hover_color", kind, Color.WHITE)
		for state in ["pressed", "hover_pressed"]:
			_theme.set_color("font_%s_color" % state, kind, DARK)
			_theme.set_color("icon_%s_color" % state, kind, DARK)
		_theme.set_color("icon_normal_color", kind, TEXT)
		_theme.set_color("icon_disabled_color", kind, Color(DIM, 0.45))
		_theme.set_color("font_disabled_color", kind, Color(DIM, 0.5))
	# Small buttons, for the blocks at the edges.
	_theme.set_type_variation("SmallButton", "Button")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var small := (_theme.get_stylebox(state, "Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
		small.content_margin_left = 6.0
		small.content_margin_right = 6.0
		small.content_margin_top = 2.0
		small.content_margin_bottom = 2.0
		_theme.set_stylebox(state, "SmallButton", small)
	_theme.set_font_size("font_size", "SmallButton", 13)
	# The one button of a page that matters most.
	_theme.set_type_variation("MainButton", "Button")
	_theme.set_stylebox("normal", "MainButton", _box(Color(0.45, 0.34, 0.12), GOLD, 5, 14, 7))
	_theme.set_stylebox("hover", "MainButton", _box(Color(0.56, 0.43, 0.16), GOLD, 5, 14, 7))
	_theme.set_color("font_color", "MainButton", Color(1.0, 0.95, 0.84))

	# (A tick box is a button as well: without this it would get a button's frame.)
	for kind in ["CheckBox", "CheckButton"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			var none := StyleBoxEmpty.new()
			none.set_content_margin_all(3)
			_theme.set_stylebox(state, kind, none)
		for state in ["font_pressed_color", "font_hover_pressed_color"]:
			_theme.set_color(state, kind, TEXT)
		_theme.set_constant("h_separation", kind, 7)
		_theme.set_color("checkbox_checked_color", kind, GOLD)
		_theme.set_color("checkbox_unchecked_color", kind, TEXT)

	for kind in ["LineEdit", "TextEdit"]:
		_theme.set_stylebox("normal", kind, _box(Color(0.055, 0.06, 0.045), EDGE, 3, 8, 4))
		_theme.set_stylebox("focus", kind, _box(Color(0, 0, 0, 0), GOLD, 4, 8, 4))
	_theme.set_stylebox("read_only", "LineEdit", _box(Color(0.09, 0.1, 0.075), EDGE, 3, 8, 4))

	var bar := _box(Color(0, 0, 0, 0), EDGE, 0, 0, 0)
	bar.set_border_width_all(0)
	bar.content_margin_top = 10.0
	_theme.set_stylebox("panel", "TabContainer", bar)
	for kind in ["TabContainer", "TabBar"]:
		var picked := _box(GOLD, GOLD, 0, 14, 5)
		picked.set_border_width_all(0)
		picked.border_width_bottom = 2
		_theme.set_stylebox("tab_selected", kind, picked)
		var other := _box(BUTTON, EDGE, 0, 14, 5)
		other.set_border_width_all(0)
		other.border_width_bottom = 2
		_theme.set_stylebox("tab_unselected", kind, other)
		var over := other.duplicate() as StyleBoxFlat
		over.bg_color = BRIGHT
		_theme.set_stylebox("tab_hovered", kind, over)
		_theme.set_stylebox("tab_focus", kind, StyleBoxEmpty.new())
		_theme.set_color("font_selected_color", kind, DARK)
		_theme.set_color("font_unselected_color", kind, Color(0.78, 0.79, 0.71))
		_theme.set_color("font_hovered_color", kind, Color.WHITE)

	for pair: Array in [["slider", Color(0.05, 0.055, 0.04)], ["grabber_area", Color(0.86, 0.6, 0.18)],
			["grabber_area_highlight", GOLD]]:
		var track := StyleBoxFlat.new()
		track.bg_color = pair[1]
		track.set_corner_radius_all(3)
		track.content_margin_top = 3.0
		track.content_margin_bottom = 3.0
		_theme.set_stylebox(pair[0], "HSlider", track)
	_theme.set_stylebox("background", "ProgressBar", _box(Color(0.05, 0.055, 0.04), EDGE, 2, 1, 1))
	var fill := _box(Color(0.86, 0.6, 0.18), EDGE, 2, 1, 1)
	fill.set_border_width_all(0)
	_theme.set_stylebox("fill", "ProgressBar", fill)

	for kind in ["VScrollBar", "HScrollBar"]:
		var track := _box(Color(0, 0, 0, 0.25), EDGE, 4, 4, 4)
		track.set_border_width_all(0)
		_theme.set_stylebox("scroll", kind, track)
		for pair: Array in [["grabber", Color(0.36, 0.38, 0.3)], ["grabber_highlight", Color(0.5, 0.52, 0.4)], ["grabber_pressed", GOLD]]:
			var grab := _box(pair[1], EDGE, 4, 4, 4)
			grab.set_border_width_all(0)
			_theme.set_stylebox(pair[0], kind, grab)

	_theme.set_stylebox("panel", "TooltipPanel", _box(Color(0.08, 0.086, 0.066, 0.98), Color(0.45, 0.47, 0.37), 3, 9, 6))
	_theme.set_font_size("font_size", "TooltipLabel", 14)
	_theme.set_color("font_color", "TooltipLabel", TEXT)
	_theme.set_stylebox("panel", "PopupMenu", _box(WINDOW, EDGE, 4, 6, 6))
	_theme.set_stylebox("hover", "PopupMenu", _box(BRIGHT, BRIGHT, 3, 4, 2))
	for kind in ["VSeparator", "HSeparator"]:
		var line := StyleBoxLine.new()
		line.color = EDGE
		line.vertical = kind == "VSeparator"
		_theme.set_stylebox("separator", kind, line)

	var font_dim := {"DimLabel": DIM, "GoldLabel": GOLD}
	for title: String in font_dim:
		_theme.set_type_variation(title, "Label")
		_theme.set_color("font_color", title, font_dim[title])
		_theme.set_font_size("font_size", title, 13 if title == "DimLabel" else 14)
	var failed := ResourceSaver.save(_theme, "res://theme/empire.tres")
	print("theme/empire.tres written" if failed == OK else "The theme could not be written: %d" % failed)
	quit(failed)


func _variation(title: String, box: StyleBox) -> void:
	_theme.set_type_variation(title, "PanelContainer")
	_theme.set_stylebox("panel", title, box)


func _box(colour: Color, edge: Color, corner: int, across: float, down: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(corner)
	box.content_margin_left = across
	box.content_margin_right = across
	box.content_margin_top = down
	box.content_margin_bottom = down
	return box
