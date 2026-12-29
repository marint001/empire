## Chances: how often things happen by themselves (strikes, coups, countries that
## want independence, wars between others). The player chooses this before a game
## begins, and can change it in the sandbox window. The game's choice is in
## Diplomacy.chances: kind -> how many times as often as usual.
class_name Chances

## Name, and how many times as often as usual.
const LEVELS := [["None", 0.0], ["Low", 0.5], ["Medium", 1.0], ["High", 2.0]]
## Id, name, and what it is about.
const KINDS := [
	["strikes", "Strikes", "When the state is shaky, workers strike: less is built and fewer taxes come in for some days"],
	["coups", "Coups and revolutions", "When the state is about to fall, the army or the people throw the government out"],
	["independence", "Independence", "Lands that became countries later ask for independence, or rise when it is refused"],
	["wars", "Wars of others", "How readily computer countries attack each other, and you"],
]


static func usual() -> Dictionary:
	var out := {}
	for kind: Array in KINDS:
		out[kind[0]] = 1.0
	return out


## "Low (50%)".
static func text(times: float) -> String:
	for level: Array in LEVELS:
		if is_equal_approx(level[1], times):
			return "%s (%d%%)" % [level[0], roundi(times * 100.0)]
	return "%d%%" % roundi(times * 100.0)


## The buttons to choose with: one row for each kind. `values` is changed, and
## then `changed` is called.
static func rows(values: Dictionary, changed := Callable()) -> VBoxContainer:
	var out := VBoxContainer.new()
	out.add_theme_constant_override("separation", 4)
	for kind: Array in KINDS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.tooltip_text = kind[2]
		var title := Label.new()
		title.text = kind[1]
		title.tooltip_text = kind[2]
		title.mouse_filter = Control.MOUSE_FILTER_STOP
		title.custom_minimum_size.x = 158.0
		title.add_theme_font_size_override("font_size", 14)
		row.add_child(title)
		var group := ButtonGroup.new()
		for level: Array in LEVELS:
			var button := Button.new()
			button.name = "%s_%s" % [kind[0], level[0]]
			button.text = level[0]
			button.tooltip_text = "Never" if level[1] == 0.0 else "%d%% of the usual chance" % roundi(level[1] * 100.0)
			button.toggle_mode = true
			button.button_group = group
			button.focus_mode = Control.FOCUS_NONE
			button.theme_type_variation = "SmallButton"
			button.custom_minimum_size.x = 62.0
			button.button_pressed = is_equal_approx(float(values.get(kind[0], 1.0)), level[1])
			button.pressed.connect(func() -> void:
					values[kind[0]] = level[1]
					if changed.is_valid():
						changed.call())
			row.add_child(button)
		out.add_child(row)
	return out
