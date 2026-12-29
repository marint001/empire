## GameMenu: the menu in the middle of the screen (Esc or the Menu button):
## go on, save, load, settings, back to the start screen, or quit. The start
## screen uses its Load and Settings pages too. Main does the actual work; the
## clock stands still while the menu is open.
class_name GameMenu
extends ColorRect

signal opened
signal closed
signal save_requested(title: String)
signal load_requested(header: Dictionary)
signal leave_requested
## The player switches sandbox mode on in this game.
signal sandbox_requested
signal quit_requested

const DIM := Color(0.663, 0.678, 0.576)
const WARN := Color(1.0, 0.72, 0.26)
const BAD := Color(1.0, 0.5, 0.42)

## Set by Main: the name suggested for a new save.
var suggested := ""
## Set by Main: header -> why that game cannot be loaded ("" if it can).
var why_not: Callable
## Set by Main: is this game a sandbox game?
var is_sandbox := false

var _title := Label.new()
var _note := Label.new()
var _content := VBoxContainer.new()
# Opened from the start screen: there is no game to go back to.
var _from_start := false


func _ready() -> void:
	color = Color(0, 0, 0, 0.55)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # the map behind it gets no clicks
	visible = false
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(middle)
	var panel := PanelContainer.new()
	panel.theme_type_variation = "WindowPanel"
	middle.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	_title.add_theme_font_size_override("font_size", 24)
	_title.add_theme_color_override("font_color", WARN)
	column.add_child(_title)
	_note.add_theme_font_size_override("font_size", 14)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_note)
	_content.add_theme_constant_override("separation", 8)
	column.add_child(_content)


## Open the menu on a page: "menu", "save", "load" or "settings".
func open(page := "menu", from_start := false) -> void:
	_from_start = from_start
	if not visible:
		visible = true
		opened.emit()
	_show(page)


func close() -> void:
	if visible:
		visible = false
		closed.emit()


## Esc: one page back, and from the first page back to the game.
func back() -> void:
	if _title.text == "Menu" or _from_start:
		close()
	else:
		_show("menu")


## Say something under the title, for example why saving failed.
func say(text: String, colour := DIM) -> void:
	_note.text = text
	_note.visible = text != ""
	_note.add_theme_color_override("font_color", colour)


func _show(page: String) -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	say("")
	match page:
		"menu":
			_title.text = "Menu"
			_add_wide("Continue", close)
			_add_wide("Save game", _show.bind("save"))
			_add_wide("Load game", _show.bind("load"))
			_add_wide("Settings", _show.bind("settings"))
			if not is_sandbox:
				_add_wide("Sandbox mode…", _show.bind("sandbox"))
			_add_wide("Main menu", func() -> void: leave_requested.emit())
			_add_wide("Quit", func() -> void: quit_requested.emit())
			say("Leaving saves the game by itself, under \"%s\"." % SaveGame.AUTOSAVE_NAME)
		"save":
			_title.text = "Save game"
			_save_page()
		"load":
			_title.text = "Load game"
			_list_page(false)
		"sandbox":
			_title.text = "Sandbox mode"
			say("You can put units on the map, give money, goods and technologies, change land, wars, people and rules, for every country. The game is marked as a sandbox game in your saves from then on.")
			_add_wide("Switch it on", func() -> void: sandbox_requested.emit())
		"settings":
			_title.text = "Settings"
			_settings_page()
	if page != "menu":
		_add_wide("Back", back)


func _save_page() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title := LineEdit.new()
	title.text = suggested
	title.max_length = 60
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	row.add_child(title)
	var save := _button("Save", func() -> void: pass)
	save.custom_minimum_size = Vector2(130, 38)
	row.add_child(save)
	# A name that is taken needs a second click.
	var sure := [""]
	var try := func() -> void:
		var path := SaveGame.path_for(title.text)
		if path == "":
			say("Type a name first.", WARN)
		elif FileAccess.file_exists(path) and sure[0] != path:
			sure[0] = path
			save.text = "Replace it?"
			say("There is a saved game with this name.", WARN)
		else:
			save_requested.emit(title.text.strip_edges())
	save.pressed.connect(try)
	title.text_submitted.connect(func(_text: String) -> void: try.call())
	title.text_changed.connect(func(_text: String) -> void:
			sure[0] = ""
			save.text = "Save")
	_content.add_child(row)
	_list_page(true)
	title.grab_focus()
	title.select_all()


