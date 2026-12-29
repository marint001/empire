## GovernmentPanel: how your country is ruled (L, or the Government button): the
## leader, what kind of government it is and does, how firmly the state holds and
## why, the next election and its promise, what parliament would say to a war,
## and changing the government by a reform. The rules are in Governments.
class_name GovernmentPanel
extends PanelContainer

signal said(text: String, tone: String)

const DIM := Color(0.56, 0.64, 0.68)
const GOLD := Color(1.0, 0.77, 0.3)
const GOOD := "7ddc6b"
const BAD := "ff7a6b"
## What a bonus is called, and whether less of it is better.
const EFFECTS := {"research": ["research", false], "train": ["training troops", false], "build": ["building", false],
		"income": ["tax income", false], "upkeep": ["cost of the army", true], "weary": ["war weariness", true]}

var politics: PoliticalMap
var army: Army
var economy: Economy
var governments: Governments
var diplomacy: Diplomacy

var _ruler := RichTextLabel.new()
var _flag := TextureRect.new()
var _state := RichTextLabel.new()
var _firm := ProgressBar.new()
var _why := RichTextLabel.new()
var _votes := RichTextLabel.new()
var _early := Button.new()
var _reform_text := RichTextLabel.new()
var _reforms := VBoxContainer.new()
var _lands := VBoxContainer.new()  # who asks for independence
var _lands_card: Control
var _release_row := HBoxContainer.new()
var _release := OptionButton.new()
var _timer := 0.0
var _shown_lands := "?"
var _shown_reforms := ""


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Government"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Close (L)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	header.add_child(close)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 14)
	column.add_child(halves)
	var left := _half(halves)
	var right := _half(halves)

	var card := _card(left)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	card.add_child(top)
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(_flag)
	_text(top, _ruler)
	_text(card, _state)

	card = _card(right, "How firmly the state holds")
	_firm.custom_minimum_size.y = 22.0
	card.add_child(_firm)
	_text(card, _why)

	card = _card(left, "Elections and parliament")
	_text(card, _votes)
	_early.text = "Hold the election now"
	_early.focus_mode = Control.FOCUS_NONE
	_early.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_early.pressed.connect(func() -> void: _answer(governments.early_election(army.player)))
	card.add_child(_early)

	card = _card(right, "Independence")
	_lands_card = card.get_parent()
	card.add_child(_lands)
	var let := Button.new()
	let.text = "Let it go"
	let.tooltip_text = "It becomes a country of its own, with the towns, people and buildings on its land, and is grateful"
	let.focus_mode = Control.FOCUS_NONE
	let.pressed.connect(func() -> void:
			if _release.selected >= 0:
				diplomacy.new_countries.make(_release.get_selected_id(), army.player)
				refresh())
	_release.focus_mode = Control.FOCUS_NONE
	_release.fit_to_longest_item = false
	_release.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_release_row.add_child(_release)
	_release_row.add_child(let)
	card.add_child(_release_row)

	card = _card(right, "Change the government")
	_text(card, _reform_text)
	_reforms.add_theme_constant_override("separation", 5)
	card.add_child(_reforms)


func _half(on: Container) -> VBoxContainer:
	var out := VBoxContainer.new()
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.add_theme_constant_override("separation", 10)
	on.add_child(out)
	return out


func _card(on: Container, heading := "") -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	on.add_child(card)
	var inside := VBoxContainer.new()
	inside.add_theme_constant_override("separation", 8)
	card.add_child(inside)
	if heading != "":
		var label := Label.new()
		label.text = heading
		label.add_theme_color_override("font_color", GOLD)
		inside.add_child(label)
	return inside


func _text(on: Container, label: RichTextLabel) -> void:
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size.x = 340.0
	on.add_child(label)


func toggle() -> void:
	visible = not visible
	refresh()


func _process(delta: float) -> void:
	_timer -= delta
	if visible and _timer <= 0.0:
		refresh()


