## EconomyPanel: the player's economy window (the prototype's economy tab),
## opened with the Economy button in the top bar or the E key. Five tabs:
##   Overview            money, people and the daily budget
##   Taxes & spending    sliders, with what each brings in or costs per day
##   Goods               stocks, what is made and used, prices, Buy and Sell
##   Build               the buildings, what they make and need, and a
##                       button to place one on the map
##   People              growth, work and schooling, and every town and village
## The numbers update twice a second while it is open.
class_name EconomyPanel
extends PanelContainer

## The player pressed "Place" for this kind of building.
## ("rail" and "road" for planning a railway or a road).
signal place_requested(kind: String)
## Show the population map, or a town on the map.
signal population_map_requested
signal show_requested(at: Vector2)

const DIM := Color(0.56, 0.64, 0.68)
const GOOD := Color(0.55, 0.9, 0.48)
const BAD := Color(1.0, 0.5, 0.42)
const WARN := Color(1.0, 0.77, 0.3)
const ROW_SIZE := 15

var economy: Economy
var politics: PoliticalMap
var army: Army
var works: RoadWorks

var _tabs: TabContainer
var _overview: RichTextLabel
var _people: RichTextLabel
var _auto_trade: CheckBox
# Labels and buttons updated in _update(), by id.
var _policy_summary: RichTextLabel
var _tax_heading: Label
var _social_heading: Label
var _state_heading: Label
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


