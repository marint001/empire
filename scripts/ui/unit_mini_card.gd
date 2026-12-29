## UnitMiniCard: one unit in short: its picture, its name and weapons, how strong
## it is and how much ammunition it has, and what it is doing. SelectionPanel shows
## them side by side. A click selects only this unit.
class_name UnitMiniCard
extends PanelContainer

signal pressed

const STATES := {true: Color(0.647, 0.847, 0.416), false: Color(1.0, 0.49, 0.4)}

var unit: Unit

var _picture := UnitArt.Picture.new("infantry", null)
var _name := DeskPage.label("")
var _gear := DeskPage.label("", DeskPage.DIM, 12)
var _strength: Dictionary
var _ammo: Dictionary
var _doing := RichTextLabel.new()


func _init() -> void:
	theme_type_variation = "CardPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Click: select only this one"
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_picture)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for each: Label in [_name, _gear]:
		each.clip_text = true
		each.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(each)
	head.add_child(words)
	column.add_child(head)
	_strength = DeskPage.bar(column, "Strength", STATES[true], 62.0)
	_ammo = DeskPage.bar(column, "Ammo", DeskPage.GOLD, 62.0)
	for each: Dictionary in [_strength, _ammo]:
		(each.value as Label).custom_minimum_size.x = 38.0
		(each.row as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_doing.bbcode_enabled = true
	_doing.scroll_active = false
	_doing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_doing.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_doing.add_theme_font_size_override("normal_font_size", 12)
	column.add_child(_doing)


func show_unit(u: Unit, card: UnitCard) -> void:
	unit = u
	var kind: Dictionary = card.army.types.kinds[u.kind]
	var country := card.politics.countries[u.side]
	var picture: String = kind.get("picture", u.kind)
	if _picture.kind != picture or _picture.country != country:
		_picture.kind = picture
		_picture.country = country
		_picture.queue_redraw()
	DeskPage.put(_name, u.name)
	DeskPage.put(_gear, card.army.equipment_of(u).get("name", kind.name), DeskPage.DIM)
	var known := card.is_known(u)
	(_strength.bar as ProgressBar).value = u.strength / 100.0 if known else 0.0
	DeskPage.put(_strength.value, "%d%%" % ceili(u.strength) if known else "?", DeskPage.GOOD if u.strength > 60.0 else DeskPage.GOLD if u.strength >= 30.0 else DeskPage.BAD)
	var ammo := card.is_open(u) and u.ammo_days > 0.0
	(_ammo.row as Control).modulate.a = 1.0 if ammo else 0.0
	(_ammo.bar as ProgressBar).value = u.ammo / 100.0
	DeskPage.put(_ammo.value, "%d%%" % roundi(u.ammo), DeskPage.TEXT if u.ammo > Supply.LOW else DeskPage.BAD)
	DeskPage.say(_doing, card.status(u) if card.is_open(u) else "" if known else "Last seen here")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit()
