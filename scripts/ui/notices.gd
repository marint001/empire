## Notices: the round icons under the top bar, one for each department. The red
## number says how much news there is that the player has not read. A click opens
## the list; a click on a line goes to the place on the map, or opens the page it is
## about. Besides news there are warnings that stay as long as they are true ("Short
## of coal").
class_name Notices
extends Control

## Show this place on the map.
signal show_requested(at: Vector2)
## Open the page of a department.
signal page_wanted(topic: String)

## Topic, icon, name. Topics are also pages of the command bar ("world": State).
const TOPICS := [["world", "globe", "World"], ["state", "state", "State"], ["money", "coin", "Money"], ["goods", "crate", "Goods"],
		["research", "flask", "Research"], ["build", "factory", "Building and training"], ["forces", "shield", "Forces"]]
const COLOURS := {"good": Color(0.647, 0.847, 0.416), "bad": Color(1.0, 0.373, 0.29), "warn": Color(1.0, 0.69, 0.18), "": Color(0.663, 0.678, 0.576)}
const WIDE := 330.0
## News of one topic that is kept, and how much of it goes into a saved game.
const MOST := 40
const MOST_SAVED := 12

## Finds the place a text is about: Vector2.INF if there is none.
var find_place := func(_text: String) -> Vector2: return Vector2.INF
## The topic whose list is open ("" for none).
var open := ""

