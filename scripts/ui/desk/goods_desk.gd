## GoodsDesk: the page Goods of the command bar: what is in store, and whether
## there is more or less of it each day.
class_name GoodsDesk
extends DeskPage

var _rows := {}  # commodity -> [name, stock, change]
var _auto := TickBox.new()
var _short: Label


func _build() -> void:
	var on := section("In store, and how it changes in a day")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 5)
	on.add_child(grid)
	for c in economy.commodities:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var title := label(economy.names[c])
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var stock := label("")
		var change := label("", DIM, 13)
		change.custom_minimum_size.x = 62.0
		for each: Label in [stock, change]:
			each.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for each: Label in [title, stock, change]:
			row.add_child(each)
		grid.add_child(row)
		_rows[c] = [title, stock, change, row]
	on = section("Trade", 330.0)
	_auto.text = "Automatic trade"
	_auto.tooltip_text = "Businesses export big surpluses and import shortages (imports pay the tariff)"
	_auto.toggled.connect(func(yes: bool) -> void: economy.of(army.player).auto_trade = yes)
	on.add_child(_auto)
	_short = label("", DIM, 13)
	_short.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_short.custom_minimum_size.x = 330.0
	on.add_child(_short)
	windows([["Buy and sell", "crate", "economy", 2, "Prices, and trade by the government (E, Goods)"],
			["More factories", "factory", "economy", 3, "Every building, what it makes and needs (E, Build)"]], 180.0)


func refresh() -> void:
	var e := economy.of(army.player)
	var missing := PackedStringArray()
	for c: String in _rows:
		var by: float = e.produced.get(c, 0.0) - e.used.get(c, 0.0)
		var short := e.shortage_of(c) > 0.05
		if short:
			missing.append(String(economy.names[c]).to_lower())
		put(_rows[c][0], economy.names[c], BAD if short else TEXT)
		put(_rows[c][1], UnitCard.grouped(e.stock[c]), BAD if short else TEXT)
		put(_rows[c][2], "%+.1f" % by if absf(by) >= 0.05 else "0", GOOD if by >= 0.05 else BAD if by <= -0.05 else DIM)
		(_rows[c][3] as Control).tooltip_text = "%.1f made, %.1f used a day. Price %s" % [e.produced.get(c, 0.0), e.used.get(c, 0.0), CountryEconomy.money(economy.prices[c])]
	_auto.set_pressed_no_signal(e.auto_trade)
	var text := "Short of %s: build more, or buy it." % ", ".join(missing) if not missing.is_empty() \
			else "Nothing is short."
	if e.trade_open < 0.995:
		text += " An enemy holds the waters off some ports: only %d%% of the trade can pass." % roundi(e.trade_open * 100.0)
	put(_short, text, BAD if not missing.is_empty() or e.trade_open < 0.995 else DIM)
