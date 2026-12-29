## ForcesBar: the buttons that select units by type, on the Forces page of the
## command bar. First everything on the ground, in the air and at sea, then one
## button for each model the player has ("Infantry 3"). A click selects them all;
## Shift adds them to what is selected already.
##
## It also makes the order buttons (`orders`), which SelectionPanel shows beside the
## player's selected units: what they do by themselves (their stance: Hold, Defend,
## Attack or Reserve), and a few other orders.
class_name ForcesBar
extends VBoxContainer

## The player asked for these units.
signal picked(units: Array[Unit], adding: bool)
## The player chose a stance for the selected units.
signal stance_picked(stance: Unit.Stance)
## The player hands the selected units back to the alert level.
signal alert_picked
## The selected units stop where they are.
signal halt_wanted
## Select all units like the selected one.
signal alike_wanted
## Go to the selected units on the map.
signal show_wanted

## Stance, name on the button, and what it means (for aircraft: AIR_STANCES).
const STANCES := [
	[Unit.Stance.HOLD, "Hold", "Only your orders: they stay put and fire at enemies in range."],
	[Unit.Stance.DEFEND, "Defend", "They attack invaders near their post, fall back to recover when badly hurt, and help units that call for backup."],
	[Unit.Stance.ATTACK, "Attack", "Like Defend, and at war they march on the nearest enemy units and cities by themselves."],
	[Unit.Stance.RESERVE, "Reserve", "They go back to their garrison and wait there. They are the first to go when another unit calls for backup, also from far away. Send them somewhere, and they wait there instead."],
]

const AIR_STANCES := {
	Unit.Stance.HOLD: "Aircraft: only your orders. They stay at their airfield.",
	Unit.Stance.DEFEND: "Aircraft: at war, fighters rise against enemy aircraft over your land, bombers hit enemy troops there, and scouts watch the front.",
	Unit.Stance.ATTACK: "Aircraft: like Defend, and they also cross the border to bomb troops and buildings in reach.",
	Unit.Stance.RESERVE: "Aircraft: they fly back to their airfield and stay there, ready for your orders.",
}

const SEA_STANCES := {
	Unit.Stance.HOLD: "Ships: only your orders. They stay where they are and fire at enemies in range.",
	Unit.Stance.DEFEND: "Ships: at war they attack enemy ships near their post. Hurt or empty ones sail to a harbour first, and come back.",
	Unit.Stance.ATTACK: "Ships: at war they hunt enemy ships and close enemy ports: nothing gets in or out there, and your troops can land.",
	Unit.Stance.RESERVE: "Ships: they lie in their harbour until you send them out.",
}

## More models than this, and they are put together by line.
const MOST_MODELS := 12
const LINES := {"infantry": "Infantry", "cavalry": "Cavalry", "artillery": "Artillery", "tank": "Tanks", "airdef": "Air defence",
		"missile": "Ballistic missiles", "cruise": "Cruise missiles", "radar": "Radar",
		"recon": "Scouts", "fighter": "Fighters", "bomber": "Bombers",
		"battleship": "Battleships and cruisers", "destroyer": "Destroyers", "submarine": "Submarines", "carrier": "Aircraft carriers", "gunboat": "Gunboats"}

const DOMAINS := [["land", "Ground"], ["air", "Air"], ["sea", "Sea"]]

var army: Army
var politics: PoliticalMap

## The order buttons.
var orders := VBoxContainer.new()

var _row := HFlowContainer.new()
var _domains := HBoxContainer.new()
var _stance_row := GridContainer.new()
var _stance_buttons := {}
var _follow := Button.new()
var _selected: Array[Unit] = []
var _timer := 0.0
# What the buttons show now, to rebuild them only when it changes.
var _shown := ""


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	add_child(_domains)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_row)
	orders.add_child(DeskPage.heading("Orders: right-click on the map to march or attack"))
	orders.add_child(_stance_row)
	_stance_row.columns = 4
	_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for entry: Array in [[Unit.Stance.ATTACK, "target"], [Unit.Stance.DEFEND, "shield"], [Unit.Stance.HOLD, "stop"], [Unit.Stance.RESERVE, "home"]]:
		var stance: Array = STANCES.filter(func(one: Array) -> bool: return one[0] == entry[0])[0]
		var button := _order(stance[1], entry[1], "%s\n%s\n%s\nYour orders always come first. T changes it too." % [stance[2], AIR_STANCES[entry[0]], SEA_STANCES[entry[0]]],
				func() -> void: stance_picked.emit(entry[0]))
		button.toggle_mode = true
		_stance_buttons[entry[0]] = button
	_order("Halt", "pause", "They stop where they are and hold (H). Aircraft fly home.", func() -> void: halt_wanted.emit())
	_follow = _order("Follow alert", "bell", "They do what the alert level says. An order or a stance from you takes them out of it.", func() -> void: alert_picked.emit())
	_follow.toggle_mode = true
	_order("All alike", "group", "Select all units of this type (or double-click one on the map)", func() -> void: alike_wanted.emit())
	_order("Show", "eye", "Go to them on the map", func() -> void: show_wanted.emit())


