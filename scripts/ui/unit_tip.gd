## UnitTip: the small window next to the mouse that tells about the units under
## it: whose they are, and for each unit its strength, ammunition and what it
## is doing. For a stack it lists every unit in it.
class_name UnitTip
extends PanelContainer

const WIDTH := 330.0
## Of more units than this, the tip only counts the rest.
const MOST := 6

var army: Army
var politics: PoliticalMap
## Knows how to say what a unit is doing.
var panel: SelectionPanel
## Knows how strong units are next to each other.
var rating: Rating
## The player's selected units, to compare an enemy with.
var selected: Array[Unit] = []

var _flag := TextureRect.new()
var _text := RichTextLabel.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.04, 0.06, 0.08, 0.92)
	box.border_color = Color(0.5, 0.6, 0.65, 0.6)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.set_content_margin_all(9)
	add_theme_stylebox_override("panel", box)
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.custom_minimum_size = Vector2(WIDTH, 0)
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 14)
	add_child(_text)
	_flag.size_flags_horizontal = Control.SIZE_SHRINK_END
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flag)


## Show these units next to the mouse (none: hide).
func show_units(units: Array[Unit], mouse: Vector2) -> void:
	visible = not units.is_empty()
	if not visible:
		return
	var country := politics.countries[units[0].side]
	_flag.texture = Flags.of(country)
	var text := describe(units)
	if text != _text.text:
		_text.text = text
		reset_size()
	# Beside the mouse, but never outside the screen.
	var room := get_viewport_rect().size
	var at := mouse + Vector2(22, 18)
	if at.x + size.x > room.x - 8.0:
		at.x = mouse.x - size.x - 18.0
	at.y = minf(at.y, room.y - size.y - 8.0)
	position = at


func describe(units: Array[Unit]) -> String:
	var side := units[0].side
	var country := politics.countries[side]
	var whose := "[color=#4dc7ff]Your units[/color]" if side == army.player \
			else "[color=#ff7a6b]Enemy: at war with you[/color]" if politics.at_war(army.player, side) \
			else "[color=#c8c8c0]Not at war with you[/color]"
	var lines := PackedStringArray(["[b]%s[/b]" % country.name, whose])
	for u: Unit in units.slice(0, MOST):
		var known := side == army.player or not u.mobile or u.visible
		lines.append("")
		lines.append("[b]%s[/b]" % u.name)
		if not known:
			lines.append("[color=#ffc44d]Last seen here; it may have moved[/color]")
			continue
		var level := rating.explained(u)
		if level != "":
			lines.append("Fighting power %s" % level)
		var colour := "7ddc6b" if u.strength > 60.0 else "ffc44d" if u.strength > 30.0 else "ff7a6b"
		var facts := "Strength [color=#%s]%d of 100[/color]" % [colour, ceili(u.strength)]
		if side == army.player and u.domain == "air":
			facts += " · Fuel %d%%" % roundi(u.fuel)
		if side == army.player and u.ammo_days > 0.0:
			facts += " · Ammunition %s" % ("%d%%" % roundi(u.ammo) if u.ammo >= Supply.LOW
					else "[color=#ff7a6b]%d%%[/color]" % roundi(u.ammo))
		lines.append(facts)
		if side == army.player:
			lines.append("[color=#a9b6bc]%s[/color]" % panel.status(u))
	if units.size() > MOST:
		lines.append("")
		lines.append("… and %d more" % (units.size() - MOST))
	if side != army.player:
		var times := rating.compare(selected.filter(func(u: Unit) -> bool: return u.side == army.player and u.alive),
				units.filter(func(u: Unit) -> bool: return not u.mobile or u.visible))
		if times > 0.0:
			lines.append("")
			lines.append("Your selected units are [color=#%s]%.1f times[/color] as strong as these" % [
					"7ddc6b" if times >= 1.5 else "ffc44d" if times >= 0.8 else "ff7a6b", times])
	return "\n".join(lines)