func refresh() -> void:
	if not visible or governments == null:
		return
	_timer = 0.5
	var side := army.player
	var c := politics.countries[side]
	var kind := governments.kind(side)
	_flag.texture = Flags.of(c)
	_put(_ruler, "[b]%s[/b], %d years old\nleads %s\n%s" % [c.leader.name, int(c.leader.age), c.name, _traits(c.leader)])
	_put(_state, "[color=#ffc44d][b]%s[/b][/color]\n[color=#a9b6bc]%s[/color]\nTogether with the leader: %s" % [kind.name, kind.text, _effects(side)])

	_firm.value = c.stability
	var heading_to := governments.stability_target(side)
	var lines := PackedStringArray(["%s It is heading for [b]%d[/b]:" % [_firmness(c.stability), roundi(heading_to)]])
	for factor: Array in governments.stability_factors(side):
		if absf(factor[1]) >= 0.5:
			lines.append("   %s  %s" % [_points(factor[1]), factor[0]])
	if c.strike_until > 0:
		lines.append("[color=#%s]Strikes: less is built and fewer taxes come in.[/color]" % BAD)
	_put(_why, "\n".join(lines))
	_put(_votes, _about_votes(c, kind))
	_early.visible = int(kind.elections) > 0
	_show_reforms(c)
	_show_lands()


func _show_lands() -> void:
	var births := diplomacy.new_countries
	var inside := births.inside(army.player)
	var now := "%s %s" % [births.demands, inside.map(func(c: Country) -> int: return c.id)]
	if now == _shown_lands:
		return
	_shown_lands = now
	_lands_card.visible = not inside.is_empty() or not births.demands.is_empty()
	for old in _lands.get_children():
		old.queue_free()
	for id: int in births.demands:
		var c := politics.countries[id]
		var text := RichTextLabel.new()
		_text(_lands, text)
		text.text = "[color=#ffc44d][b]%s[/b] wants to be independent.[/color] No answer in %d days is a no. A no costs stability, and may bring an uprising." % [
				c.name, maxi(0, int(births.demands[id]) - births._day)]
		var row := HBoxContainer.new()
		_lands.add_child(row)
		for choice: Array in [["Agree", true], ["Refuse", false]]:
			var button := Button.new()
			button.text = choice[0]
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(func() -> void:
					births.answer(id, choice[1])
					refresh())
			row.add_child(button)
	_release.clear()
	for c in inside:
		_release.add_icon_item(Flags.of(c), c.name, c.id)
	_release_row.visible = not inside.is_empty()


# Setting the same text again would lay it out again.
func _put(label: RichTextLabel, text: String) -> void:
	if label.text != text:
		label.text = text


func _traits(leader: Dictionary) -> String:
	var out := PackedStringArray()
	for id: String in leader.traits:
		var one: Dictionary = governments.data.traits[id]
		out.append("[color=#ffc44d]%s[/color]: %s" % [one.name, one.text])
	return "\n".join(out)


func _effects(side: int) -> String:
	var out := PackedStringArray()
	for what: String in EFFECTS:
		var value := governments.bonus(side, what)
		if absf(value) >= 0.005:
			out.append("[color=#%s]%s%d%% %s[/color]" % [GOOD if (value > 0.0) != EFFECTS[what][1] else BAD,
					"+" if value > 0.0 else "−", roundi(absf(value) * 100.0), EFFECTS[what][0]])
	var approval := governments.bonus(side, "approval")
	if absf(approval) >= 0.5:
		out.append("[color=#%s]%s%d approval[/color]" % [GOOD if approval > 0.0 else BAD, "+" if approval > 0.0 else "−", roundi(absf(approval))])
	return ", ".join(out) if not out.is_empty() else "nothing special"


func _points(value: float) -> String:
	return "[color=#%s]%s%d[/color]" % [GOOD if value > 0.0 else BAD, "+" if value > 0.0 else "−", roundi(absf(value))]


