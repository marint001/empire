## DiplomacyPanel: the list of countries, with "Declare war" and "Offer
## peace" buttons (the prototype's diplomacy tab). Opened with the
## Diplomacy button in the top bar or the G key.
class_name DiplomacyPanel
extends PanelContainer

var politics: PoliticalMap
var army: Army
var diplomacy: Diplomacy

var _list: VBoxContainer


func _ready() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.09, 0.1, 0.94)
	box.border_color = Color(0.3, 0.36, 0.4)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(14)
	add_theme_stylebox_override("panel", box)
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
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	column.add_child(_list)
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
	for c in politics.country_list():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_list.add_child(row)
		var swatch := ColorRect.new()
		swatch.color = c.colour
		swatch.custom_minimum_size = Vector2(14, 14)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.custom_minimum_size = Vector2(640, 0)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.text = _describe(c, player)
		row.add_child(text)
		if c.id == player or c.surrendered:
			continue
		var button := Button.new()
		button.custom_minimum_size = Vector2(130, 0)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if politics.at_war(player, c.id):
			button.text = "Accept peace" if diplomacy.peace_offers.has(c.id) else "Offer peace"
			button.pressed.connect(func() -> void:
					diplomacy.offer_peace(c.id)
					refresh())
		else:
			button.text = "Declare war"
			button.add_theme_color_override("font_color", Color(1, 0.55, 0.45))
			button.pressed.connect(func() -> void:
					diplomacy.declare_war(player, c.id)
					refresh())
		row.add_child(button)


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
	var facts := "%d%% of its starting land · %s equipment%s" % [roundi(c.land_share() * 100),
			"Western" if c.bloc == "west" else "Eastern", " · island nation" if c.island else ""]
	var relation := ""
	if c.id != player:
		relation = "[color=#ff7a6b]At war with you[/color]" if politics.at_war(player, c.id) \
				else "[color=#7ddc6b]At peace with you[/color]"
		if diplomacy.peace_offers.has(c.id):
			relation += " · [color=#7ddc6b]offers you peace[/color]"
		elif not politics.at_war(player, c.id):
			relation += " · relations %s" % _relations_text(diplomacy.relations(player, c.id))
		var ratio := diplomacy.power(c.id) / maxf(diplomacy.power(player), 1.0)
		facts += " · army %s" % ("much stronger than yours" if ratio > 1.5 else "stronger than yours" if ratio > 1.1
				else "about as strong as yours" if ratio > 0.9 else "weaker than yours" if ratio > 0.5
				else "much weaker than yours")
	var others := PackedStringArray()
	for o in politics.country_list():
		if o.id != player and o.id != c.id and politics.at_war(c.id, o.id):
			others.append("at war with " + o.name)
	if not others.is_empty():
		relation += (" · " if relation != "" else "") + " · ".join(others)
	if c.weariness > 3.0:
		relation += (" · " if relation != "" else "") + "war-weary"
	return "%s\n[color=#a9b6bc]%s[/color]\n%s" % [title, facts, relation]
