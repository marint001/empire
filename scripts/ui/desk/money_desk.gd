## MoneyDesk: the page Money of the command bar: the budget of a day, a slider for
## each tax, and where the money goes.
class_name MoneyDesk
extends DeskPage

const SPENDING := [["army", "Army", Color(0.88, 0.54, 0.35)], ["social", "Social", Color(0.48, 0.72, 0.9)],
		["state", "State", Color(0.66, 0.58, 0.91)], ["buildings", "Buildings", Color(0.79, 0.7, 0.42)], ["other", "Other", Color(0.6, 0.62, 0.55)]]

var _income: Label
var _costs: Label
var _left: Label
var _gdp: Label
var _treasury: Label
var _taxes := {}  # id -> [HSlider, Label, Label]
var _bars := {}


func _build() -> void:
	var on := section("Each day", 250.0)
	_treasury = line(on, "Treasury")
	_income = line(on, "Income")
	_costs = line(on, "Expenses")
	_left = line(on, "Left over")
	_gdp = line(on, "Whole economy", "What all people and businesses earn in a day (GDP)")
	on = section("Taxes", 400.0)
	for tax: Dictionary in economy.data.taxes:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.tooltip_text = tax.why
		var title := label(tax.name)
		title.custom_minimum_size.x = 108.0
		row.add_child(title)
		var slider := HSlider.new()
		slider.min_value = tax.min
		slider.max_value = tax.max
		slider.step = 0.5
		slider.focus_mode = Control.FOCUS_NONE
		slider.scrollable = false
		slider.custom_minimum_size = Vector2(110, 24)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value_changed.connect(func(percent: float) -> void:
				economy.set_rate(army.player, tax.id, percent / 100.0)
				refresh())
		row.add_child(slider)
		var rate := label("")
		var brings := label("", DIM, 13)
		for each: Label in [rate, brings]:
			each.custom_minimum_size.x = 48.0
			each.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(each)
		on.add_child(row)
		_taxes[tax.id] = [slider, rate, brings]
	on = section("Where it goes")
	for entry: Array in SPENDING:
		_bars[entry[0]] = bar(on, entry[1], entry[2], 80.0)
	windows([["Overview", "chart", "economy", 0, "The whole budget (E)"],
			["All taxes and spending", "coin", "economy", 1, "Health care, education, police and the rest, and what people think of it (E)"],
			["Military service", "man", "production", 3, "How many soldiers you call up, and the reserve (B, Soldiers)"]], 200.0)


func refresh() -> void:
	var e := economy.of(army.player)
	var sums := {"army": float(e.costs.get("military", 0.0)) + float(e.costs.get("reserve", 0.0)), "social": 0.0, "state": 0.0,
			"buildings": float(e.costs.get("facilities", 0.0)), "other": float(e.costs.get("interest", 0.0)) + float(e.costs.get("foreign", 0.0))}
	for s: Dictionary in economy.data.spending:
		sums["social" if s.get("social", false) else "state"] += float(e.costs.get(s.id, 0.0))
	var all := 0.0
	var most := 0.01
	for what: String in sums:
		all += sums[what]
		most = maxf(most, sums[what])
	put(_treasury, CountryEconomy.money(e.treasury), GOLD if e.treasury >= 0.0 else BAD)
	put(_income, CountryEconomy.money(e.revenue_total), GOOD)
	put(_costs, CountryEconomy.money(all), BAD)
	put(_left, ("+" if e.net > 0.05 else "") + CountryEconomy.money(e.net), GOOD if e.net >= 0.0 else BAD)
	put(_gdp, CountryEconomy.money(e.gdp))
	for id: String in _taxes:
		var percent: float = e.taxes[id] * 100.0
		(_taxes[id][0] as HSlider).set_value_no_signal(percent)
		put(_taxes[id][1], "%s%%" % str(snappedf(percent, 0.5)).trim_suffix(".0"))
		put(_taxes[id][2], CountryEconomy.money(e.revenue.get(id, 0.0)), DIM)
	for what: String in _bars:
		(_bars[what].bar as ProgressBar).value = sums[what] / most
		put(_bars[what].value, CountryEconomy.money(sums[what]))
		(_bars[what].row as Control).visible = what != "other" or sums[what] > 0.0
