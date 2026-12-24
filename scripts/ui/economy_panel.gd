## EconomyPanel: the player's economy window (the prototype's economy tab),
## opened with the Economy button in the top bar or the E key. Four tabs:
##   Overview            money, people and the daily budget
##   Taxes & spending    sliders, with what each brings in or costs per day
##   Goods               stocks, what is made and used, prices, Buy and Sell
##   Build               the buildings, what they make and need, and a
##                       button to place one on the map
## The numbers update twice a second while it is open.
class_name EconomyPanel
extends PanelContainer

## The player pressed "Place" for this kind of building.
signal place_requested(kind: String)

const DIM := Color(0.56, 0.64, 0.68)
const GOOD := Color(0.55, 0.9, 0.48)
const BAD := Color(1.0, 0.5, 0.42)
const WARN := Color(1.0, 0.77, 0.3)
const ROW_SIZE := 15

var economy: Economy
var politics: PoliticalMap
var army: Army

var _tabs: TabContainer
var _overview: RichTextLabel
var _auto_trade: CheckBox
# Labels and buttons updated in _update(), by id.
var _slider_labels := {}
var _sliders := {}
var _goods_labels := {}
var _goods_buttons := {}
var _build_buttons := {}
var _built_for := -1
var _timer := 0.0


func _ready() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.09, 0.1, 0.95)
	box.border_color = Color(0.3, 0.36, 0.4)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(14)
	add_theme_stylebox_override("panel", box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Economy"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Close (E)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: visible = false)
	header.add_child(close)
	_tabs = TabContainer.new()
	_tabs.custom_minimum_size = Vector2(0, 520)
	_tabs.focus_mode = Control.FOCUS_NONE
	column.add_child(_tabs)
	visible = false


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


## Open on the Build tab (the top bar's Build button).
func open_build() -> void:
	visible = true
	refresh()
	_tabs.current_tab = 3


## Rebuild the tabs for the player's country, then fill in the numbers.
func refresh() -> void:
	if economy == null:
		return
	if _built_for != army.player:
		_build_tabs()
	_update()


func _process(delta: float) -> void:
	if not visible or economy == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.5
		_update()


# ---------------------------------------------------------------- building the tabs

func _build_tabs() -> void:
	_built_for = army.player
	for child in _tabs.get_children():
		_tabs.remove_child(child)
		child.queue_free()
	_slider_labels.clear()
	_sliders.clear()
	_goods_labels.clear()
	_goods_buttons.clear()
	_build_buttons.clear()
	var e := economy.of(army.player)

	# Overview: one text, rewritten each update.
	_overview = RichTextLabel.new()
	_overview.bbcode_enabled = true
	_overview.fit_content = true
	_overview.scroll_active = false
	_overview.add_theme_font_size_override("normal_font_size", ROW_SIZE)
	_overview.add_theme_font_size_override("bold_font_size", ROW_SIZE + 1)
	_add_tab("Overview", _overview)

	# Taxes and spending: a slider each.
	var sliders := VBoxContainer.new()
	sliders.add_theme_constant_override("separation", 4)
	sliders.add_child(_heading("Taxes: what they bring in per day"))
	for t: Dictionary in economy.data.taxes:
		_add_slider(sliders, t, e.taxes, true)
	sliders.add_child(_heading("Government spending, in percent of GDP: what it costs per day"))
	for s: Dictionary in economy.data.spending:
		_add_slider(sliders, s, e.spending, false)
	_add_tab("Taxes & spending", sliders)

	# Goods: a table with Buy and Sell buttons.
	var goods := VBoxContainer.new()
	goods.add_theme_constant_override("separation", 8)
	_auto_trade = CheckBox.new()
	_auto_trade.text = "Automatic trade: businesses export big surpluses and import shortages (imports pay the tariff)"
	_auto_trade.focus_mode = Control.FOCUS_NONE
	_auto_trade.button_pressed = e.auto_trade
	_auto_trade.toggled.connect(func(on: bool) -> void: economy.of(army.player).auto_trade = on)
	goods.add_child(_auto_trade)
	var table := GridContainer.new()
	table.columns = 7
	table.add_theme_constant_override("h_separation", 18)
	table.add_theme_constant_override("v_separation", 4)
	for text in ["Goods", "In store", "Made / day", "Used / day", "Price", "", ""]:
		table.add_child(_label(text, DIM))
	for c in economy.commodities:
		var row := {}
		row.name = _label(economy.names[c])
		row.stock = _label("")
		row.made = _label("")
		row.used = _label("")
		row.price = _label("")
		for key: String in ["name", "stock", "made", "used", "price"]:
			table.add_child(row[key])
		_goods_labels[c] = row
		if economy.untradeable.has(c):
			table.add_child(_label("not traded abroad", DIM))
			table.add_child(Control.new())
			continue
		var buy := _button("Buy 10", func() -> void: _trade(c, 10.0))
		var sell := _button("Sell 10", func() -> void: _trade(c, -10.0))
		table.add_child(buy)
		table.add_child(sell)
		_goods_buttons[c] = [buy, sell]
	goods.add_child(table)
	goods.add_child(_note("Buy and Sell are government trade, paid from or into the treasury. "
			+ "A shortage of food, goods, coal or electricity makes people unhappy; "
			+ "an army short of military goods cannot recover its strength."))
	_add_tab("Goods", goods)

	# Build: every kind of building.
	var build := GridContainer.new()
	build.columns = 4
	build.add_theme_constant_override("h_separation", 16)
	build.add_theme_constant_override("v_separation", 8)
	for text in ["Building", "Cost", "Where", ""]:
		build.add_child(_label(text, DIM))
	for kind: String in economy.kinds:
		var k: Dictionary = economy.kinds[kind]
		var what := RichTextLabel.new()
		what.bbcode_enabled = true
		what.fit_content = true
		what.scroll_active = false
		what.custom_minimum_size = Vector2(380, 0)
		what.add_theme_font_size_override("normal_font_size", 14)
		what.add_theme_font_size_override("bold_font_size", 15)
		what.text = "[b]%s[/b]\n[color=#a9b6bc]Makes %s a day%s · %d jobs[/color]" % [k.name, _goods_text(k.out),
				"" if k["in"].is_empty() else ", uses " + _goods_text(k["in"]), k.jobs]
		build.add_child(what)
		build.add_child(_label("%s\n%d days, %s/day upkeep" % [CountryEconomy.money(k.cost), k.days,
				CountryEconomy.money(k.upkeep)]))
		var where := _label(economy.need_text(kind))
		where.custom_minimum_size = Vector2(170, 0)
		where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		build.add_child(where)
		var place := _button("Place on map", func() -> void:
				visible = false
				place_requested.emit(kind))
		if k.get("needs_research", false):
			place.text = "Needs research"
			place.disabled = true
		build.add_child(place)
		_build_buttons[kind] = place
	var build_box := VBoxContainer.new()
	build_box.add_theme_constant_override("separation", 8)
	build_box.add_child(build)
	build_box.add_child(_note("Press \"Place on map\", then click a green hex. Right-click or Esc cancels. "
			+ "Buildings work only with their inputs: an arsenal needs industrial goods, coal and electricity."))
	_add_tab("Build", build_box)


func _add_tab(title: String, content: Control) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	margin.add_child(content)
	scroll.add_child(margin)
	_tabs.add_child(scroll)


func _add_slider(parent: VBoxContainer, entry: Dictionary, values: Dictionary, is_tax: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := _label("")
	label.custom_minimum_size = Vector2(300, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = entry.min
	slider.max_value = entry.max
	slider.step = 0.5
	slider.value = values[entry.id] * 100.0
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(260, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(v: float) -> void:
			var e := economy.of(army.player)
			(e.taxes if is_tax else e.spending)[entry.id] = v / 100.0
			_update())
	row.add_child(slider)
	var why := _label(entry.why, DIM)
	why.add_theme_font_size_override("font_size", 13)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	why.custom_minimum_size = Vector2(240, 0)
	row.add_child(why)
	parent.add_child(row)
	_slider_labels[entry.id] = [label, entry.name, is_tax]
	_sliders[entry.id] = slider


# ---------------------------------------------------------------- the numbers

func _update() -> void:
	var e := economy.of(army.player)
	var country := politics.countries[army.player]
	var lines := PackedStringArray()
	lines.append("[b]%s[/b]   ·   %s" % [country.name, GameClock.date_text()])
	lines.append("")
	lines.append("Treasury  [b]%s[/b]%s" % [CountryEconomy.money(e.treasury),
			"   [color=#ff7f6b](in debt: 6% a year interest)[/color]" if e.treasury < 0.0 else ""])
	lines.append("Budget  %s a day" % _signed(e.net))
	lines.append("GDP  %s a day" % CountryEconomy.money(e.gdp))
	lines.append("Population  %.1f million   ·   Unemployment  %.1f%%" % [e.population, e.unemployment * 100.0])
	lines.append("Approval  %s" % _approval_text(e.approval))
	var working := 0
	var building := 0
	for f in economy.facilities:
		if f.owner == army.player:
			if f.done:
				working += 1
			else:
				building += 1
	lines.append("Buildings  %d working%s" % [working, ", %d under construction" % building if building > 0 else ""])
	var short := PackedStringArray()
	for c: String in e.shortage:
		if e.shortage[c] > 0.05:
			short.append("%s %d%%" % [String(economy.names[c]).to_lower(), roundi(e.shortage[c] * 100.0)])
	if not short.is_empty():
		lines.append("[color=#ffc44d]Short of: %s[/color]" % ", ".join(short))
	lines.append("")
	lines.append("[b]Budget per day[/b]")
	lines.append("[table=2]")
	for t: Dictionary in economy.data.taxes:
		lines.append(_cell(t.name) + _cell(_signed(e.revenue.get(t.id, 0.0))))
	var names := {"facilities": "Upkeep of buildings", "military": "Army upkeep", "interest": "Interest on debt"}
	for id: String in names:
		if e.costs.get(id, 0.0) > 0.0 or id != "interest":
			lines.append(_cell(names[id]) + _cell(_signed(-e.costs.get(id, 0.0))))
	var spending := 0.0
	for s: Dictionary in economy.data.spending:
		spending += e.costs.get(s.id, 0.0)
	lines.append(_cell("Government spending") + _cell(_signed(-spending)))
	lines.append(_cell("[b]Balance[/b]") + _cell("[b]%s[/b]" % _signed(e.net)))
	lines.append("[/table]")
	lines.append("")
	lines.append("[color=#8fa3ad]Private trade yesterday: exports minus imports %s (not part of the budget).[/color]"
			% _signed(e.trade))
	_overview.text = "\n".join(lines)

	for id: String in _slider_labels:
		var info: Array = _slider_labels[id]
		var is_tax: bool = info[2]
		var share: float = (e.taxes if is_tax else e.spending)[id] * 100.0
		var money: float = e.revenue.get(id, 0.0) if is_tax else -e.costs.get(id, 0.0)
		(info[0] as Label).text = "%s  %s%%   %s/day" % [info[1], _percent(share), _plain(money)]
		var slider: HSlider = _sliders[id]
		if not is_equal_approx(slider.value, share):
			slider.set_value_no_signal(share)

	for c in economy.commodities:
		var row: Dictionary = _goods_labels[c]
		var made: float = e.produced.get(c, 0.0)
		var used: float = e.used.get(c, 0.0)
		(row.stock as Label).text = str(roundi(e.stock[c]))
		var short_of := e.shortage_of(c) > 0.05
		(row.stock as Label).add_theme_color_override("font_color", BAD if short_of else Color.WHITE)
		(row.made as Label).text = "%.1f" % made
		(row.used as Label).text = "%.1f" % used
		(row.made as Label).add_theme_color_override("font_color", WARN if used > made + 0.05 else Color.WHITE)
		(row.price as Label).text = CountryEconomy.money(economy.prices[c])
	_auto_trade.set_pressed_no_signal(e.auto_trade)

	for kind: String in _build_buttons:
		var k: Dictionary = economy.kinds[kind]
		if not k.get("needs_research", false):
			var button: Button = _build_buttons[kind]
			button.disabled = e.treasury < float(k.cost)
			button.tooltip_text = "Not enough money" if button.disabled else "Choose where to build it"


func _trade(commodity: String, amount: float) -> void:
	var refused := economy.trade(army.player, commodity, amount)
	if refused != "":
		economy.message.emit(refused, "warn")
	_update()


# ---------------------------------------------------------------- small helpers

func _goods_text(goods: Dictionary) -> String:
	var parts := PackedStringArray()
	for c: String in goods:
		var amount: float = goods[c]
		parts.append("%s %s" % [str(amount) if amount != roundf(amount) else str(int(amount)),
				String(economy.names[c]).to_lower()])
	return ", ".join(parts)


## Money with a + for income, coloured green or red (BBCode, for the overview).
func _signed(v: float) -> String:
	var colour := "#8ce67a" if v > 0.05 else ("#ff7f6b" if v < -0.05 else "#e4ecef")
	return "[color=%s]%s[/color]" % [colour, _plain(v)]


## The same as plain text, for ordinary labels.
func _plain(v: float) -> String:
	return ("+" if v > 0.05 else "") + CountryEconomy.money(v)


func _percent(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


func _approval_text(a: float) -> String:
	var colour := "#8ce67a" if a >= 55.0 else ("#ffc44d" if a >= 35.0 else "#ff7f6b")
	var mood := "content" if a >= 55.0 else ("restless" if a >= 35.0 else "angry: unrest is near")
	return "[color=%s][b]%d%%[/b] %s[/color]" % [colour, roundi(a), mood]


func _cell(text: String) -> String:
	return "[cell][color=#e4ecef]%s[/color]      [/cell]" % text


func _heading(text: String) -> Label:
	var label := _label(text, WARN)
	label.add_theme_font_size_override("font_size", 16)
	return label


func _note(text: String) -> Label:
	var label := _label(text, DIM)
	label.add_theme_font_size_override("font_size", 13)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(700, 0)
	return label


func _label(text: String, colour := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", ROW_SIZE)
	label.add_theme_color_override("font_color", colour)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button
