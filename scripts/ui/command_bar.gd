## CommandBar: everything the player commands, in one place along the bottom of
## the screen: the mini map on the left, a row of tabs (one for each department),
## and under the tabs the page of the department (see scripts/ui/desk/).
##
## What is selected on the map has a page too: units take the place of the Forces
## page, a town or building that of the Land page, and it opens by itself.
##
## The bar can be hidden (the button at the right end, Tab, or a click on the tab
## that is open): then only the row of tabs is left. While a big window is open it
## makes room by itself (tuck).
class_name CommandBar
extends Control

signal tab_opened(id: String)
## The bar went down or came up.
signal moved
## A click on this tab does something else than open a page.
signal tool_wanted(id: String)

const TABS_HIGH := 37.0
const PAGE_HIGH := 196.0
## Page, icon, name, what is there.
const TABS := [
	["land", "globe", "Land", "The place under the mouse or the one you clicked, and your country"],
	["state", "state", "State", "Government, stability, wars and allies"],
	["money", "coin", "Money", "Income, taxes and spending"],
	["goods", "crate", "Goods", "What is in store, made and used"],
	["research", "flask", "Research", "What your research centres work on"],
	["build", "factory", "Build", "New buildings, railways and roads, and what is under construction"],
	["forces", "shield", "Forces", "Alert levels and units; with units selected, their orders"],
	["zones", "zones", "Battle zones", "Theaters and battle zones: what your generals do there (Z)"],
	["sandbox", "wand", "Sandbox", "Put units on the map, give money, change countries... (C)"],
]

## Id -> Button.
var tabs := {}
## Id -> page.
var pages := {}
## The page that is open.
var open := "land"
## Hidden by the player.
var folded := false
var fold_button := Button.new()
## What is under the mouse, in the row of tabs.
var hover := Label.new()

# Hidden while a big window is open.
var _tucked := false
var _strip := PanelContainer.new()
var _body := PanelContainer.new()
var _map_box := PanelContainer.new()
var _selection: Control
# Where what is selected is shown ("" if nothing is), and the page before that.
var _selection_tab := ""
var _before := ""
var _timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_strip.theme_type_variation = "TabsPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	_strip.add_child(row)
	for tab: Array in TABS:
		var button := Button.new()
		button.text = tab[2]
		button.tooltip_text = tab[3]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.theme_type_variation = "TabButton"
		Icons.put_on(button, tab[1], 19)
		button.pressed.connect(_on_tab.bind(tab[0]))
		row.add_child(button)
		tabs[tab[0]] = button
	hover.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hover.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hover.clip_text = true
	hover.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hover.theme_type_variation = "DimLabel"
	row.add_child(hover)
	var gap := Control.new()
	gap.custom_minimum_size.x = 12.0
	row.add_child(gap)
	fold_button.focus_mode = Control.FOCUS_NONE
	fold_button.theme_type_variation = "TabButton"
	fold_button.pressed.connect(func() -> void: fold(not is_down()))
	row.add_child(fold_button)
	_body.theme_type_variation = "DeskPanel"
	_map_box.theme_type_variation = "TabsPanel"
	for panel: Control in [_body, _map_box, _strip]:
		add_child(panel)
	resized.connect(_layout)
	_show()


## The mini map and its buttons.
func set_map(box: Control) -> void:
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 7)
	margin.add_child(box)
	_map_box.add_child(margin)
	_layout()


func add_page(id: String, page: Control) -> void:
	pages[id] = page
	page.visible = id == open
	_body.add_child(page)


## The page of what is selected. It says itself what that is.
func set_selection(panel: SelectionPanel) -> void:
	_selection = panel
	_body.add_child(panel)
	panel.shown.connect(_on_selection)


func _on_tab(id: String) -> void:
	if id == "sandbox":
		tool_wanted.emit(id)
	elif id == open and not is_down():
		fold(true)
	else:
		show_tab(id)


## Open a page (and bring the bar up).
func show_tab(id: String) -> void:
	_before = ""
	folded = false
	_tucked = false
	_open(id)


func _open(id: String) -> void:
	open = id
	_show()
	tab_opened.emit(id)
	moved.emit()


## Back to the page that was open before what is selected, or to Land.
func leave_tab(id: String) -> void:
	if open == id:
		_open("land" if id != "land" else "forces")


## Something was selected on the map (tab: where it is shown), or nothing is.
func _on_selection(tab: String) -> void:
	if tab == _selection_tab:
		return
	var was := _selection_tab
	_selection_tab = tab
	if tab != "":
		if open != tab:
			if was == "" or open != was:
				_before = open
			_open(tab)
			return
	elif open == was and _before != "":
		var back := _before
		_before = ""
		_open(back)
		return
	_show()


## Hide the bar, or bring it up again.
func fold(on: bool) -> void:
	folded = on
	_tucked = false
	_show()
	moved.emit()


## Make room for a big window.
func tuck(on: bool) -> void:
	if on != _tucked:
		_tucked = on
		_show()
		moved.emit()


func is_down() -> bool:
	return folded or _tucked


## How much of the screen it covers, from the bottom.
func covers() -> float:
	return TABS_HIGH if is_down() else TABS_HIGH + PAGE_HIGH


func _show() -> void:
	for id: String in pages:
		(pages[id] as Control).visible = id == open and id != _selection_tab
	if _selection != null:
		_selection.visible = _selection_tab != "" and _selection_tab == open
	for id: String in tabs:
		if id != "sandbox":
			(tabs[id] as Button).set_pressed_no_signal(id == open and not is_down())
	_body.visible = not is_down()
	_map_box.visible = not is_down()
	fold_button.text = "Show" if is_down() else "Hide"
	Icons.put_on(fold_button, "up" if is_down() else "down", 16)
	fold_button.tooltip_text = "Bring the command bar up (Tab)" if is_down() else "Hide the command bar, to see more of the map (Tab)"
	_layout()
	refresh()


func _layout() -> void:
	var top := size.y - covers()
	var left := 0.0 if is_down() else _map_box.get_combined_minimum_size().x
	_map_box.position = Vector2(0, top)
	_map_box.size = Vector2(left, covers())
	_strip.position = Vector2(left, top)
	_strip.size = Vector2(size.x - left, TABS_HIGH)
	_body.position = Vector2(left, top + TABS_HIGH)
	_body.size = Vector2(size.x - left, PAGE_HIGH)


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		refresh()


## Bring the numbers of the open page up to date.
func refresh() -> void:
	_timer = 0.4
	var page: Control = pages.get(open)
	if page is DeskPage and is_visible_in_tree() and page.is_visible_in_tree():
		(page as DeskPage).refresh()