# Topic -> its news, the newest first: { text, tone, date, read }.
var _news := {}
# Topic -> { id: [text, tone] }: warnings that stay while they are true.
var _standing := {}
var _buttons := {}
var _badges := {}
var _list := PanelContainer.new()
var _title := Label.new()
var _rows := VBoxContainer.new()
var _scroll := ScrollContainer.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	for topic: Array in TOPICS:
		_news[topic[0]] = []
		_standing[topic[0]] = {}
		var button := Button.new()
		button.theme_type_variation = "RoundButton"
		button.custom_minimum_size = Vector2(42, 42)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		Icons.put_on(button, topic[1], 22)
		button.pressed.connect(func() -> void: show_list("" if open == topic[0] else topic[0]))
		row.add_child(button)
		_buttons[topic[0]] = button
		var badge := Label.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_font_size_override("font_size", 11)
		badge.add_theme_color_override("font_color", Color.WHITE)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var red := StyleBoxFlat.new()
		red.bg_color = COLOURS.bad
		red.set_corner_radius_all(9)
		red.content_margin_left = 5.0
		red.content_margin_right = 5.0
		badge.add_theme_stylebox_override("normal", red)
		badge.position = Vector2(27, -4)
		button.add_child(badge)
		_badges[topic[0]] = badge
	_list.visible = false
	_list.custom_minimum_size.x = WIDE
	_list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(_list)
	var inside := VBoxContainer.new()
	_list.add_child(inside)
	var head := HBoxContainer.new()
	inside.add_child(head)
	_title.add_theme_font_size_override("font_size", 15)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(DeskPage.button("Clear", "", "Take all of this news away", clear_open))
	head.add_child(DeskPage.button("", "x", "Close the list", func() -> void: show_list("")))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inside.add_child(_scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	_scroll.add_child(_rows)
	_show_counts()


## News of a department.
func add(topic: String, text: String, tone: String, date: String) -> void:
	var list: Array = _news[topic]
	# The same news again: it moves to the top, and is new again.
	for i in list.size():
		if list[i].text == text:
			list.remove_at(i)
			break
	list.push_front({"text": text, "tone": tone, "date": date, "read": open == topic})
	if list.size() > MOST:
		list.pop_back()
	_show_counts()
	if open == topic:
		_fill()


## A warning that stays while it is true: set it with its text, take it away with "".
func warn(topic: String, id: String, text: String, tone := "warn") -> void:
	var there: Dictionary = _standing[topic]
	if text == "":
		if not there.has(id):
			return
		there.erase(id)
	elif there.has(id) and there[id][0] == text:
		return
	else:
		there[id] = [text, tone]
	_show_counts()
	if open == topic:
		_fill()


## How many things the player has not read, warnings included.
func unread(topic: String) -> int:
	var out: int = _standing[topic].size()
	for one: Dictionary in _news[topic]:
		out += int(not one.read)
	return out


## Open the list of a topic ("": close it).
func show_list(topic: String) -> void:
	if topic != "" and _news[topic].is_empty() and _standing[topic].is_empty():
		page_wanted.emit(topic)
		topic = ""
	open = topic
	_list.visible = open != ""
	for each: String in _buttons:
		(_buttons[each] as Button).set_pressed_no_signal(each == open)
	if open != "":
		_fill()
		for one: Dictionary in _news[open]:
			one.read = true
	_show_counts()


func clear_open() -> void:
	_news[open].clear()
	if _standing[open].is_empty():
		show_list("")
	else:
		_fill()
		_show_counts()


func clear() -> void:
	for topic: String in _news:
		_news[topic].clear()
		_standing[topic].clear()
	show_list("")


func _show_counts() -> void:
	for topic: Array in TOPICS:
		var count := unread(topic[0])
		var badge: Label = _badges[topic[0]]
		badge.visible = count > 0
		badge.text = str(count) if count < 100 else "99+"
		badge.reset_size()
		var empty: bool = _news[topic[0]].is_empty() and _standing[topic[0]].is_empty()
		var button: Button = _buttons[topic[0]]
		button.self_modulate.a = 0.55 if empty else 1.0
		button.tooltip_text = "%s: no news. A click opens its page." % topic[2] if empty else "%s: %s" % [topic[2],
				"%d new" % count if count > 0 else "nothing new"]


func _fill() -> void:
	for old in _rows.get_children():
		_rows.remove_child(old)
		old.queue_free()
	for topic: Array in TOPICS:
		if topic[0] == open:
			_title.text = topic[2]
	for id: String in _standing[open]:
		_row(_standing[open][id][0], _standing[open][id][1], "Now", true, Callable())
	for one: Dictionary in _news[open]:
		_row(one.text, one.tone, one.date, not one.read, func() -> void:
				_news[open].erase(one)
				if _news[open].is_empty() and _standing[open].is_empty():
					show_list("")
				else:
					_fill())
	_fit.call_deferred()


## As high as its lines, once they know how wide they are.
func _fit() -> void:
	_scroll.custom_minimum_size.y = minf(_rows.get_combined_minimum_size().y, 330.0)
	_list.reset_size()


func _row(text: String, tone: String, date: String, new: bool, erase: Callable) -> void:
	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.2, 0.216, 0.165) if new else Color(0.149, 0.161, 0.125)
	style.border_color = COLOURS.get(tone, COLOURS[""])
	style.border_width_left = 4
	style.content_margin_left = 11.0
	style.content_margin_right = 4.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	frame.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	frame.add_child(row)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line := DeskPage.label(text)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = WIDE - 106.0
	words.add_child(line)
	words.add_child(DeskPage.label(date, DeskPage.DIM, 12))
	row.add_child(words)
	var topic := open
	var at: Vector2 = find_place.call(text)
	var go := DeskPage.button("", "target" if at != Vector2.INF else "go", "Show it on the map" if at != Vector2.INF else "Open the page about it", func() -> void:
			if at != Vector2.INF:
				show_requested.emit(at)
			else:
				page_wanted.emit(topic))
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(go)
	if erase.is_valid():
		var away := DeskPage.button("", "x", "Take it off the list", erase)
		away.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(away)
	_rows.add_child(frame)


# ---------------------------------------------------------------- saved games

func pack() -> Dictionary:
	var out := {}
	for topic: String in _news:
		out[topic] = _news[topic].slice(0, MOST_SAVED).duplicate(true)
	return out


func unpack(saved: Dictionary) -> void:
	for topic: String in saved:
		if _news.has(topic):
			_news[topic] = (saved[topic] as Array).duplicate(true)
	_show_counts()
