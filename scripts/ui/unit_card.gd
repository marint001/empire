## UnitCard: everything about a unit in one place: its picture, its name and
## weapons, and a table with its numbers. The window next to the mouse (UnitTip)
## and the one with what is selected (SelectionPanel) both show it. For several
## units it has a line for each, and what they are together.
class_name UnitCard
extends VBoxContainer

const DIM := "a9ad93"
const GOOD := "7ddc6b"
const FAIR := "ffc44d"
const BAD := "ff7a6b"
## How well a unit is protected against rifles and shells, by its armour.
const ARMOUR := ["none", "light", "medium", "heavy"]

var army: Army
var politics: PoliticalMap
var economy: Economy
var supply: Supply
var rating: Rating

var title := RichTextLabel.new()
var data := RichTextLabel.new()

var _head := HBoxContainer.new()
var _picture := UnitArt.Picture.new("infantry", null)
var _flag := TextureRect.new()


## `wide`: its width. (Texts need one before they are shown for the first time,
## or they would be laid out one letter wide and a thousand pixels tall.)
func _init(wide := 400.0) -> void:
	custom_minimum_size.x = wide
	title.custom_minimum_size.x = wide - 152.0
	data.custom_minimum_size.x = wide
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.add_theme_constant_override("separation", 10)
	add_child(_head)
	var frame := PanelContainer.new()
	frame.theme_type_variation = "CardPanel"
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_picture)
	_head.add_child(frame)
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for text: RichTextLabel in [title, data]:
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_font_size_override("normal_font_size", 14)
		text.add_theme_font_size_override("bold_font_size", 14)
	title.add_theme_font_size_override("bold_font_size", 16)
	data.add_theme_constant_override("table_h_separation", 10)
	data.add_theme_constant_override("table_v_separation", 2)
	_head.add_child(title)
	_head.add_child(_flag)
	add_child(data)


## Show these units (at least one). True if the text is another one than before.
func show_units(units: Array[Unit], most := 8) -> bool:
	var u := units[0]
	var one_country := units.all(func(q: Unit) -> bool: return q.side == u.side)
	var country := politics.countries[u.side]
	_flag.visible = one_country
	_flag.texture = Flags.of(country)
	var picture: String = army.types.kinds[u.kind].get("picture", u.kind)
	if _picture.kind != picture or _picture.country != country:
		_picture.kind = picture
		_picture.country = country
		_picture.queue_redraw()
	var changed := _say(title, title_of(u) if units.size() == 1 else title_of_many(units, one_country))
	return _say(data, details(u) if units.size() == 1 else details_of_many(units, most)) or changed


## Write a text, but only if it is a new one: laying it out takes a while.
static func _say(label: RichTextLabel, text: String) -> bool:
	if label.text == text:
		return false
	label.text = text
	return true


## Are its ammunition, orders and so on known to the player?
func is_open(u: Unit) -> bool:
	return u.side == army.player or army.cheats.see_all


## Is it seen now, or only remembered?
func is_known(u: Unit) -> bool:
	return u.side == army.player or not u.mobile or u.visible


func whose(side: int) -> String:
	if side == army.player:
		return "[color=#4dc7ff]Yours[/color]"
	return "[color=#%s]Enemy: at war with you[/color]" % BAD if politics.at_war(army.player, side) \
			else "[color=#c8c8c0]Not at war with you[/color]"


# ---------------------------------------------------------------- one unit

func title_of(u: Unit) -> String:
	var kind: Dictionary = army.types.kinds[u.kind]
	var country := politics.countries[u.side]
	var gear := army.types.equipment(u.kind, country.bloc)
	var lines := PackedStringArray(["[b]%s[/b]" % u.name])
	lines.append("[color=#%s]%s[/color]" % [FAIR, gear.name if not gear.is_empty() else kind.name])
	lines.append("[color=#%s]%s[/color] · %s" % [country.colour.lightened(0.3).to_html(false), country.name, whose(u.side)])
	return "\n".join(lines)


