## JumpBox: while the game jumps ahead (sandbox mode): how far it is, and a
## button to stop.
class_name JumpBox
extends PanelContainer

signal stopped

var _text := Label.new()
var _bar := ProgressBar.new()


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.add_theme_font_size_override("font_size", 18)
	column.add_child(_text)
	_bar.custom_minimum_size = Vector2(420, 22)
	_bar.max_value = 1.0
	_bar.step = 0.001
	column.add_child(_bar)
	var stop := Button.new()
	stop.text = "Stop here (Esc)"
	stop.focus_mode = Control.FOCUS_NONE
	stop.pressed.connect(func() -> void: stopped.emit())
	column.add_child(stop)


func show_progress(date: String, share: float) -> void:
	visible = true
	_text.text = "Jumping ahead: %s" % date
	_bar.value = share
