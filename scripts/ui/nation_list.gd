## NationList: the countries of the Earth on the start screen.
##
## There can be 173 of them, so they are short rows (flag, name, people, land)
## with a box to search in, the richest and most populous first. Above the list is
## everything about the one that is picked.
##
## Only the countries and their land have to be set up for this; the armies and
## the rest follow once the player presses Begin (see Main).
class_name NationList
extends VBoxContainer

signal picked(country_id: int)

const DIM := Color(0.56, 0.64, 0.68)
const FLAG := Vector2(36, 24)

var politics: PoliticalMap

# Only to look things up in: the game sets up its own.
var _governments := Governments.new()
var _rows := {}  # country id -> its button
var _about := RichTextLabel.new()
var _flag := TextureRect.new()
var _search := LineEdit.new()
var _scroll := ScrollContainer.new()
var _friends: Array[Vector2i] = []
var _enemies: Array[Vector2i] = []
var _wars: Array[Vector2i] = []


func setup(the_politics: PoliticalMap) -> void:
	politics = the_politics
	_governments.load_data()
	_friends = Nations.pairs(politics, "friends")
	_enemies = Nations.pairs(politics, "enemies")
	_wars = Nations.pairs(politics, "wars")
	add_theme_constant_override("separation", 6)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	add_child(card)
	_about.bbcode_enabled = true
	_about.scroll_active = false
	_about.custom_minimum_size = Vector2(0, 176)
	_about.add_theme_font_size_override("normal_font_size", 14)
	_about.add_theme_font_size_override("bold_font_size", 19)
	card.add_child(_about)
	_flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flag.size_flags_horizontal = Control.SIZE_SHRINK_END
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	card.add_child(_flag)
	_search.placeholder_text = "Search %d countries, or click one on the map" % politics.country_list().size()
	_search.clear_button_enabled = true
	_search.text_changed.connect(_filter)
	add_child(_search)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 3)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(list)
	for c in in_order():
		_rows[c.id] = _row(c)
		list.add_child(_rows[c.id])


## The strongest economies first.
func in_order() -> Array[Country]:
	var out := politics.country_list()
	out.sort_custom(func(a: Country, b: Country) -> bool: return _weight(a) > _weight(b))
	return out


func _weight(c: Country) -> float:
	return politics.people_at_start[c.id] * c.wealth


func choose(country_id: int) -> void:
	for id: int in _rows:
		(_rows[id] as Button).set_pressed_no_signal(id == country_id)
	var c := politics.countries[country_id]
	_about.text = _describe(c)
	_flag.texture = Flags.of(c)
	if not (_rows[country_id] as Button).visible:
		_search.text = ""
		_filter("")
	_show_row.call_deferred(_rows[country_id])


func _show_row(row: Button) -> void:
	if is_visible_in_tree():
		_scroll.ensure_control_visible(row)


func _filter(text: String) -> void:
	for id: int in _rows:
		(_rows[id] as Button).visible = text == "" or politics.countries[id].name.containsn(text.strip_edges())


func _row(c: Country) -> Button:
	var row := Button.new()
	row.toggle_mode = true
	row.focus_mode = Control.FOCUS_NONE
	row.custom_minimum_size = Vector2(0, 34)
	row.pressed.connect(func() -> void: picked.emit(c.id))
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var box := StyleBoxFlat.new()
		var on := state.ends_with("pressed")
		box.bg_color = Color(c.colour, 0.3) if on else Color(0.11, 0.13, 0.14) if state == "normal" else Color(0.16, 0.19, 0.2)
		box.border_color = c.colour.lightened(0.3) if on else Color(c.colour, 0.7)
		box.border_width_left = 5
		if on:
			box.set_border_width_all(1)
			box.border_width_left = 5
		box.set_corner_radius_all(3)
		row.add_theme_stylebox_override(state, box)
	var line := HBoxContainer.new()
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 14
	line.offset_right = -12
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	var flag := TextureRect.new()
	flag.texture = Flags.of(c)
	flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	flag.custom_minimum_size = FLAG
	flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(flag)
	for part: Array in [[c.name, 0.0, Color.WHITE], [people_text(politics.people_at_start[c.id]), 90.0, DIM], [land_text(c.area), 120.0, DIM]]:
		var label := Label.new()
		label.text = part[0]
		label.add_theme_font_size_override("font_size", 15 if part[1] == 0.0 else 13)
		label.add_theme_color_override("font_color", part[2])
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_vertical = Control.SIZE_FILL
		if part[1] == 0.0:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.clip_text = true
		else:
			label.custom_minimum_size.x = part[1]
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(label)
	return row


## "336 million", "4.2 million", "310,000".
static func people_text(millions: float) -> String:
	if millions >= 1000.0:
		return "%.2f billion" % (millions / 1000.0)
	if millions >= 20.0:
		return "%d million" % roundi(millions)
	return "%.1f million" % millions if millions >= 0.95 else MapTools.number(roundi(millions * 100.0) * 10000)


static func land_text(area: float) -> String:
	return "%.1f million km²" % area if area >= 0.95 else MapTools.number(maxi(1, roundi(area * 1000.0)) * 1000) + " km²"


func _describe(c: Country) -> String:
	var towns := PackedStringArray()
	for city in c.cities:
		if not city.is_capital and towns.size() < 4:
			towns.append(city.name)
	var near := PackedStringArray()
	for id: int in politics.neighbours[c.id]:
		near.append(politics.countries[id].name)
	var capital := politics.capital_of(c.id)
	var lines := PackedStringArray(["[b][color=#%s]%s[/color][/b]" % [c.colour.lightened(0.35).to_html(false), c.name],
		"%s people · %s · capital [b]%s[/b]" % [people_text(politics.people_at_start[c.id]), land_text(c.area), capital.name if capital else "—"]])
	var year := Governments.this_year()
	var leader := _governments.known_leader(c, year)
	lines.append("[color=#ffc44d]%s[/color]%s" % [_governments.data.governments[_governments.government_at(c, year)].name,
			" under %s, %d" % [leader.name, int(leader.age)] if not leader.is_empty() else ""])
	if not towns.is_empty():
		lines.append("Towns: " + ", ".join(towns))
	lines.append("Technology: %s · people are %s" % [_level(c.technology), _riches(c.wealth)])
	lines.append("Borders: %s" % (_few(near, 4) if not near.is_empty() else "the sea only"))
	for part: Array in [["At war with", _wars, "ff7a6b"], ["Allies", _friends, "7ddc6b"], ["Enemies", _enemies, "ffc44d"]]:
		var names := PackedStringArray()
		for pair: Vector2i in part[1]:
			if c.id == pair.x or c.id == pair.y:
				names.append(politics.countries[pair.x + pair.y - c.id].name)
		if not names.is_empty():
			lines.append("%s: [color=#%s]%s[/color]" % [part[0], part[2], _few(names, 4)])
	return "\n".join(lines)


static func _few(names: PackedStringArray, most: int) -> String:
	return ", ".join(names) if names.size() <= most + 1 \
			else "%s and %d more" % [", ".join(names.slice(0, most)), names.size() - most]


static func _level(share: float) -> String:
	for step: Array in [[0.95, "leads the world"], [0.8, "advanced"], [0.55, "a little behind"], [0.3, "behind"]]:
		if share >= step[0]:
			return step[1]
	return "far behind"


static func _riches(share: float) -> String:
	for step: Array in [[0.8, "rich"], [0.45, "well off"], [0.2, "of modest means"], [0.08, "poor"]]:
		if share >= step[0]:
			return step[1]
	return "very poor"
