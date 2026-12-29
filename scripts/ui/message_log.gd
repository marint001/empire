## MessageLog: short messages for the player in the top left corner, such as
## "1st Infantry Div reached its position". Each fades out after a while.
class_name MessageLog
extends VBoxContainer

const SHOW_SECONDS := 7.0
const MAX_LINES := 6


func clear() -> void:
	for old in get_children():
		remove_child(old)
		old.queue_free()


func add(text: String, colour := Color(0.9, 0.93, 0.94)) -> void:
	# At high speed the same news can come many times in a second: once is enough.
	for old: Label in get_children():
		if old.text == text:
			remove_child(old)
			old.queue_free()
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_font_size_override("font_size", 15)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	while get_child_count() > MAX_LINES:
		var oldest := get_child(0)
		remove_child(oldest)
		oldest.queue_free()
	# Fade out, then remove.
	var tween := label.create_tween()
	tween.tween_interval(SHOW_SECONDS)
	tween.tween_property(label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(label.queue_free)