## A big button with a picture over its name.
func _order(text: String, icon: String, hint: String, action: Callable) -> Button:
	var button := DeskPage.button(text, icon, hint, action)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", 24)
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size = Vector2(76, 0)
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(button)
	return button


## Show the stance buttons for these units (none: hide them).
func show_selection(units: Array[Unit]) -> void:
	_selected = []
	for u in units:
		if u.side == army.player and u.mobile:
			_selected.append(u)
	_stance_row.visible = not _selected.is_empty()
	_show_stance()


## The stance all selected units share, or -1 if they differ.
func shared_stance() -> int:
	var out := -1
	for u in _selected:
		if out >= 0 and u.stance != out:
			return -1
		out = u.stance
	return out


func _show_stance() -> void:
	var now := shared_stance()
	for stance: int in _stance_buttons:
		(_stance_buttons[stance] as Button).set_pressed_no_signal(stance == now)
	_follow.set_pressed_no_signal(_selected.all(func(u: Unit) -> bool: return not u.by_hand and not u.player_order))


## The name of a stance.
static func stance_name(stance: int) -> String:
	for entry: Array in STANCES:
		if entry[0] == stance:
			return entry[1]
	return ""


## The player's field units of the same model as this one, all over the map.
static func same_model(the_army: Army, u: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	for q in the_army.of_side(u.side):  # (in one country a kind always has the same model)
		if q.kind == u.kind and q.mobile and q.alive:
			out.append(q)
	return out


## The name of a unit's equipment (later there are several models of a kind).
static func model_of(the_army: Army, u: Unit) -> String:
	return "%s:%s" % [u.kind, the_army.equipment_of(u).get("name", "")]


func _process(delta: float) -> void:
	_timer -= delta
	if army == null or not visible or _timer > 0.0:
		return
	_timer = 0.3
	refresh()


func refresh() -> void:
	_show_stance()
	var domains := {"land": 0, "air": 0, "sea": 0}
	var models := {}  # model -> [a unit of it, how many]
	var tally := army.sync().tally(army.player)
	for i in range(0, tally.size(), 2):
		var u: Unit = tally[i]
		domains[u.domain] += tally[i + 1]
		var model := model_of(army, u)
		if not models.has(model):
			models[model] = [u, 0]
		models[model][1] += tally[i + 1]
	# With many models there is one button for each line instead: "Infantry 8".
	var by_line := models.size() > MOST_MODELS
	if by_line:
		models.clear()
		for i in range(0, tally.size(), 2):
			var u: Unit = tally[i]
			if not models.has(u.line):
				models[u.line] = [u, 0]
			models[u.line][1] += tally[i + 1]
	var now := str(domains)
	for model: String in models:
		now += "%s=%d;" % [model, models[model][1]]
	if now == _shown:
		return
	_shown = now
	for on: Container in [_row, _domains]:
		for child in on.get_children():
			on.remove_child(child)
			child.queue_free()
	for pair: Array in DOMAINS:
		var count: int = domains[pair[0]]
		var button := _button("%s %d" % [pair[1], count], func(adding: bool) -> void:
				_pick(func(u: Unit) -> bool: return u.domain == pair[0], adding), _domains)
		button.disabled = count == 0
		button.tooltip_text = "Select all %s units (Shift: add them)" % String(pair[1]).to_lower() if count > 0 \
				else "You have no %s units yet" % String(pair[1]).to_lower()
	for model: String in models:
		var one: Unit = models[model][0]
		var kind: Dictionary = army.types.kinds[one.kind]
		if by_line:
			var all := _button("%s %d" % [String(LINES.get(model, model)), models[model][1]], func(adding: bool) -> void:
					_pick(func(u: Unit) -> bool: return u.line == model, adding))
			all.tooltip_text = "Select all of them, of every model (Shift: add them). Double-click a unit for its own model only."
			continue
		var button := _button("%s %d" % [kind.get("plural", kind.name), models[model][1]], func(adding: bool) -> void:
				_pick(func(u: Unit) -> bool: return model_of(army, u) == model, adding))
		button.tooltip_text = "%s\nSelect all of them (Shift: add them). Double-clicking a unit does the same." \
				% army.equipment_of(one).get("name", kind.name)


func _pick(wanted: Callable, adding: bool) -> void:
	var out: Array[Unit] = []
	for u in army.of_side(army.player):
		if u.mobile and u.alive and wanted.call(u):
			out.append(u)
	picked.emit(out, adding)


func _button(text: String, action: Callable, on: Container = _row) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = "SmallButton"
	button.pressed.connect(func() -> void: action.call(Input.is_key_pressed(KEY_SHIFT)))
	button.custom_minimum_size = Vector2(124, 30)
	on.add_child(button)
	return button