## The player learned something: other buildings, roads or railways may be on
## offer, so make the tabs again.
func rebuild() -> void:
	var tab := _tabs.current_tab
	_built_for = -1
	if visible:
		refresh()
		_tabs.current_tab = tab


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

	# Taxes and spending: a slider each, with the result shown at the top.
	var rates := VBoxContainer.new()
	rates.add_theme_constant_override("separation", 5)
	_policy_summary = RichTextLabel.new()
	_policy_summary.bbcode_enabled = true
	_policy_summary.fit_content = true
	_policy_summary.scroll_active = false
	_policy_summary.add_theme_font_size_override("normal_font_size", ROW_SIZE)
	_policy_summary.add_theme_font_size_override("bold_font_size", ROW_SIZE)
	rates.add_child(_policy_summary)
	_tax_heading = _heading("")
	rates.add_child(_tax_heading)
	for t: Dictionary in economy.data.taxes:
		_add_slider(rates, t, true)
	_social_heading = _heading("")
	rates.add_child(_social_heading)
	for s: Dictionary in economy.data.spending:
		if s.get("social", false):
			_add_slider(rates, s, false)
	_state_heading = _heading("")
	rates.add_child(_state_heading)
	for s: Dictionary in economy.data.spending:
		if not s.get("social", false):
			_add_slider(rates, s, false)
	var reset := _button("Back to the 1900 starting levels", func() -> void:
			for entry: Dictionary in economy.data.taxes + economy.data.spending:
				economy.set_rate(army.player, entry.id, entry.start / 100.0)
			_update())
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rates.add_child(reset)
	_add_tab("Taxes & spending", rates)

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
	build.columns = 5
	build.add_theme_constant_override("h_separation", 14)
	build.add_theme_constant_override("v_separation", 8)
	for text in ["", "Building", "Cost", "Where", ""]:
		build.add_child(_label(text, DIM))
	# Railways and roads first.
	for way: String in ["rail", "road"]:
		var kind_of_way := army.roads.kind(way == "rail", works.best_tier(army.player, way == "rail"))
		build.add_child(Control.new())  # no picture
		var line := RichTextLabel.new()
		line.bbcode_enabled = true
		line.fit_content = true
		line.scroll_active = false
		line.custom_minimum_size = Vector2(330, 0)
		line.add_theme_font_size_override("normal_font_size", 14)
		line.add_theme_font_size_override("bold_font_size", 15)
		line.text = "[b]%s[/b]\n[color=#a9b6bc]%s[/color]" % [kind_of_way.name,
				"Troops ride at %d km/h" % kind_of_way.speed_kmh if way == "rail"
				else "Troops march %d%% faster than over open land" % roundi((kind_of_way.march_bonus - 1.0) * 100.0)]
		build.add_child(line)
		build.add_child(_label("%s per 100 km\n%d km a day over flat land" % [
				CountryEconomy.money(kind_of_way.cost_per_km * 100.0), kind_of_way.km_per_day]))
		var on := _label("on your own land; hills and bridges cost more")
		on.custom_minimum_size = Vector2(170, 0)
		on.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		build.add_child(on)
		var plan := _button("Plan on map", func() -> void:
				visible = false
				place_requested.emit(way))
		build.add_child(plan)
		_build_buttons[way] = plan
	for kind: String in economy.kinds:
		var k: Dictionary = economy.kinds[kind]
		build.add_child(BuildingArt.Picture.new(kind))
		var what := RichTextLabel.new()
		what.bbcode_enabled = true
		what.fit_content = true
		what.scroll_active = false
		what.custom_minimum_size = Vector2(330, 0)
		what.add_theme_font_size_override("normal_font_size", 14)
		what.add_theme_font_size_override("bold_font_size", 15)
		var jobs := " · %d jobs" % k.jobs if float(k.jobs) > 0.0 else ""
		what.text = "[b]%s[/b]\n[color=#a9b6bc]%s%s[/color]" % [k.name, economy.purpose_text(kind, army.player), jobs]
		build.add_child(what)
		var upkeep: float = k.upkeep
		if k.has("becomes"):
			var model := economy.production.newest(army.player, k.becomes)
			upkeep = economy.production.upkeep_of(model if model != "" else "aa_gun" if k.becomes == "airdef" else String(k.becomes))
		build.add_child(_label("%s\n%d days, %s/day upkeep" % [CountryEconomy.money(economy.price_of(army.player, kind)), k.days,
				CountryEconomy.money(upkeep)]))
		var where := _label(economy.need_text(kind))
		where.custom_minimum_size = Vector2(170, 0)
		where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		build.add_child(where)
		var place := _button("Place on map", func() -> void:
				visible = false
				place_requested.emit(kind))
		build.add_child(place)
		_build_buttons[kind] = place
	var build_box := VBoxContainer.new()
	build_box.add_theme_constant_override("separation", 8)
	build_box.add_child(build)
	build_box.add_child(_note("Press \"Place on map\", then click a green hex. Right-click or Esc cancels. "
			+ "For a railway or road, click where it starts and then where it ends. "
			+ "Buildings work only with their inputs: an arsenal needs industrial goods, coal and electricity."))
	_add_tab("Build", build_box)

	# People: a text with a table; clicking a town shows it on the map.
	var people_box := VBoxContainer.new()
	people_box.add_theme_constant_override("separation", 8)
	var map_button := _button("Show where people live (P)", func() -> void: population_map_requested.emit())
	map_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	people_box.add_child(map_button)
	_people = RichTextLabel.new()
	_people.bbcode_enabled = true
	_people.fit_content = true
	_people.scroll_active = false
	_people.add_theme_font_size_override("normal_font_size", ROW_SIZE)
	_people.add_theme_font_size_override("bold_font_size", ROW_SIZE)
	_people.meta_clicked.connect(func(meta: Variant) -> void:
			show_requested.emit(HexGrid.center(str(meta).to_int())))
	people_box.add_child(_people)
	_add_tab("People", people_box)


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


