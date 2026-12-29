## ProductionPanel: the window for new units, opened with the Production
## button or the B key, or by clicking an army base twice. One tab each for
## ground, air, missiles and sea. Each lists the places that build such units, the
## units they can build with what these cost, the older units that could get newer weapons, and
## the queues. A unit in a queue with "Repeat" ticked is ordered again when it is
## finished. New orders are shared between all bases, unless one is picked. The
## last tab, Soldiers, shows the active soldiers and the reserve, and has the
## slider for military service.
class_name ProductionPanel
extends PanelContainer

## The player wants to place this kind of building.
signal place_requested(kind: String)
signal show_requested(at: Vector2)
signal research_requested

const DOMAINS := [["land", "Ground"], ["air", "Air"], ["missile", "Missiles"], ["sea", "Sea"]]
## What a tab says while its building still needs research.
const NOT_YET := {
	"air": "Nobody can fly yet. Research \"First aeroplanes\" (R) to build an airfield and scout aeroplanes.",
	"missile": "Research \"Ballistic missiles\" (R) to build a missile plant. It makes launchers that follow your army; missile sites that stay in one place are built under Economy.",
	"sea": "Build a naval shipyard on the coast first (Economy).",
}
const DIM := Color(0.663, 0.678, 0.576)
const WARN := Color(1.0, 0.72, 0.26)
const SIZE_OF_TEXT := 15

var economy: Economy
var politics: PoliticalMap
var army: Army

var _tabs := TabContainer.new()
# One column in each tab, by domain.
var _columns := {}
# The place picked in each tab (none: the orders are shared between them all).
var _picked := {}
var _stores := Label.new()
# What the window shows, to rebuild it only when that changes.
var _shown := ""
var _timer := 0.0
# Updated between rebuilds: Facility -> [bar, text] of the unit being built.
var _bars := {}
# The Soldiers tab.
var _soldiers := RichTextLabel.new()
var _service := HSlider.new()
var _service_label := Label.new()


func _ready() -> void:
	theme_type_variation = "WindowPanel"
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Production"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(_button("Close (B)", func() -> void: visible = false))
	_stores.add_theme_font_size_override("font_size", SIZE_OF_TEXT)
	column.add_child(_stores)
	_tabs.custom_minimum_size = Vector2(0, 640)
	_tabs.focus_mode = Control.FOCUS_NONE
	column.add_child(_tabs)
	for domain: Array in DOMAINS:
		var scroll := ScrollContainer.new()
		scroll.name = domain[1]
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var inside := VBoxContainer.new()
		inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inside.add_theme_constant_override("separation", 8)
		scroll.add_child(inside)
		_tabs.add_child(scroll)
		_columns[domain[0]] = inside
	_tabs.add_child(_soldiers_tab())
	_tabs.tab_changed.connect(func(_tab: int) -> void: refresh())
	visible = false


func toggle() -> void:
	visible = not visible
	refresh()


## Open the window on the tab of this building.
func open_at(f: Facility) -> void:
	var domain := economy.production.domain_of(f)
	for i in DOMAINS.size():
		if DOMAINS[i][0] == domain:
			_tabs.current_tab = i
	visible = true
	refresh()


func _process(delta: float) -> void:
	_timer -= delta
	if visible and _timer <= 0.0:
		_timer = 0.3
		refresh()


## The place that gets the orders in the tab that is open: the one picked, or
## the only one there is. Null if several share the work, or there is none.
func picked() -> Facility:
	if _tabs.current_tab >= DOMAINS.size():
		return null
	var domain: String = DOMAINS[_tabs.current_tab][0]
	var places := economy.production.places(army.player, domain)
	if places.size() == 1:
		return places[0]
	var f: Facility = _picked.get(domain)
	return f if f in places else null