func details(u: Unit) -> String:
	var lines := PackedStringArray()
	if not is_known(u):
		lines.append("[color=#%s]Last seen here; it may have moved.[/color]" % FAIR)
	var level := rating.explained(u)
	if level != "":
		lines.append("Fighting power  %s" % level)
	lines.append(_table(facts(u)))
	if is_open(u):
		lines.append(status(u))
		if u.mobile and (u.fights() or u.domain != "land"):
			lines.append("By itself: [b]%s[/b]%s" % [ForcesBar.stance_name(u.stance),
					" (after your order)" if u.player_order and u.stance != Unit.Stance.HOLD \
					else "" if u.by_hand or u.player_order else " (alert level)"])
	return "\n".join(lines)


## The table: [name, value] for each number that means something for this unit.
func facts(u: Unit) -> Array:
	var out := []
	var open := is_open(u)
	out.append(["Strength", "[color=#%s]%d%%[/color]" % [_colour(u.strength, 60.0, 30.0), ceili(u.strength)]])
	if u.men > 0.0:
		out.append(["Soldiers", "%s / %s" % [grouped(u.men * u.strength / 100.0), grouped(u.men)]])
	if open and u.ammo_days > 0.0:
		out.append(["Ammunition", "[color=#%s]%d%%[/color]" % [_colour(u.ammo, 50.0, Supply.LOW), roundi(u.ammo)]])
	if open and u.fuel_km > 0.0:
		out.append(["Fuel", "[color=#%s]%d%%[/color]" % [_colour(u.fuel, 50.0, 20.0), roundi(u.fuel)]])
	if u.damage_per_day > 0.0:
		out.append(["Against troops", "%d" % roundi(u.damage_per_day)])
		out.append(["Against armour", "%d" % roundi(u.damage_hard)])
		out.append(["Range", "%s km" % str(snappedf(u.range_km, 0.1))])
	if u.domain == "sea":
		out.append_array(_ship_facts(u))
	if u.damage_air > 0.0:
		out.append(["Against aircraft", "%d" % roundi(u.damage_air)])
	if u.missile_km > 0.0:
		out.append(["Missiles reach", "%d km" % roundi(u.missile_km)])
	if u.range_air_km > 0.0:
		out.append(["Range (aircraft)", "%d km" % roundi(u.range_air_km)])
	if u.strike_km > 0.0:
		var entry: Dictionary = army.types.kinds[u.kind]
		out.append(["Missiles fly", "%d km" % roundi(u.strike_km)])
		out.append(["In a salvo", "%d missiles" % int(entry.salvo)])
		out.append(["Usual miss", "%d m" % roundi(float(entry.miss_km) * 1000.0)])
	if u.radar_km > 0.0:
		out.append(["Radar reaches", "%d km" % roundi(u.radar_km)])
	if u.bomb > 0.0:
		out.append(["Bombs", "%d" % roundi(u.bomb)])
	out.append(["Defence", "%.1f" % u.defence])
	out.append(["Armour", ARMOUR[clampi(ceili(u.armour * 3.0), 0, 3)]])
	if u.domain == "land" and is_known(u) and not u.at_sea():
		var left := army.sync().cover(u)
		out.append(["Cover here", "[color=#%s]−%d%% damage[/color]" % [GOOD, roundi((1.0 - left) * 100.0)] if left < 0.995
				else "[color=#%s]+%d%% damage[/color]" % [BAD, roundi((left - 1.0) * 100.0)] if left > 1.005 else "none"])
	if u.mobile:
		out.append(["Speed", "%d km/h" % roundi(u.speed_kmh)])
	if u.domain == "air":
		out.append(["Reach", "%d km" % roundi(army.air.radius_km(u))])
	out.append(["Sees", "%d km" % roundi(u.sight_km * float(army.sight_factor.get(u.side, 1.0)))])
	if open and u.ammo_days > 0.0 and u.domain != "sea" and not u.at_sea() and not u.flying and (u.base == null or u.base.ship == null):
		out.append(["Supply", _supply_word(u)])
	if open:
		out.append(["Upkeep", "%s a day" % CountryEconomy.money(economy.production.upkeep_of(u.kind))])
		if u.kills > 0 or u.mobile:
			out.append(["Destroyed", str(u.kills)])
		if u.base != null:
			out.append(["Lives at", u.base.name])
	return out


