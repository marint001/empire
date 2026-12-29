## AlertPanel: sets how ready the ground, air and sea forces are (see Alerts), on
## the Forces page of the command bar. One row for each, with a
## button per level. Below: how many units stand guard and how many are in
## reserve, and a button to hand back the units the player gave orders himself.
class_name AlertPanel
extends VBoxContainer

signal level_picked(domain: String, level: Alerts.Level)
signal hand_back_pressed

const DOMAINS := [["land", "Ground"], ["air", "Air"], ["sea", "Sea"]]
## Name on the button, its colour when chosen, and what it means. The first is
## Alerts.Level.NONE, which is -1: see _index().
const LEVELS := [
	["None", Color(0.72, 0.78, 0.82), "Nobody stands guard: every unit rests at its garrison and only fights when the enemy reaches it. The cheapest."],
	["Low", Color(0.45, 0.85, 0.45), "A quarter of the units stand by at their garrisons, the rest are in reserve."],
	["Medium", Color(1.0, 0.85, 0.35), "Half of the units guard the border, the rest are in reserve."],
	["Full", Color(1.0, 0.62, 0.25), "Every unit guards the border. It costs more, and in peace it alarms your neighbours."],
	["Attack", Color(1.0, 0.42, 0.36), "In a war every unit advances and attacks by itself. In peace the same as Full."],
]

## The same for aircraft.
const AIR_LEVELS := [
	"All aircraft stay on the ground until you give them an order. The cheapest.",
	"A quarter of each sort of aircraft stands ready to take off by itself, the rest stay on the ground.",
	"Half of each sort of aircraft stands ready. Scouts patrol, also in peace.",
	"All aircraft stand ready. It costs more, and in peace it alarms your neighbours.",
	"In a war all aircraft also cross the border: they bomb troops and buildings in reach. In peace the same as Full.",
]

## The same for ships.
const SEA_LEVELS := [
	"All ships lie in their harbours. The cheapest.",
	"A quarter of the ships stand by in their harbours and sail out against enemies nearby, the rest are in reserve.",
	"Half of the ships guard your ports at sea, the rest are in reserve.",
	"Every ship guards your ports at sea. It costs more, and in peace it alarms your neighbours.",
	"In a war every ship hunts the enemy's ships and closes the enemy's ports. In peace the same as Full.",
]

var army: Army
var politics: PoliticalMap
var alerts: Alerts
var economy: Economy

var _buttons := {}  # domain -> [Button, one per level]
var _names := {}
var _summary := Label.new()
var _hand_back := Button.new()
var _timer := 0.0


func _ready() -> void:
	var column := self
	var grid := GridContainer.new()
	grid.columns = 1 + LEVELS.size()
	grid.add_theme_constant_override("h_separation", 4)
	column.add_child(grid)
	for pair: Array in DOMAINS:
		var domain: String = pair[0]
		var label := Label.new()
		label.text = pair[1]
		label.custom_minimum_size = Vector2(58, 0)
		label.add_theme_font_size_override("font_size", 14)
		grid.add_child(label)
		_names[domain] = label
		_buttons[domain] = []
		for i in LEVELS.size():
			var button := Button.new()
			button.text = LEVELS[i][0]
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.theme_type_variation = "SmallButton"
			var lit := StyleBoxFlat.new()
			lit.bg_color = LEVELS[i][1]
			lit.set_corner_radius_all(3)
			for state in ["pressed", "hover_pressed"]:
				button.add_theme_stylebox_override(state, lit)
			button.custom_minimum_size = Vector2(50, 26)
			button.pressed.connect(func() -> void:
					level_picked.emit(domain, (i + Alerts.Level.NONE) as Alerts.Level)
					refresh())
			grid.add_child(button)
			_buttons[domain].append(button)
	_summary.add_theme_font_size_override("font_size", 13)
	_summary.add_theme_color_override("font_color", Color(0.663, 0.678, 0.576))
	column.add_child(_summary)
	_hand_back.focus_mode = Control.FOCUS_NONE
	_hand_back.add_theme_font_size_override("font_size", 13)
	_hand_back.tooltip_text = "Units you gave an order or a stance ignore the alert level. This hands them all back to it."
	_hand_back.pressed.connect(func() -> void:
			hand_back_pressed.emit()
			refresh())
	column.add_child(_hand_back)


## What a level means for ground forces, aircraft or ships.
static func meaning(domain: String, level: Alerts.Level) -> String:
	return AIR_LEVELS[_index(level)] if domain == "air" else SEA_LEVELS[_index(level)] if domain == "sea" else LEVELS[_index(level)][2]


static func level_name(level: Alerts.Level) -> String:
	return LEVELS[_index(level)][0]


## The place of a level in the lists above, and of its button.
static func _index(level: Alerts.Level) -> int:
	return level - Alerts.Level.NONE


func _process(delta: float) -> void:
	_timer -= delta
	if visible and army != null and _timer <= 0.0:
		_timer = 0.3
		refresh()


func refresh() -> void:
	var have := {"land": 0, "air": 0, "sea": 0}
	var field := army.sync()
	var tally := field.tally(army.player)
	for i in range(0, tally.size(), 2):
		have[tally[i].domain] += tally[i + 1]
	var ready := field.readiness(army.player)
	var in_reserve := ready[0]
	var own_orders := ready[1]
	var total: int = have.land + have.air + have.sea
	for pair: Array in DOMAINS:
		var domain: String = pair[0]
		var now := _index(politics.countries[army.player].alert[domain])
		var none: bool = have[domain] == 0
		(_names[domain] as Label).modulate.a = 0.45 if none else 1.0
		for i in LEVELS.size():
			var button: Button = _buttons[domain][i]
			button.disabled = none
			button.set_pressed_no_signal(i == now and not none)
			button.tooltip_text = "You have no %s units yet" % String(pair[1]).to_lower() if none \
					else "%s\nUpkeep of these units: %d%%" % [
							meaning(domain, (i + Alerts.Level.NONE) as Alerts.Level),
							roundi(economy.alert_upkeep((i + Alerts.Level.NONE) as Alerts.Level) * 100.0)]
	# Those the player put in reserve himself are in reserve too.
	var by_wish := 0
	if own_orders > 0:
		for u in army.of_side(army.player):
			if u.by_hand and not u.player_order and u.stance == Unit.Stance.RESERVE and u.mobile and u.alive:
				by_wish += 1
	_summary.text = "%d ready · %d in reserve%s" % [total - in_reserve - own_orders, in_reserve + by_wish,
			" (%d by your order)" % by_wish if by_wish > 0 else ""]
	_hand_back.visible = own_orders > 0
	_hand_back.text = "%d on your own orders: hand back" % own_orders