func refresh() -> void:
	if not visible or economy == null:
		return
	var e := economy.of(army.player)
	_stores.text = "Treasury %s   ·   Military goods %d   ·   Soldiers: %s active, %s in reserve" % [
			CountryEconomy.money(e.treasury), e.stock.mil,
			Population.text(economy.personnel.active(army.player)), Population.text(e.reserve)]
	if _tabs.current_tab >= DOMAINS.size():
		_show_soldiers(e)
		return
	var domain: String = DOMAINS[_tabs.current_tab][0]
	var places := economy.production.places(army.player, domain)
	var f := picked()
	# Rebuild only when something changed: a button must not vanish under the mouse.
	var now := "%d:%s:" % [army.player, domain]
	for q in places:
		now += "%d,%s,%s,%s,%s;" % [q.hex, q.done, q.queue, q.paid, q.repeats]
	now += str(f.hex) if f != null else "all"
	now += str(economy.production.models(army.player, domain)) + str(_older(domain))
	if now != _shown:
		_shown = now
		_build(domain, places, f)
	for q: Facility in _bars:
		if q.queue.is_empty():
			continue
		var progress: Label = _bars[q][1]
		if q.paid:
			var days := economy.production.days_of(q.queue[0])
			(_bars[q][0] as ProgressBar).value = q.training / days * 100.0
			progress.text = "%d days left" % ceili(economy.production.days_left(q))
		else:
			progress.text = "waits for %s" % economy.production.waiting_for(q)


## The player's units that could get newer weapons: model -> how many. "busy"
## counts those that are getting them now.
func _older(domain: String) -> Dictionary:
	var out := {}
	for u in army.units:
		if u.side != army.player or not u.alive or not (u.mobile or u.fixed) or economy.production.made_in(u.kind) != domain:
			continue
		if u.refit_to != "":
			out["busy"] = out.get("busy", 0) + 1
		elif economy.production.newer_for(u) != "":
			out[u.kind] = out.get(u.kind, 0) + 1
	return out


func _build(domain: String, places: Array[Facility], f: Facility) -> void:
	var column: VBoxContainer = _columns[domain]
	for child in column.get_children():
		column.remove_child(child)
		child.queue_free()
	_bars.clear()
	var building := economy.production.building_for(domain)
	var k: Dictionary = economy.kinds[building]
	var researched := economy.unlocked(army.player, building)

	# The places that build such units.
	column.add_child(_label("%ss" % k.name if places.size() != 1 else k.name, WARN, 16))
	if places.size() > 1:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		column.add_child(row)
		var all := _button("All %d share the work" % places.size(), func() -> void:
				_picked.erase(domain)
				refresh())
		all.toggle_mode = true
		all.set_pressed_no_signal(f == null)
		all.tooltip_text = "Each new unit goes to the one that can start on it first.\nOne with nothing to do takes over a unit that waits at another."
		row.add_child(all)
	for place in places:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.add_child(BuildingArt.Picture.new(building))
		var pick := _button(place.name, func() -> void:
				_picked[domain] = place
				refresh())
		pick.toggle_mode = true
		pick.set_pressed_no_signal(place == f)
		pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pick)
		var state := "being built" if not place.done else "free" if place.queue.is_empty() \
				else "waiting" if not place.paid else "building" if place.queue.size() == 1 else "building, %d waiting" % (place.queue.size() - 1)
		var info := _label(state, DIM)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var show := _button("Show on map", func() -> void: show_requested.emit(place.position))
		show.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(show)
		column.add_child(row)
	if not researched:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.add_child(BuildingArt.Picture.new(building))
		var note := _label(NOT_YET.get(domain, "Needs research (R)."), DIM)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(note)
		column.add_child(row)
		return
	var more := _button("Build %s (%s, %d days)" % ["another " + String(k.name).to_lower() if not places.is_empty()
			else Words.a(String(k.name).to_lower()), CountryEconomy.money(k.cost), k.days], func() -> void:
			visible = false
			place_requested.emit(building))
	more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(more)

	# The units.
	column.add_child(HSeparator.new())
	column.add_child(_label("Build a new unit" + (" (shared between them)" if places.size() > 1 and f == null
			else " at %s only" % f.name if places.size() > 1 else ""), WARN, 16))
	var ready_places := places.filter(func(q: Facility) -> bool: return q.done)
	var country := politics.countries[army.player]
	for kind in economy.production.models(army.player, domain):
		var entry: Dictionary = army.types.kinds[kind]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.add_child(UnitArt.Picture.new(entry.get("picture", kind), country))
		var names := VBoxContainer.new()
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.add_theme_constant_override("separation", 0)
		names.add_child(_label(entry.name))
		names.add_child(_label(army.types.equipment(kind, country.bloc).get("name", ""), DIM, 13))
		row.add_child(names)
		row.add_child(_label("%s · %d military goods\n%s men · %d days" % [CountryEconomy.money(entry.cost), entry.goods,
				Population.text(economy.production.men_of(kind)), entry.days]))
		var make := _button("Build", func() -> void: _make(kind))
		make.custom_minimum_size = Vector2(90, 0)
		make.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		make.disabled = not f.done if f != null else ready_places.is_empty()
		make.tooltip_text = "Build %s first" % Words.a(String(k.name).to_lower()) if places.is_empty() \
				else "It is still being built" if make.disabled else "Shift+click for five"
		row.add_child(make)
		column.add_child(row)

	var research := _button("Newer models come from research (R)", func() -> void: research_requested.emit())
	research.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(research)

	_build_newer(column, domain)
	for q in places:
		if not q.queue.is_empty():
			_build_queue(column, q)