func _firmness(value: float) -> String:
	if value < float(governments.data.stability.coup):
		return "[color=#%s]The state is falling apart: a coup or a revolution can come any day.[/color]" % BAD
	if value < float(governments.data.stability.strikes):
		return "[color=#%s]Shaky: strikes.[/color]" % BAD
	return "Uneasy." if value < 50.0 else "Calm." if value < 70.0 else "[color=#%s]Rock-solid.[/color]" % GOOD


func _about_votes(c: Country, kind: Dictionary) -> String:
	var lines := PackedStringArray()
	if int(kind.elections) == 0:
		lines.append("Nobody votes here. {0}".format([{"heir": "When the leader dies, an heir follows.",
				"party": "When the leader dies, the party picks the next one.",
				"struggle": "When the leader dies, there will be a struggle for power.", "deputy": "A deputy follows a leader who dies."}[kind.succession]]))
	else:
		var chance := governments.chance_to_win(c.id)
		lines.append("Next election in [b]%s[/b]. Held today, you would win it with a chance of [color=#%s][b]%d%%[/b][/color]: what counts is approval (%d%%)." % [
				_time_text(governments.days_to_election(c.id)), GOOD if chance >= 0.5 else BAD, roundi(chance * 100.0), roundi(economy.of(c.id).approval)])
		lines.append("[color=#a9b6bc]Losing does not end the game: you go on with the new leader, who has promised something.[/color]")
	if not c.promise.is_empty():
		var kept := governments.is_kept(c.id, c.promise)
		var points := governments.promise_points(c.id)
		lines.append("Promised: [b]%s[/b]. [color=#%s]%s[/color]%s" % [governments.promise_text(c.promise), GOOD if kept else BAD,
				"That is so now." if kept else "That is not so yet.",
				" (%s approval)" % _points(points) if points != 0.0 else " It counts in %s." % _time_text(governments.days_to_promise(c.id))])
	if governments.has_parliament(c.id):
		var likely := PackedStringArray()
		for id: int in politics.neighbours[c.id]:
			if not politics.countries[id].surrendered and not politics.at_war(c.id, id):
				likely.append("%s %d%%" % [politics.countries[id].name, roundi(governments.vote(c.id, id) * 100.0)])
		lines.append("Parliament must agree before you attack a country. For a war today: %s. More than half is needed; bad relations, approval and strength win votes." % (
				", ".join(likely.slice(0, 6)) if not likely.is_empty() else "no neighbours to vote on"))
	else:
		lines.append("No parliament: you can declare war whenever you like.")
	return "\n".join(lines)


func _time_text(days: int) -> String:
	return "%d days" % days if days < 90 else "%d months" % roundi(days / 30.4) if days < 700 else "%.1f years" % (days / 365.0)


func _show_reforms(c: Country) -> void:
	var text := ""
	if c.reform.is_empty():
		text = "[color=#a9b6bc]A reform takes %d days, costs %d stability at once and shakes the state until it is done. It needs a stability of %d.[/color]" % [
				governments.reform_days(c.id), int(governments.data.stability.reform), int(governments.data.reform_least)]
	else:
		text = "Becoming: [b]%s[/b], in %d days." % [governments.data.governments[c.reform.to].name, c.reform.days]
	_put(_reform_text, text)
	var now := "%d %s %s" % [c.id, c.government, c.reform.get("to", "")]
	if now == _shown_reforms:
		return
	_shown_reforms = now
	for old in _reforms.get_children():
		old.queue_free()
	if not c.reform.is_empty():
		_reform_button("Give the reform up", "What it has cost is lost", func() -> void:
				governments.stop_reform(c.id)
				refresh())
		return
	for to: String in governments.reforms(c.id):
		var kind: Dictionary = governments.data.governments[to]
		_reform_button("Become: %s" % kind.name, kind.text, func() -> void: _answer(governments.start_reform(c.id, to)))


func _reform_button(text: String, hint: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	_reforms.add_child(button)


func _answer(failed: String) -> void:
	if failed != "":
		said.emit(failed, "warn")
	refresh()