## The saved games, to load one, or (saving) to replace one.
func _list_page(saving: bool) -> void:
	var games := SaveGame.list()
	if saving:
		games = games.filter(func(header: Dictionary) -> bool: return not header.auto)
	if games.is_empty():
		if not saving:
			_content.add_child(_label("There are no saved games yet.", DIM))
		return
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(760, clampf(games.size() * 62.0, 62.0, 480.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)
	for header in games:
		rows.add_child(_game_row(header, saving))


func _game_row(header: Dictionary, saving: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.custom_minimum_size = Vector2(0, 54)
	var refused: String = why_not.call(header)
	if refused == "":
		var flag := TextureRect.new()
		flag.texture = Flags.of(Atlas.who(header.get("map_id", MapPlan.USUAL), header.get("start", "1900"), header.country))
		flag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(flag)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	var name_label := _label(header.title)
	name_label.clip_text = true
	words.add_child(name_label)
	words.add_child(_label(refused if refused != "" else "%s · %s · saved %s%s" % [
			header.country_name, header.date, _when(header.saved_at), " · sandbox" if header.get("sandbox", false) else ""], BAD if refused != "" else DIM, 13))
	row.add_child(words)
	if saving:
		row.add_child(_sure_button("Replace", "Sure?", func() -> void: save_requested.emit(header.title)))
	else:
		var load_it := _button("Load", func() -> void: load_requested.emit(header))
		load_it.disabled = refused != ""
		load_it.custom_minimum_size = Vector2(90, 0)
		load_it.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(load_it)
		row.add_child(_sure_button("Delete", "Sure?", func() -> void:
				DirAccess.remove_absolute(header.path)
				_show("load")))
	return row


## When a game was saved, in the player's own time: "25 Dec 2026, 14:03".
static func _when(unix: float) -> String:
	var offset: int = Time.get_time_zone_from_system().bias * 60
	var d := Time.get_datetime_dict_from_unix_time(int(unix) + offset)
	return "%d %s %d, %02d:%02d" % [d.day, GameClock.MONTH_NAMES[d.month - 1], d.year, d.hour, d.minute]


func _settings_page() -> void:
	var full := TickBox.new()
	full.text = "Full screen"
	full.set_pressed_no_signal(GameSettings.fullscreen)
	full.disabled = not GameSettings.can_go_fullscreen()
	if full.disabled:
		full.tooltip_text = "Not while the game runs inside the Godot editor's Game tab"
	full.toggled.connect(GameSettings.set_fullscreen)
	_content.add_child(full)
	var fps := TickBox.new()
	fps.text = "Show frames per second (F10)"
	fps.set_pressed_no_signal(GameSettings.show_fps)
	fps.toggled.connect(GameSettings.set_show_fps)
	_content.add_child(fps)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_label("Save by itself"))
	var choice := OptionButton.new()
	choice.focus_mode = Control.FOCUS_NONE
	for minutes: int in GameSettings.AUTOSAVE_CHOICES:
		choice.add_item("every %d minutes of play" % minutes if minutes > 0 else "only when leaving")
	choice.select(GameSettings.AUTOSAVE_CHOICES.find(GameSettings.autosave_minutes))
	choice.item_selected.connect(func(i: int) -> void: GameSettings.set_autosave(GameSettings.AUTOSAVE_CHOICES[i]))
	row.add_child(choice)
	_content.add_child(row)
	_content.add_child(_label("The last %d automatic saves are kept." % SaveGame.AUTOSAVES, DIM, 13))
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_label("In big wars, prefer"))
	var budget := OptionButton.new()
	budget.focus_mode = Control.FOCUS_NONE
	for ms: int in GameSettings.BUDGET_CHOICES:
		budget.add_item(GameSettings.BUDGET_CHOICES[ms])
	budget.select(GameSettings.BUDGET_CHOICES.keys().find(GameSettings.frame_budget))
	budget.item_selected.connect(func(i: int) -> void: GameSettings.set_frame_budget(GameSettings.BUDGET_CHOICES.keys()[i]))
	row.add_child(budget)
	_content.add_child(row)
	_content.add_child(_label("Only from 50× on, when the computer cannot keep up.", DIM, 13))


func _add_wide(text: String, action: Callable) -> void:
	var button := _button(text, action)
	button.custom_minimum_size = Vector2(320, 42)
	_content.add_child(button)


## A button that does something you cannot undo: it asks for a second click.
func _sure_button(text: String, question: String, action: Callable) -> Button:
	var button := _button(text, func() -> void: pass)
	button.custom_minimum_size = Vector2(90, 0)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(func() -> void:
			if button.text == question:
				action.call()
			else:
				button.text = question)
	button.mouse_exited.connect(func() -> void: button.text = text)
	return button


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 17)
	button.pressed.connect(action)
	return button


func _label(text: String, colour := Color.WHITE, size_of_text := 16) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_of_text)
	label.add_theme_color_override("font_color", colour)
	return label