## A tick box for one unit in a queue: order it again when it is finished.
func _repeat_box(f: Facility, index: int) -> TickBox:
	var box := TickBox.new()
	box.text = "Repeat"
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.set_pressed_no_signal(f.repeats[index])
	box.tooltip_text = "When this unit is finished, the same one is ordered again, until you untick this.\nThe other units in the queue are built once."
	box.toggled.connect(func(on: bool) -> void:
			f.repeats[index] = on
			refresh())
	return box


## Units with older weapons, and buttons to give them newer ones.
func _build_newer(column: VBoxContainer, domain: String) -> void:
	var older := _older(domain)
	if older.is_empty():
		return
	column.add_child(HSeparator.new())
	column.add_child(_label("Newer weapons for your units", WARN, 16))
	for kind: String in older:
		if kind == "busy":
			continue
		var entry: Dictionary = army.types.kinds[kind]
		var to := economy.production.newest(army.player, entry.line)
		var price := economy.production.refit_price(to)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var names := _label("%d × %s  →  %s" % [older[kind], entry.name, army.types.kinds[to].name])
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(names)
		row.add_child(_label("%s · %d goods each" % [CountryEconomy.money(price[0]), ceili(price[1])], DIM))
		row.add_child(_button("One", func() -> void: _refit(kind, 1)))
		row.add_child(_button("All", func() -> void: _refit(kind, 1000)))
		column.add_child(row)
	var note := _label("%sIt takes %d days, while a unit stands still on your own land, out of battle." % [
			"%d %s getting them now. " % [older.busy, "is" if older.busy == 1 else "are"] if older.has("busy") else "",
			army.types.refit.days], DIM, 13)
	column.add_child(note)


## Give newer weapons to so many units of a model (as far as the money goes).
func _refit(kind: String, most: int) -> void:
	for u in army.units:
		if most <= 0:
			break
		if u.side != army.player or u.kind != kind or not u.alive or u.refit_to != "":
			continue
		var refused := economy.production.refit(u)
		if refused != "":
			economy.message.emit(refused, "warn")
			break
		most -= 1
	refresh()


func _build_queue(column: VBoxContainer, f: Facility) -> void:
	column.add_child(HSeparator.new())
	column.add_child(_label("Queue of %s" % f.name, WARN, 16))
	for i in f.queue.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var title := _label("%d.  %s" % [i + 1, army.types.kinds[f.queue[i]].name])
		title.custom_minimum_size = Vector2(230, 0)
		row.add_child(title)
		if i == 0:
			var bar: ProgressBar = null
			if f.paid:
				bar = ProgressBar.new()
				bar.custom_minimum_size = Vector2(200, 18)
				bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				bar.show_percentage = false
				var fill := StyleBoxFlat.new()
				fill.bg_color = Color(0.35, 0.65, 1.0)
				fill.set_corner_radius_all(4)
				bar.add_theme_stylebox_override("fill", fill)
				row.add_child(bar)
			var progress := _label("", DIM if f.paid else WARN)
			row.add_child(progress)
			_bars[f] = [bar, progress]
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(gap)
		if f.only_here[i]:
			row.add_child(_label("only here", DIM, 13))
		row.add_child(_repeat_box(f, i))
		var cancel := _button("Cancel", func() -> void:
				economy.production.cancel(f, i)
				refresh())
		cancel.tooltip_text = "The money and goods for the days not worked yet come back" if i == 0 and f.paid \
				else "Nothing has been paid for it yet"
		row.add_child(cancel)
		column.add_child(row)