## One row: name, rate, a − button, the slider, a + button, money per day, and why.
func _add_slider(parent: VBoxContainer, entry: Dictionary, is_tax: bool) -> void:
	var step := 0.5 if is_tax else 0.1
	var change := func(percent: float) -> void:
		economy.set_rate(army.player, entry.id, percent / 100.0)
		_update()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title := _label(entry.name)
	title.custom_minimum_size = Vector2(150, 0)
	row.add_child(title)
	var rate := _label("")
	rate.custom_minimum_size = Vector2(52, 0)
	rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(rate)
	var slider := HSlider.new()
	slider.min_value = entry.min
	slider.max_value = entry.max
	slider.step = step
	slider.value = _rate_of(entry.id, is_tax) * 100.0
	slider.focus_mode = Control.FOCUS_NONE
	# The wheel scrolls the page; it must not change a tax by accident.
	slider.scrollable = false
	slider.custom_minimum_size = Vector2(230, 24)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.25, 0.3, 0.33)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	slider.add_theme_stylebox_override("slider", track)
	slider.value_changed.connect(change)
	var less := _button("−", func() -> void: slider.value -= step)
	var more := _button("+", func() -> void: slider.value += step)
	for button: Button in [less, more]:
		button.custom_minimum_size = Vector2(28, 0)
	row.add_child(less)
	row.add_child(slider)
	row.add_child(more)
	var money := _label("")
	money.custom_minimum_size = Vector2(110, 0)
	money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(money)
	var why := _label(entry.why, DIM)
	why.add_theme_font_size_override("font_size", 13)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	why.custom_minimum_size = Vector2(200, 0)
	row.add_child(why)
	parent.add_child(row)
	_slider_labels[entry.id] = [rate, money, is_tax]
	_sliders[entry.id] = slider


func _rate_of(id: String, is_tax: bool) -> float:
	var e := economy.of(army.player)
	return e.taxes[id] if is_tax else e.spending[id]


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
	var names := {"facilities": "Upkeep of buildings", "military": "Army upkeep", "reserve": "Training of the reserve", "interest": "Interest on debt"}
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

	_update_people(e)
	_update_policy(e)
	for id: String in _slider_labels:
		var info: Array = _slider_labels[id]
		var is_tax: bool = info[2]
		var share := _rate_of(id, is_tax) * 100.0
		var money: float = e.revenue.get(id, 0.0) if is_tax else -e.costs.get(id, 0.0)
		(info[0] as Label).text = _percent(share) + "%"
		(info[1] as Label).text = _plain(money) + "/day"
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
		if not economy.kinds.has(kind):
			continue  # a railway or road: the price depends on the line
		var k: Dictionary = economy.kinds[kind]
		var button: Button = _build_buttons[kind]
		if economy.unlocked(army.player, kind):
			button.text = "Place on map"
			button.disabled = e.treasury < economy.price_of(army.player, kind)
			button.tooltip_text = "Not enough money" if button.disabled else "Choose where to build it"
		else:
			var tech := economy.research.needed_for("building", kind)
			button.text = "Needs research"
			button.disabled = true
			button.tooltip_text = "Research (R): %s" % economy.research.techs[tech].name if tech != "" else "Comes with a later step of the game"


