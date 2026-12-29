## BuildDesk: the page Build of the command bar: a button for everything that can
## be built, and what is under construction, buildings and units.
class_name BuildDesk
extends DeskPage

signal place_requested(kind: String)

const MOST := 40

var _grid := HFlowContainer.new()
var _buttons := {}  # kind -> Button
var _work: RichTextLabel
var _train: RichTextLabel


func _build() -> void:
	var on := section("Build something: choose, then click on the map")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	on.add_child(scroll)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)
	for kind: String in ["rail", "road"] + economy.kinds.keys():
		var line_of := kind in ["rail", "road"]
		var one := button({"rail": "Railway", "road": "Road"}[kind] if line_of else String(economy.kinds[kind].name), "", "", func() -> void: place_requested.emit(kind))
		one.custom_minimum_size = Vector2(178, 27)
		one.clip_text = true
		_grid.add_child(one)
		_buttons[kind] = one
	_work = rich(section("Buildings under construction", 205.0), 13)
	_train = rich(section("Units being built", 215.0), 13)
	windows([["All about buildings", "factory", "economy", 3, "What each building makes, needs and costs (E, Build)"],
			["Build units", "tank", "production", 0, "New ground units, aircraft, missiles, ships and newer weapons (B)"]], 170.0)


func refresh() -> void:
	var side := army.player
	var e := economy.of(side)
	for kind: String in _buttons:
		if not economy.kinds.has(kind):
			continue
		var k: Dictionary = economy.kinds[kind]
		var one: Button = _buttons[kind]
		var price := economy.price_of(side, kind)
		one.visible = economy.unlocked(side, kind)
		one.disabled = e.treasury < price
		var hint := "%s. %s, %d days. %s%s" % [economy.purpose_text(kind, side), CountryEconomy.money(price), k.days, economy.need_text(kind),
				"\nNot enough money" if one.disabled else ""]
		if one.tooltip_text != hint:
			one.tooltip_text = hint
	var works := PackedStringArray()
	var trains := PackedStringArray()
	for f in economy.buildings_of(side):
		if not f.done and works.size() < MOST:
			works.append("%s  [color=#a9ad93]%d of %d days[/color]" % [f.name, int(f.progress), economy.kinds[f.kind].days])
		elif not f.queue.is_empty() and trains.size() < MOST:
			trains.append("%s  [color=#%s]%s[/color]" % [army.types.kinds[f.queue[0]].name, "a9ad93" if f.paid else "ffb842",
					("%d days%s" % [ceili(economy.production.days_left(f)), ", %d more" % (f.queue.size() - 1) if f.queue.size() > 1 else ""])
					if f.paid else "waits for %s" % economy.production.waiting_for(f)])
	say(_work, "\n".join(works) if not works.is_empty() else "[color=#a9ad93]Nothing[/color]")
	say(_train, "\n".join(trains) if not trains.is_empty() else "[color=#a9ad93]None[/color]")
