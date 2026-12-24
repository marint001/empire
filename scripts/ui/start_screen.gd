## StartScreen: choose the country to lead, before the clock starts.
##
## A column on the left lists every country on a card: its capital, people,
## towns, army, natural resources, neighbours and 1900 equipment. The map
## stays visible on the right in the political view. Clicking a card (or a
## country on the map) picks it and moves the camera there; "Begin" starts
## the game. Every country starts at peace.
class_name StartScreen
extends PanelContainer

## The player chose this country and pressed Begin.
signal chosen(country_id: int)
## A card was picked: Main moves the camera to the country.
signal picked(country_id: int)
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
var pick := 1

var _cards := {}
# Resource bit -> average number of hexes with it per country.
var _average := {}
var _begin: Button


func _ready() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.08, 0.09, 0.96)
	box.border_color = Color(0.3, 0.36, 0.4)
	box.border_width_right = 1
	box.set_content_margin_all(18)
	add_theme_stylebox_override("panel", box)


## Fill in the cards (call once the map, countries, army and economy exist).
func setup() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var title := Label.new()
	title.text = "EMPIRE"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1, 0.77, 0.3))
	column.add_child(title)
	column.add_child(_menu_buttons())
	var intro := Label.new()
	intro.text = "1 January 1900. Eight nations share the continent, all at peace for now.\nNew game: choose the country you will lead."
	intro.add_theme_font_size_override("font_size", 15)
	intro.add_theme_color_override("font_color", Color(0.85, 0.89, 0.9))
	column.add_child(intro)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	var resources := _resources_by_country()
	# The average holding of each resource, to call a country rich or poor in it.
	for bit: int in [1, 2, 4, 16]:
		var total := 0
		for c in politics.country_list():
			total += resources.get(c.id, {}).get(bit, 0)
		_average[bit] = float(total) / politics.country_list().size()
	for c in politics.country_list():
		var card := _card(c, resources.get(c.id, {}))
		cards.add_child(card)
		_cards[c.id] = card
	_begin = Button.new()
	_begin.custom_minimum_size = Vector2(0, 46)
	_begin.add_theme_font_size_override("font_size", 19)
	_begin.focus_mode = Control.FOCUS_NONE
	_begin.pressed.connect(func() -> void: chosen.emit(pick))
	column.add_child(_begin)
	var hint := Label.new()
	hint.text = "You can also click a country on the map."
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", DIM)
	column.add_child(hint)
	choose(pick)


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
	for id: int in _cards:
		var card: Button = _cards[id]
		card.set_pressed_no_signal(id == country_id)
	_begin.text = "Begin as %s" % politics.countries[country_id].name
	picked.emit(country_id)


func _card(c: Country, resources: Dictionary) -> Button:
	# A toggle button (so it highlights when picked) with rich text on it.
	var card := Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(0, 150)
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
	text.text = _describe(c, resources)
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
	var units := {}
	for u in army.units:
		if u.side == c.id:
			units[u.kind] = units.get(u.kind, 0) + 1
	var forces := PackedStringArray()
	for kind: String in ["infantry", "cavalry", "artillery", "fort", "balloon"]:
		if units.has(kind):
			forces.append("%d %s" % [units[kind], _plural(kind, units[kind])])
	var rich := PackedStringArray()
	for bit: int in [WorldMap.Deposit.COAL, WorldMap.Deposit.ORE, WorldMap.Deposit.OIL, WorldMap.Deposit.RUBBER]:
		var n: int = resources.get(bit, 0)
		if n > 0:
			rich.append("%s %s" % [String(WorldMap.DEPOSIT_NAMES[bit]).to_lower(), _amount(n, bit)])
	var near := PackedStringArray()
	for id: int in politics.neighbours[c.id]:
		near.append(politics.countries[id].name)
	var rifle: String = army.types.equipment("infantry", c.bloc).get("name", "")
	return "\n".join([
		"[b][color=#%s]%s[/color][/b]%s" % [c.colour.lightened(0.35).to_html(false), c.name,
				"   [color=#8fa3ad]island nation[/color]" if c.island else ""],
		"Capital [b]%s[/b] · %.1f million people · towns: %s" % [capital.name if capital else "—", e.population,
				", ".join(towns) if not towns.is_empty() else "none"],
		"Army: %s · %s" % [", ".join(forces), rifle],
		"Resources: %s" % (", ".join(rich) if not rich.is_empty() else "few"),
		"Borders: %s" % (", ".join(near) if not near.is_empty() else "the sea only"),
	])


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
	var names := {"infantry": ["infantry division", "infantry divisions"],
			"cavalry": ["cavalry brigade", "cavalry brigades"], "artillery": ["artillery regiment", "artillery regiments"],
			"fort": ["fort", "forts"], "balloon": ["balloon post", "balloon posts"]}
	var pair: Array = names.get(kind, [kind, kind + "s"])
	return pair[0] if n == 1 else pair[1]
