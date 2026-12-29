## DiplomacyPanel: the list of countries, with "Declare war" and "Offer
## peace" buttons. Opened with the Diplomacy button in the top bar or the G key.
##
## The Earth has up to 173 countries: a box to search in and buttons (neighbours,
## at war, friends, enemies, all) choose which are shown, never more than
## MOST_ROWS at once.
class_name DiplomacyPanel
extends PanelContainer

signal said(text: String, tone: String)

const MOST_ROWS := 40
const SHOWS := {"near": "Neighbours", "war": "At war", "friends": "Allies and friends", "enemies": "Hostile", "all": "All"}

## Which countries are listed (one of SHOWS).
var show := ""

var politics: PoliticalMap
var army: Army
var diplomacy: Diplomacy

var _list: VBoxContainer
var _search := LineEdit.new()
var _shows := {}  # one of SHOWS -> its button
var _scroll := ScrollContainer.new()


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Diplomacy"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Close (G)"
	close.pressed.connect(func() -> void: visible = false)
	header.add_child(close)
	var choice := HBoxContainer.new()
	column.add_child(choice)
	var group := ButtonGroup.new()
	for id: String in SHOWS:
		var button := Button.new()
		button.text = SHOWS[id]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void:
				show = id
				_search.text = ""
				refresh())
		choice.add_child(button)
		_shows[id] = button
	_search.placeholder_text = "Search a country"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_text: String) -> void: refresh())
	choice.add_child(_search)
	_scroll.custom_minimum_size.y = 560.0
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inside := MarginContainer.new()
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.add_theme_constant_override("margin_right", 14)
	_scroll.add_child(inside)
	inside.add_child(_list)
	var hint := Label.new()
	hint.text = "A hostile neighbour with a stronger army may attack you, above all while you are busy with another war.\nPeace is accepted more readily by a country that has lost land or many troops."
	hint.add_theme_color_override("font_color", Color(0.56, 0.64, 0.68))
	hint.add_theme_font_size_override("font_size", 13)
	column.add_child(hint)
	visible = false


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


## Rebuild the rows (call when wars change).
func refresh() -> void:
	if not visible or politics == null:
		return
	for child in _list.get_children():
		child.queue_free()
	var player := army.player
	if show == "":
		show = "all" if politics.country_list().size() <= 12 else "near"
	for id: String in _shows:
		_shows[id].set_pressed_no_signal(id == show and _search.text == "")
	var chosen := _chosen()
	if chosen.size() > MOST_ROWS or chosen.size() < 2:
		var note := Label.new()
		note.text = "%d of %d countries: search for the others by name." % [MOST_ROWS, chosen.size()] if chosen.size() > 1 else "No other country like that."
		note.add_theme_color_override("font_color", Color(0.56, 0.64, 0.68))
		_list.add_child(note)
	for c: Country in chosen.slice(0, MOST_ROWS):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_list.add_child(row)
		var swatch := TextureRect.new()
		swatch.texture = Flags.of(c)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.custom_minimum_size = Vector2(620, 0)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.text = _describe(c, player)
		row.add_child(text)
		if c.id == player or c.surrendered:
			continue
		var buttons := VBoxContainer.new()
		buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(buttons)
		_add_alliance(buttons, c)
		if diplomacy.alliances.allied(player, c.id):
			continue
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(150, 0)
		if politics.at_war(player, c.id):
			button.text = "Accept peace" if diplomacy.peace_offers.has(c.id) else "Offer peace"
			button.pressed.connect(func() -> void:
					diplomacy.offer_peace(c.id)
					refresh())
		else:
			var rules := diplomacy.governments
			button.text = "Declare war"
			if rules.has_parliament(player):
				button.text = "Ask parliament\n(%d%% for war)" % roundi(rules.vote(player, c.id) * 100.0)
				button.tooltip_text = "Parliament must agree with more than half. Bad relations, high approval and a strong army win votes.\nIf it refuses, it will not hear of another war for %d days." % int(rules.data.refused_days)
			button.add_theme_color_override("font_color", Color(1, 0.55, 0.45))
			button.pressed.connect(func() -> void:
					var refused := rules.ask_for_war(player, c.id)
					if refused == "":
						diplomacy.declare_war(player, c.id)
					else:
						said.emit(refused, "warn")
					refresh())
		buttons.add_child(button)