## Weapons of a ship, and how far they reach.
func _ship_facts(u: Unit) -> Array:
	var out := []
	var a := army.navy.arms(u.kind)
	if a.guns > 0.0:
		out.append(["Guns", "%d within %d km" % [a.guns, a.guns_km]])
	if a.shore > 0.0:
		out.append(["Against troops", "%d" % a.shore])
	if a.torpedo > 0.0:
		out.append(["Torpedoes", "%d within %d km" % [a.torpedo, a.torpedo_km]])
	if a.sea_missile > 0.0:
		out.append(["Ship missiles", "%d × %d within %d km" % [a.sea_salvo, a.sea_missile, a.sea_missile_km]])
	if a.stops_ship > 0.0:
		out.append(["Stops missiles", "%d%%" % roundi(a.stops_ship * 100.0)])
	if a.depth > 0.0:
		out.append(["Depth charges", "%d" % a.depth])
	if a.sonar_km > 0.0:
		out.append(["Hears submarines", "within %d km" % a.sonar_km])
	if u.deck != null:
		var most := int(a.aircraft)
		out.append(["Aircraft units", "%d of %d" % [most - economy.production.room(u.deck), most]])
	return out


## The table for the command bar: wide and low.
func numbers(u: Unit) -> String:
	return _table(facts(u), 3)


## Names dim, values bright, so many pairs in a row.
func _table(pairs: Array, across := 2) -> String:
	var text := "[table=%d]" % (across * 2)
	for pair: Array in pairs:
		text += "[cell][color=#%s]%s[/color][/cell][cell]%s[/cell]" % [DIM, pair[0], pair[1]]
	for i in posmod(-pairs.size(), across):
		text += "[cell][/cell][cell][/cell]"
	return text + "[/table]"


func _supply_word(u: Unit) -> String:
	var hours := supply.hours_to(u.side, u.position)
	if hours == INF:
		return "[color=#%s]cut off[/color]" % BAD
	var good := supply.quality_of(hours)
	return "[color=#%s]%s[/color], %s" % [GOOD if good > 0.7 else FAIR if good > 0.0 else BAD,
			"good" if good > 0.7 else "thin" if good > 0.0 else "too far", "%d h" % roundi(hours)]


# ---------------------------------------------------------------- several units

func title_of_many(units: Array[Unit], one_country: bool) -> String:
	var lines := PackedStringArray(["[b]%d units[/b]" % units.size()])
	if one_country:
		var country := politics.countries[units[0].side]
		lines.append("[color=#%s]%s[/color] · %s" % [country.colour.lightened(0.3).to_html(false), country.name, whose(country.id)])
	var kinds := {}
	for u in units:
		kinds[u.line] = kinds.get(u.line, 0) + 1
	var words := PackedStringArray()
	for line: String in kinds:
		words.append("%d %s" % [kinds[line], String(ForcesBar.LINES.get(line, "other")).to_lower()])
	lines.append("[color=#%s]%s[/color]" % [DIM, ", ".join(words)])
	return "\n".join(lines)


func details_of_many(units: Array[Unit], most: int) -> String:
	return table_of_many(units, most) + "\n" + sums(units)


## What they are together.
func sums(units: Array[Unit]) -> String:
	var men := 0.0
	var troops := 0.0
	var hard := 0.0
	var air := 0.0
	var guns := 0.0
	var torpedoes := 0.0
	for u in units:
		var part := u.strength / 100.0
		men += u.men * part
		troops += u.damage_per_day * part
		hard += u.damage_hard * part
		air += u.damage_air * part
		if u.domain == "sea":
			var a := army.navy.arms(u.kind)
			guns += float(a.guns) * part
			torpedoes += float(a.torpedo) * part
	if guns + torpedoes > 0.0 and troops <= 0.0:  # only ships
		return _table([["Crew", grouped(men)], ["Guns", grouped(guns)],
				["Torpedoes", grouped(torpedoes)], ["Against aircraft", grouped(air)]])
	return _table([["Soldiers", grouped(men)], ["Against troops", grouped(troops)],
			["Against armour", grouped(hard)], ["Against aircraft", grouped(air)]])


