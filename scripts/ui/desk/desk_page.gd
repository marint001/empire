## DeskPage: a page of the command bar (CommandBar): sections side by side, each
## with a small heading. Every department has one; they show the numbers that are
## needed all the time, and buttons that open the big windows for the rest.
class_name DeskPage
extends HBoxContainer

## Open a big window on one of its tabs (-1: as it is).
signal window_wanted(which: String, tab: int)

const DIM := Color(0.663, 0.678, 0.576)
const GOLD := Color(1.0, 0.72, 0.26)
const GOOD := Color(0.647, 0.847, 0.416)
const BAD := Color(1.0, 0.49, 0.4)
const TEXT := Color(0.925, 0.922, 0.894)

var army: Army
var politics: PoliticalMap
var economy: Economy
var diplomacy: Diplomacy


func _init() -> void:
	add_theme_constant_override("separation", 14)
	visible = false


func setup(parts: Dictionary) -> void:
	army = parts.army
	politics = parts.politics
	economy = parts.economy
	diplomacy = parts.diplomacy
	_build()


## Make the sections (each page has its own).
func _build() -> void:
	pass


## Bring the numbers up to date (a few times a second while the page is open).
func refresh() -> void:
	pass


# ---------------------------------------------------------------- building blocks

## A part of the page with a heading. `wide`: its width, 0: what is left.
func section(title: String, wide := 0.0) -> VBoxContainer:
	if get_child_count() > 0:
		add_child(VSeparator.new())
	var out := VBoxContainer.new()
	out.add_theme_constant_override("separation", 4)
	out.custom_minimum_size.x = wide
	if wide <= 0.0:
		out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.add_child(heading(title))
	add_child(out)
	return out


static func heading(title: String) -> Label:
	var label := Label.new()
	label.text = title.to_upper()
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", DIM)
	return label


static func label(text: String, colour := TEXT, size_of_text := 14) -> Label:
	var out := Label.new()
	out.text = text
	out.add_theme_font_size_override("font_size", size_of_text)
	out.add_theme_color_override("font_color", colour)
	return out


## A name on the left and a number on the right. Returns the number's label.
static func line(on: Container, title: String, hint := "") -> Label:
	var row := HBoxContainer.new()
	var name_label := label(title)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value := label("")
	row.add_child(value)
	if hint != "":
		row.tooltip_text = hint
		row.mouse_filter = Control.MOUSE_FILTER_STOP
	on.add_child(row)
	return value


static func put(target: Label, text: String, colour := TEXT) -> void:
	if target.text != text:
		target.text = text
	if target.get_theme_color("font_color") != colour:
		target.add_theme_color_override("font_color", colour)


## A name, a bar and a number: { bar, value }.
static func bar(on: Container, title: String, colour: Color, wide := 116.0) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_label := label(title)
	name_label.custom_minimum_size.x = wide
	name_label.clip_text = true
	row.add_child(name_label)
	var gauge := ProgressBar.new()
	gauge.show_percentage = false
	gauge.max_value = 1.0
	gauge.step = 0.001
	gauge.custom_minimum_size = Vector2(40, 7)
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint(gauge, colour)
	row.add_child(gauge)
	var value := label("")
	value.custom_minimum_size.x = 54.0
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	on.add_child(row)
	return {"bar": gauge, "value": value, "name": name_label, "row": row}


static func tint(gauge: ProgressBar, colour: Color) -> void:
	var fill := StyleBoxFlat.new()
	fill.bg_color = colour
	fill.set_corner_radius_all(2)
	gauge.add_theme_stylebox_override("fill", fill)


static func button(text: String, icon: String, hint: String, action: Callable) -> Button:
	var out := Button.new()
	out.text = text
	out.tooltip_text = hint
	out.focus_mode = Control.FOCUS_NONE
	out.theme_type_variation = "SmallButton"
	out.pressed.connect(action)
	if icon != "":
		Icons.put_on(out, icon, 18)
	return out


## The buttons that open the big windows: [text, icon, window, tab, hint] each.
func windows(entries: Array, wide := 190.0, columns := 1) -> void:
	var on := section("More", wide)
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	on.add_child(grid)
	for entry: Array in entries:
		var one := button(entry[0], entry[1], entry[4], func() -> void: window_wanted.emit(entry[2], entry[3]))
		one.alignment = HORIZONTAL_ALIGNMENT_LEFT
		one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		one.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(one)


## A text with colours that breaks into lines.
static func rich(on: Container, size_of_text := 14) -> RichTextLabel:
	var out := RichTextLabel.new()
	out.bbcode_enabled = true
	out.scroll_active = true
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out.add_theme_font_size_override("normal_font_size", size_of_text)
	out.add_theme_font_size_override("bold_font_size", size_of_text)
	on.add_child(out)
	return out


static func say(target: RichTextLabel, text: String) -> void:
	if target.text != text:
		target.text = text