## Offering and ending an alliance, and an ally's call for help.
func _add_alliance(on: Container, c: Country) -> void:
	var alliances := diplomacy.alliances
	var player := army.player
	var add := func(text: String, hint: String, action: Callable) -> void:
		var button := Button.new()
		button.text = text
		button.tooltip_text = hint
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(150, 0)
		button.pressed.connect(func() -> void:
				action.call()
				refresh())
		on.add_child(button)
	if alliances.calls.has(c.id):
		var call: Dictionary = alliances.calls[c.id]
		var enemy := politics.countries[call.enemy].name
		add.call("Join the war", "You are at war with %s and everybody who fights beside it" % enemy, alliances.answer.bind(c.id, true))
		add.call("Refuse", "The alliance ends, and relations suffer badly" if call.attacked else "It began this war itself: relations suffer a little", alliances.answer.bind(c.id, false))
	elif alliances.allied(player, c.id):
		add.call("End the alliance", "Relations drop. Until then you cannot attack each other.", alliances.leave.bind(c.id))
	elif not politics.at_war(player, c.id):
		var why := alliances.objection(player, c.id)
		add.call("Offer alliance", why if why != "" else "It would agree. Whoever attacks one of you is at war with both, and in a war together troops and supplies pass through each other's land.", func() -> void:
				var refused := alliances.offer(c.id)
				if refused != "":
					said.emit(refused, "warn"))


## Your own country, and the others that are asked for, the biggest economies first.
func _chosen() -> Array[Country]:
	var player := army.player
	var wanted := _search.text.strip_edges()
	var out: Array[Country] = []
	for c in politics.country_list():
		if c.id == player:
			continue
		var relation := diplomacy.relations(player, c.id)
		var war := politics.at_war(player, c.id)
		if c.name.containsn(wanted) if wanted != "" else show == "all" or (show == "near" and (c.id in politics.neighbours[player] or war or diplomacy.alliances.calls.has(c.id))) \
				or (show == "war" and war) or (show == "friends" and (relation > 10.0 or diplomacy.alliances.allied(player, c.id)) and not war) or (show == "enemies" and (war or relation <= -20.0)):
			out.append(c)
	if MapPlan.is_earth():
		out.sort_custom(func(a: Country, b: Country) -> bool: return politics.people_at_start[a.id] * a.wealth > politics.people_at_start[b.id] * b.wealth)
	out.push_front(politics.countries[player])
	return out


func _relations_text(value: float) -> String:
	if value > 40.0:
		return "[color=#7ddc6b]friendly[/color]"
	if value > 10.0:
		return "good"
	if value > -20.0:
		return "neutral"
	if value > -45.0:
		return "[color=#ffc44d]tense[/color]"
	return "[color=#ff7a6b]hostile[/color]"


func _describe(c: Country, player: int) -> String:
	var title := "[b]%s[/b]%s" % [c.name, " (you)" if c.id == player else ""]
	if c.surrendered:
		return title + "\n[color=#8fa3ad]Surrendered[/color]"
	var facts := "%s under %s · " % [diplomacy.governments.kind(c.id).name, c.leader.name] if c.government != "" else ""
	facts += "%d%% of its starting land · %s equipment%s" % [roundi(c.land_share() * 100),
			"Western" if c.bloc == "west" else "Eastern", " · island nation" if c.island else ""]
	var relation := ""
	if c.id != player:
		relation = "[color=#ff7a6b]At war with you[/color]" if politics.at_war(player, c.id) \
				else "[color=#7ddc6b][b]Your ally[/b][/color]" if diplomacy.alliances.allied(player, c.id) else "[color=#7ddc6b]At peace with you[/color]"
		if diplomacy.alliances.calls.has(c.id):
			relation += " · [color=#ffc44d]asks for your help against %s[/color]" % politics.countries[diplomacy.alliances.calls[c.id].enemy].name
		if diplomacy.peace_offers.has(c.id):
			relation += " · [color=#7ddc6b]offers you peace[/color]"
		elif not politics.at_war(player, c.id):
			relation += " · relations %s" % _relations_text(diplomacy.relations(player, c.id))
		var ratio := diplomacy.power(c.id) / maxf(diplomacy.power(player), 1.0)
		facts += " · army %s" % ("much stronger than yours" if ratio > 1.5 else "stronger than yours" if ratio > 1.1
				else "about as strong as yours" if ratio > 0.9 else "weaker than yours" if ratio > 0.5
				else "much weaker than yours")
	if c.stability < 35.0 and c.government != "":
		facts += " · [color=#ffc44d]unrest[/color]"
	var others := PackedStringArray()
	for o in politics.country_list():
		if o.id != player and o.id != c.id and politics.at_war(c.id, o.id):
			others.append(o.name)
	if not others.is_empty():
		relation += (" · " if relation != "" else "") + "at war with " + ", ".join(others.slice(0, 5)) \
				+ (" and %d more" % (others.size() - 5) if others.size() > 5 else "")
	var friends := diplomacy.alliances.allies_of(c.id).filter(func(id: int) -> bool: return id != player)
	if not friends.is_empty():
		relation += (" · " if relation != "" else "") + "allied with " + ", ".join(friends.slice(0, 4).map(func(id: int) -> String: return politics.countries[id].name)) \
				+ (" and %d more" % (friends.size() - 4) if friends.size() > 4 else "")
	if c.weariness > 3.0:
		relation += (" · " if relation != "" else "") + "war-weary"
	return "%s\n[color=#a9b6bc]%s[/color]\n%s" % [title, facts, relation]