## The People tab. (Rewritten only when something changed, so that clicking a
## town in it works.)
func _update_people(e: CountryEconomy) -> void:
	var people := economy.people
	var side := army.player
	var lines := PackedStringArray()
	var in_towns := people.in_places(side, people.data.town)
	lines.append("[b]%s people[/b], %s   ·   %d%% live in towns" % [Population.text(e.population * 1.0e6),
			SelectionPanel.growth_text(people.growth_rate(side)), roundi(in_towns / maxf(e.population, 0.01) * 100.0)])
	lines.append("[color=#8fa3ad]Health care makes them live longer, and people move to a country with high approval; hunger, war and low approval do the opposite.[/color]")
	lines.append("")
	lines.append("Workers  [b]%s[/b]   ·   Without work  %.1f%%" % [Population.text(e.workforce * 1.0e6), e.unemployment * 100.0])
	lines.append("Soldiers: active  [b]%s[/b]   ·   in reserve  [b]%s[/b]  (at home, at work; change it in Production, B)" % [
			Population.text(e.under_arms * 1.0e6), Population.text(e.reserve)])
	lines.append("Mines, factories and big farms offer %s jobs; %s people could fill them%s" % [
			Population.text(e.industry_jobs * 1.0e6), Population.text(e.industry_workers * 1.0e6),
			"." if e.staffing >= 1.0 else ". [color=#ff7f6b]Too few: they work at %d%%.[/color]" % roundi(e.staffing * 100.0)])
	lines.append("Schooling  %d of 100, on the way to %d   ·   output ×%.2f" % [roundi(e.skill),
			roundi(economy.skill_target(side)), economy.skill_factor(side)])
	lines.append("")
	var places := people.places_of(side)
	places.sort_custom(func(a: Population.Place, b: Population.Place) -> bool: return a.people() > b.people())
	lines.append("[table=5]")
	for title in ["Place", "", "People", "Growth", "Lives on"]:
		lines.append(_cell("[color=#8fa3ad]%s[/color]" % title))
	for p: Population.Place in places:
		if p.people() < 1000.0:
			continue
		var kind := people.size_name(p)
		if p.city == null:
			var years := people.years_to_town(p)
			if years < 50.0:
				kind += ", a town in %s" % ("%.1f years" % years if years < 3.0 else "%d years" % roundi(years))
		lines.append(_cell("[url=%d]%s[/url]" % [p.hex, p.name]) + _cell(kind) + _cell(Population.text(p.people()))
				+ _cell("%+.1f%%" % (p.growth * 100.0)) + _cell("[color=#a9b6bc]%s[/color]" % people.reasons(p)))
	lines.append("[/table]")
	lines.append("")
	lines.append("[color=#8fa3ad]Click a place to see it on the map. A village of %s people becomes a town: it sees, supplies armies and allows factories around it. With %s it is a city. New buildings far from any town start a new village.[/color]"
			% [Population.text(people.data.town), Population.text(people.data.city)])
	var text := "\n".join(lines)
	if _people.text != text:
		_people.text = text


## The top of the Taxes & spending tab: the budget, where approval is
## heading, and what moves it.
func _update_policy(e: CountryEconomy) -> void:
	var heading_to := economy.approval_target(army.player)
	var lines := PackedStringArray()
	lines.append("Budget [b]%s[/b] a day   ·   Treasury %s   ·   Approval %s, heading to %s" % [
			_signed(e.net), CountryEconomy.money(e.treasury), _approval_text(e.approval),
			_approval_text(heading_to)])
	var up := PackedStringArray()
	var down := PackedStringArray()
	for factor: Array in economy.approval_factors(army.player):
		var points: float = factor[1]
		if points > 0.05:
			up.append("%s +%.1f" % [factor[0], points])
		elif points < -0.05:
			down.append("%s −%.1f" % [factor[0], -points])
	if not up.is_empty():
		lines.append("[color=#8ce67a]Pleases people:[/color] " + "  ·  ".join(up))
	if not down.is_empty():
		lines.append("[color=#ff7f6b]Annoys people:[/color] " + "  ·  ".join(down))
	_policy_summary.text = "\n".join(lines)
	var social := 0.0
	var state := 0.0
	for s: Dictionary in economy.data.spending:
		if s.get("social", false):
			social += e.costs.get(s.id, 0.0)
		else:
			state += e.costs.get(s.id, 0.0)
	_tax_heading.text = "Taxes: %s a day" % _plain(e.revenue_total)
	_social_heading.text = "Social spending, in percent of GDP: %s a day" % _plain(-social)
	_state_heading.text = "Other government spending, in percent of GDP: %s a day" % _plain(-state)


func _trade(commodity: String, amount: float) -> void:
	var refused := economy.trade(army.player, commodity, amount)
	if refused != "":
		economy.message.emit(refused, "warn")
	_update()


# ---------------------------------------------------------------- small helpers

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