# ---------------------------------------------------------------- soldiers

func _soldiers_tab() -> Control:
	var inside := VBoxContainer.new()
	inside.name = "Soldiers"
	inside.add_theme_constant_override("separation", 10)
	_soldiers.bbcode_enabled = true
	_soldiers.fit_content = true
	_soldiers.scroll_active = false
	_soldiers.add_theme_font_size_override("normal_font_size", SIZE_OF_TEXT)
	_soldiers.add_theme_font_size_override("bold_font_size", SIZE_OF_TEXT)
	inside.add_child(_soldiers)
	inside.add_child(_label("Military service", WARN, 16))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_service.custom_minimum_size = Vector2(320, 0)
	_service.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_service.focus_mode = Control.FOCUS_NONE
	_service.step = 0.5
	_service.value_changed.connect(func(value: float) -> void:
			economy.of(army.player).service = value / 100.0
			economy.work_out_budget(army.player)
			refresh())
	row.add_child(_service)
	row.add_child(_service_label)
	inside.add_child(row)
	var note := _label("The share of the people who can work that is kept ready. Reservists did their service and work at home until they are called up. New units and replacements for hurt units come from them: with an empty reserve you can build no units, and hurt units stay hurt. A bigger reserve costs money, and long service is unpopular.", DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inside.add_child(note)
	return inside


func _show_soldiers(e: CountryEconomy) -> void:
	var staff := economy.personnel
	var rules := staff.rules()
	var side := army.player
	var training := economy.production.men_in_training(side) * 1.0e6
	var wanted := staff.wanted_reserve(side)
	var rows := [
		["Active", staff.active(side), "in your units%s; they are missing from the workforce" % (
				", %s of them in units being built" % Population.text(training) if training > 0.0 else "")],
		["Reserve", e.reserve, "at home and at work, ready to be called up"],
		["Wounded", e.wounded, "back in the reserve within a few months"],
		["Killed", e.killed, "since the start of the game"],
	]
	var text := "[table=3]"
	for row: Array in rows:
		text += "[cell][b]%s[/b]      [/cell][cell]%s      [/cell][cell][color=#a9ad93]%s[/color][/cell]" % [
				row[0], Population.text(row[1]), row[2]]
	text += "[/table]\n"
	if absf(e.reserve - wanted) < wanted * 0.02 + 100.0:
		text += "The reserve is full."
	else:
		text += "The reserve is %s %s." % ["growing to" if e.reserve < wanted else "shrinking to", Population.text(wanted)]
	if _soldiers.text != text:
		_soldiers.text = text
	_service.max_value = float(rules.service_most) * 100.0
	_service.set_value_no_signal(e.service * 100.0)
	_service_label.text = "%.1f%%  ·  %s reservists  ·  %s a day%s" % [e.service * 100.0,
			Population.text(wanted), CountryEconomy.money(wanted / 1000.0 * float(rules.cost_per_1000)),
			" · unpopular" if e.service > float(rules.popular_up_to) + 0.0001 else ""]


func _make(kind: String) -> void:
	for i in 5 if Input.is_key_pressed(KEY_SHIFT) else 1:
		var f := picked()
		# A base the player picked out of several keeps its units to itself.
		var chosen := f != null and economy.production.places(army.player, economy.production.domain_of(f)).size() > 1
		var refused := economy.production.order(f, kind, chosen) if f != null else economy.production.order_shared(army.player, kind)
		if refused != "":
			economy.message.emit(refused, "warn")
			break
	refresh()


func _label(text: String, colour := Color.WHITE, size_of_text := SIZE_OF_TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_of_text)
	label.add_theme_color_override("font_color", colour)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button
