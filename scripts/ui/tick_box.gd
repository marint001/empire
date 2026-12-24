## TickBox: a check box that can also be seen when it is not ticked: Godot's
## own is dark grey on our dark windows.
class_name TickBox
extends CheckBox

const SIZE := 18
static var _icons := {}


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	for ticked: bool in [false, true]:
		var icon := "checked" if ticked else "unchecked"
		add_theme_icon_override(icon, _icon(ticked, false))
		add_theme_icon_override(icon + "_disabled", _icon(ticked, true))


static func _icon(ticked: bool, off: bool) -> Texture2D:
	var key := "%s %s" % [ticked, off]
	if _icons.has(key):
		return _icons[key]
	var edge := Color(0.65, 0.72, 0.76, 0.4 if off else 1.0)
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(edge)
	image.fill_rect(Rect2i(2, 2, SIZE - 4, SIZE - 4), Color(0.1, 0.13, 0.15))
	if ticked:
		image.fill_rect(Rect2i(4, 4, SIZE - 8, SIZE - 8), Color(0.35, 0.78, 1.0, edge.a))
	_icons[key] = ImageTexture.create_from_image(image)
	return _icons[key]
