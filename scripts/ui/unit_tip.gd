## UnitTip: the window next to the mouse that tells about the units under it: a
## UnitCard with all the numbers of one unit, or with a line for each unit of a
## stack. Over an enemy it also says how the selected units compare.
class_name UnitTip
extends PanelContainer

const WIDTH := 424.0
## Of more units than this, the tip only counts the rest.
const MOST := 8

## What it shows (Main hands it the army and so on).
var card := UnitCard.new(WIDTH)
## The player's selected units, to compare an enemy with.
var selected: Array[Unit] = []

var _comparison := RichTextLabel.new()


func _ready() -> void:
	theme_type_variation = "TipPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	column.add_child(card)
	_comparison.bbcode_enabled = true
	_comparison.fit_content = true
	_comparison.scroll_active = false
	_comparison.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comparison.add_theme_font_size_override("normal_font_size", 14)
	column.add_child(_comparison)


## Show these units next to the mouse (none: hide).
func show_units(units: Array[Unit], mouse: Vector2) -> void:
	visible = not units.is_empty()
	if not visible:
		return
	var changed := card.show_units(units, MOST)
	var words := _compare(units)
	if words != _comparison.text or changed:
		_comparison.text = words
		_comparison.visible = words != ""
		reset_size()
	# Beside the mouse, but never outside the screen.
	var room := get_viewport_rect().size
	var at := mouse + Vector2(22, 18)
	if at.x + size.x > room.x - 8.0:
		at.x = mouse.x - size.x - 18.0
	at.y = minf(at.y, room.y - size.y - 8.0)
	position = at


func _compare(units: Array[Unit]) -> String:
	var player := card.army.player
	if units[0].side == player:
		return ""
	var times := card.rating.compare(selected.filter(func(u: Unit) -> bool: return u.side == player and u.alive),
			units.filter(func(u: Unit) -> bool: return not u.mobile or u.visible))
	return "" if times <= 0.0 else "Your selected units are [color=#%s]%.1f times[/color] as strong as these" % [
			UnitCard.GOOD if times >= 1.5 else UnitCard.FAIR if times >= 0.8 else UnitCard.BAD, times]
