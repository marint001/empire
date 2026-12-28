## FpsLabel: how many frames per second the game draws, and how long the
## slowest frame of the last half second took (that is what you feel as a jerk).
## F10 or the menu, under Settings, shows and hides it.
##
## The graphics card waits for the screen, so on a 144 Hz screen it never says
## more than 144.
class_name FpsLabel
extends Label

## How often the text changes, in seconds.
const EVERY := 0.5
const GOOD := Color(0.55, 0.9, 0.48)
const FAIR := Color(1.0, 0.77, 0.3)
const BAD := Color(1.0, 0.5, 0.42)

var _frames := 0
var _slowest := 0
var _began := 0
var _last := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_theme_font_size_override("font_size", 14)
	add_theme_constant_override("outline_size", 4)
	add_theme_color_override("font_outline_color", Color.BLACK)
	_began = Time.get_ticks_usec()
	_last = _began


func _process(_delta: float) -> void:
	visible = GameSettings.show_fps
	# (Not from `delta`: Godot smooths that.)
	var now := Time.get_ticks_usec()
	_frames += 1
	_slowest = maxi(_slowest, now - _last)
	_last = now
	if now - _began < EVERY * 1.0e6:
		return
	show_numbers(_frames * 1.0e6 / (now - _began), _slowest / 1000.0)
	_frames = 0
	_slowest = 0
	_began = now


func show_numbers(fps: float, slowest_ms: float) -> void:
	text = "%d fps · slowest frame %d ms" % [roundi(fps), roundi(slowest_ms)]
	add_theme_color_override("font_color", GOOD if fps >= 50.0 else FAIR if fps >= 25.0 else BAD)