## A line for each unit.
func table_of_many(units: Array[Unit], most: int) -> String:
	var text := "[table=5]"
	for word: String in ["Unit", "Power", "Strength", "Ammo", "Doing"]:
		text += "[cell][color=#%s]%s[/color][/cell]" % [DIM, word]
	for i in mini(units.size(), most):
		var u := units[i]
		var open := is_open(u)
		text += "[cell]%s[/cell][cell]%s[/cell]" % [u.name, rating.dots_text(u)]
		if is_known(u):
			text += "[cell][color=#%s]%d%%[/color][/cell]" % [_colour(u.strength, 60.0, 30.0), ceili(u.strength)]
		else:
			text += "[cell]?[/cell]"
		text += "[cell]%s[/cell]" % ("[color=#%s]%d%%[/color]" % [_colour(u.ammo, 50.0, Supply.LOW), roundi(u.ammo)]
				if open and u.ammo_days > 0.0 else "–")
		text += "[cell]%s[/cell]" % (_short_status(u) if open else "" if is_known(u) else "last seen here")
	text += "[/table]"
	if units.size() > most:
		text += "\n… and %d more" % (units.size() - most)
	return text


## A word or two for the table.
func _short_status(u: Unit) -> String:
	if u.domain == "air":
		return "flying" if u.flying else "at its airfield" if u.base == null or u.base.ship == null else "on deck"
	if u.domain == "sea" and u.recovering:
		return "[color=#%s]%s[/color]" % [FAIR, "sailing home" if u.is_moving() else "in harbour"]
	if u.recovering:
		return "[color=#%s]recovering[/color]" % FAIR
	if u.resupplying:
		return "[color=#%s]resupplying[/color]" % FAIR
	if army.time - u.last_hit < 2.0:
		return "[color=#%s]under fire[/color]" % BAD
	if u.target != null:
		return "attacking"
	if u.at_sea():
		return "at sea"
	return "moving" if u.is_moving() else "holding"


# ---------------------------------------------------------------- what it is doing

## What a unit is doing, in a few words.
func status(u: Unit) -> String:
	if u.domain == "air":
		return army.air.status(u)
	if u.domain == "sea":
		return army.navy.status(u)
	if u.recovering:
		return "[color=#ffc44d]Badly hurt: %s[/color]" % ("falling back to recover" if u.is_moving() else "recovering") \
				+ (" · under fire, slow to get away" if u.is_moving() and army.in_battle(u) else "")
	if u.is_moving() and army.in_battle(u) and u.target == null:
		return "[color=#ffc44d]In a fight: moves slowly until it is out of this hex[/color]"
	if u.resupplying:
		return "[color=#ffc44d]Pulled back to resupply[/color]" + ("" if u.is_moving() else ": filling up")
	if u.range_air_km > 0.0 and army.time - u.last_fired < 2.0:
		return "[color=#ffc44d]Firing into the sky[/color]"
	if u.strike_km > 0.0 and not u.is_moving():
		var why := army.air.why_no_missiles(u)
		# (The card says whose it is already.)
		why = why.trim_prefix(u.name + " is ").trim_prefix(u.name + " has ")
		return "[color=#a5d86a]Ready to fire[/color]" if why == "" else "[color=#ffc44d]%s[/color]" % (why.left(1).to_upper() + why.substr(1))
	if u.radar_km > 0.0:
		return "Watching the sky" if u.strength >= Missiles.BLIND_BELOW else "[color=#ff7a66]Too badly hit to see anything[/color]"
	if not u.mobile:
		return "Fixed installation" + (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if u.at_sea():
		return "At sea, on troop ships" if u.wait_hours <= 0.0 else "Boarding ships"
	if u.target != null:
		var what := "Covering %s: attacking" % u.helping.name if u.helping != null else "Attacking"
		return what + " the %s %s" % [politics.countries[u.target.side].name, u.target.name] \
				+ (" · under fire" if army.time - u.last_hit < 2.0 else "")
	if army.time - u.last_hit < 2.0:
		return "Under fire"
	if u.helping != null:
		return "Covering %s" % (u.helping as Unit).name + (": on the way" if u.is_moving() else "")
	if u.waiting_for_route:
		return "Working out a route…"
	if u.path.is_empty():
		return "Holding position"
	var text := "Moving: about %s to go" % UnitLayer.format_hours(army.hours_left(u))
	if not u.orders.is_empty():
		text += ", then %d more stop%s" % [u.orders.size(), "" if u.orders.size() == 1 else "s"]
	return text


static func _colour(value: float, good: float, fair: float) -> String:
	return GOOD if value > good else FAIR if value >= fair else BAD


## 12500 -> "12,500".
static func grouped(number: float) -> String:
	var digits := str(roundi(number))
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0 and digits[i - 1] != "-":
			out += ","
		out += digits[i]
	return out
