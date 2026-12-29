## Production: new units. An army base builds ground units, an airfield aircraft,
## a missile plant missile launchers and a shipyard ships.
##
## Each such building (a Facility whose kind has "trains" in data/economy.json)
## works through a queue, one unit at a time. When a unit's turn comes, its
## money and military goods are taken and its men are called up from the
## reserve (see Personnel); if something is missing, the queue waits. A building
## with nothing to do takes over a unit that waits in another one's queue. A
## unit set to repeat is ordered again when it is finished. After its days of
## work the unit stands at the building, ready for orders. What a unit
## costs is in data/units.json.
##
## Newer models come from research (see Research). A unit in the field can be
## given the newest model of its line for part of the price (refit): it takes
## some days, while it stands on its own land, out of battle.
##
## Computer countries follow the same rules: they replace what they lost, and
## raise a bigger army while they are at war.
class_name Production
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A unit is finished.
signal trained(u: Unit, at: Facility)

const MAX_QUEUE := 10
## Computer countries: how often they think about their army (days), how much
## bigger it gets in a war, and the money they keep in hand.
const THINK_EVERY := 3
const WAR_SIZE := 1.5
const KEEP_MONEY := 150.0
## Aircraft units they want of each line once they know how: in peace and in war.
const AIRCRAFT := {"recon": [1, 1], "fighter": [1, 2], "bomber": [1, 2]}
## Air-defence sites they want once they know how: in peace and in war.
const AIR_SITES := [1, 3]
## The same for radar stations and missile sites near their border.
const BORDER_SITES := {"radar_site": [1, 2], "missile_site": [1, 2]}
## Missile launchers they want once they know how: in peace and in war.
const LAUNCHERS := {"missile": [0, 1], "cruise": [0, 1]}
## Tank brigades for each infantry division, once they know tanks.
const TANKS := 0.5

var _economy: Economy
var _politics: PoliticalMap
var _army: Army
# Country id -> { line: how many field units it had at the start }.
var _first_army := {}


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	for c in politics.country_list():
		_first_army[c.id] = {}
	for u in army.units:
		if u.mobile:
			_first_army[u.side][u.line] = _first_army[u.side].get(u.line, 0) + 1


func add_country(id: int) -> void:
	_first_army[id] = {"infantry": 2, "artillery": 1}


# ---------------------------------------------------------------- what can be built

## "land", "air", "missile" or "sea" for a building that makes units, "" for any other.
func domain_of(f: Facility) -> String:
	return _economy.kinds[f.kind].get("trains", "")


## Where a kind of unit is built: "land", "air", "missile" or "sea". Launchers
## march like other ground units, but they come from a missile plant.
func made_in(kind: String) -> String:
	var entry: Dictionary = _army.types.kinds[kind]
	return entry.get("made_in", entry.get("domain", "land"))


## The kind of building that makes the units of a domain.
func building_for(domain: String) -> String:
	for kind: String in _economy.kinds:
		if _economy.kinds[kind].get("trains", "") == domain:
			return kind
	return ""


## The kinds of units of a domain that can be built there at all (forts, radar
## stations and balloon posts cannot), researched or not.
func unit_kinds(domain: String) -> Array[String]:
	var out: Array[String] = []
	for kind: String in _army.types.kinds:
		var entry: Dictionary = _army.types.kinds[kind]
		if entry.has("cost") and not entry.get("site_only", false) and made_in(kind) == domain:
			out.append(kind)
	return out


## The models a country can build now: for each line (infantry, cavalry,
## artillery, tank) the newest one it knows, and the one before it, which is
## cheaper. Newest first.
func models(side: int, domain: String) -> Array[String]:
	var out: Array[String] = []
	for line in lines(domain):
		var known := unit_kinds(domain).filter(func(kind: String) -> bool:
				return _army.types.kinds[kind].get("line", kind) == line and _economy.research.can_make(side, "unit", kind))
		known.sort_custom(func(a: String, b: String) -> bool: return era_of(a) > era_of(b))
		out.append_array(known.slice(0, 2))
	return out


## The lines of units of a domain, in the order of the data file.
func lines(domain: String) -> Array[String]:
	var out: Array[String] = []
	for kind in unit_kinds(domain):
		var line: String = _army.types.kinds[kind].get("line", kind)
		if line not in out:
			out.append(line)
	return out


func line_of(kind: String) -> String:
	return _army.types.kinds[kind].get("line", kind)


func era_of(kind: String) -> int:
	return int(_army.types.kinds[kind].get("era", 0))


## The newest model of a line that a country knows ("" if none).
func newest(side: int, line: String) -> String:
	var best := ""
	for kind: String in _army.types.kinds:
		var entry: Dictionary = _army.types.kinds[kind]
		if entry.get("line", "") == line and (best == "" or era_of(kind) > era_of(best)) \
				and _economy.research.can_make(side, "unit", kind):
			best = kind
	return best


## The first model of a line ("" if there is no such line).
func oldest(line: String) -> String:
	var first := ""
	for kind: String in _army.types.kinds:
		if line_of(kind) == line and (first == "" or era_of(kind) < era_of(first)):
			first = kind
	return first


## A country's buildings that make units of a domain, also those being built.
func places(side: int, domain: String) -> Array[Facility]:
	var out: Array[Facility] = []
	for f in _economy.buildings_of(side):
		if domain_of(f) == domain:
			out.append(f)
	return out


## How many aircraft units can live at an airfield, or on a carrier.
func most_aircraft(f: Facility) -> int:
	return int(_army.navy.arms(f.ship.kind).aircraft) if f.ship != null else int(_economy.kinds.get(f.kind, {}).get("room", 0))


## How many more aircraft units an airfield can take (a unit being
## built counts already).
func room(f: Facility) -> int:
	var left := most_aircraft(f) - int(f.paid)
	for u in _army.aircraft():
		if u.base == f and u.alive:
			left -= 1
	return left


## Days it takes to build a kind of unit.
func days_of(kind: String) -> float:
	return float(_army.types.kinds[kind].days)


## What a new unit costs a country: { "cost": $M, "goods" }. Nothing if
## everything is free for it (see Cheats).
func price_of(side: int, kind: String) -> Dictionary:
	if _army.cheats.has("free", side):
		return {"cost": 0.0, "goods": 0.0}
	var entry: Dictionary = _army.types.kinds[kind]
	return {"cost": float(entry.cost), "goods": float(entry.goods)}


## Days of work done in a day: more with better officers (see Research).
func pace(side: int) -> float:
	return 1.0 + _economy.research.bonus(side, "train")


## Days until the unit being built is finished.
func days_left(f: Facility) -> float:
	return (days_of(f.queue[0]) - f.training) / pace(f.owner)


## Soldiers of one unit of a kind.
func men_of(kind: String) -> int:
	return int(_army.types.kinds[kind].get("men", _economy.people.data.men.get(kind, 0)))


## What a unit of a kind costs a day at medium alert, in $M.
func upkeep_of(kind: String) -> float:
	return float(_army.types.kinds[kind].get("upkeep", _economy.data.military_upkeep.get(kind, 1.0)))


## Millions of men in units that are being built (they are missing from the workforce too).
func men_in_training(side: int) -> float:
	var men := 0
	for f in _economy.buildings_of(side):
		if f.paid:
			men += men_of(f.queue[0])
	return men / 1.0e6


# ---------------------------------------------------------------- orders

## Put a unit in a building's queue. With `only_here` it stays there, also when
## another building is free. Returns "" if it was, or why it was not.
func order(f: Facility, kind: String, only_here := false) -> String:
	var entry: Dictionary = _army.types.kinds.get(kind, {})
	if not entry.has("cost") or entry.get("site_only", false) or made_in(kind) != domain_of(f):
		return "%s cannot build that." % f.name
	if not _economy.research.can_make(f.owner, "unit", kind):
		return "%s needs research first." % entry.name
	if not f.done:
		return "%s is still being built." % f.name
	if f.queue.size() >= MAX_QUEUE:
		return "The queue of %s is full (%d units)." % [f.name, MAX_QUEUE]
	f.add_order(kind, false, only_here)
	_begin_next(f)
	finish_now(f)
	_share_out(f.owner)
	return ""


## Order a unit from whichever building of the country can start on it first,
## so that several army bases share the work. Returns "" or why it was refused.
func order_shared(side: int, kind: String) -> String:
	var best: Facility = null
	var refused := ""
	for f in places(side, made_in(kind)):
		if not f.done or f.queue.size() >= MAX_QUEUE:
			refused = "Every queue is full, or the building is not finished yet."
		elif best == null or days_busy(f) < days_busy(best):
			best = f
	if best == null:
		return refused if refused != "" else "You need %s first." % Words.a(String(
				_economy.kinds[building_for(made_in(kind))].name).to_lower())
	return order(best, kind)


## Buildings with nothing to do take over units that wait behind another one,
## from the one with the most work first.
func _share_out(side: int) -> void:
	for f in _economy.buildings_of(side):
		if not f.done or not f.queue.is_empty() or domain_of(f) == "":
			continue
		if domain_of(f) == "air" and room(f) <= 0:
			continue
		var busiest: Facility = null
		var which := -1
		for other in places(side, domain_of(f)):
			if busiest != null and days_busy(other) <= days_busy(busiest):
				continue
			for i in range(1, other.queue.size()):
				if not other.only_here[i]:
					busiest = other
					which = i
					break
		if busiest == null:
			continue
		f.add_order(busiest.queue[which], busiest.repeats[which])
		busiest.remove_order(which)
		_begin_next(f)


## Days of work still in a building's queue.
func days_busy(f: Facility) -> float:
	var days := -f.training
	for kind in f.queue:
		days += days_of(kind)
	return days


## Take a unit out of the queue. A unit being built gives back the money and
## goods for the days that were not worked yet.
func cancel(f: Facility, index: int) -> void:
	if index < 0 or index >= f.queue.size():
		return
	if index == 0 and f.paid:
		var entry := price_of(f.owner, f.queue[0])
		var left := 1.0 - f.training / days_of(f.queue[0])
		var e := _economy.of(f.owner)
		e.treasury += float(entry.cost) * left
		e.stock.mil += float(entry.goods) * left
		_economy.personnel.send_home(f.owner, men_of(f.queue[0]))
		f.paid = false
		f.training = 0.0
	f.remove_order(index)
	_begin_next(f)
	_share_out(f.owner)


## What the first unit in the queue is waiting for ("" if nothing).
func waiting_for(f: Facility) -> String:
	if f.queue.is_empty() or f.paid:
		return ""
	var entry := price_of(f.owner, f.queue[0])
	var e := _economy.of(f.owner)
	if domain_of(f) == "air" and room(f) <= 0:
		return "room: %d aircraft units live here already" % _economy.kinds[f.kind].room
	if e.treasury < float(entry.cost):
		return "money (%s)" % CountryEconomy.money(entry.cost)
	if e.stock.mil < float(entry.goods):
		return "military goods (%d, in store %d)" % [entry.goods, e.stock.mil]
	if _army.cheats.has("free", f.owner):
		return ""
	if e.reserve < men_of(f.queue[0]):
		return "men (%s, in reserve %s)" % [Population.text(men_of(f.queue[0])), Population.text(e.reserve)]
	# At most this share of the people who can work may be soldiers.
	var soldiers := _economy.people.under_arms(f.owner) + men_of(f.queue[0]) / 1.0e6
	if soldiers > e.population * Population.CAN_WORK * float(_economy.people.data.most_soldiers):
		return "men: too many are soldiers already"
	return ""


## Start building the first unit in the queue if everything for it is there.
func _begin_next(f: Facility) -> void:
	if f.queue.is_empty() or f.paid or waiting_for(f) != "":
		return
	var entry := price_of(f.owner, f.queue[0])
	var e := _economy.of(f.owner)
	e.treasury -= float(entry.cost)
	e.stock.mil -= float(entry.goods)
	_economy.personnel.call_up(f.owner, men_of(f.queue[0]))
	f.paid = true
	f.training = 0.0
	f.told_waiting = false


## If its country builds at once (see Cheats): finish every unit in the queue.
func finish_now(f: Facility) -> void:
	if _army.cheats.has("quick", f.owner):
		for i in f.queue.size():
			if f.paid:
				_finish(f)


# ---------------------------------------------------------------- time

## One game hour for a country (called by Economy).
func hour_passed(side: int) -> void:
	_refit_hour(side)
	var waiting := false
	for f in _economy.buildings_of(side):
		if f.queue.is_empty() or not f.done:
			continue
		waiting = waiting or f.queue.size() > 1
		if not f.paid:
			_begin_next(f)
			finish_now(f)
			if not f.queue.is_empty() and not f.paid and not f.told_waiting and side == _army.player:
				f.told_waiting = true
				message.emit("%s waits for %s." % [f.name, waiting_for(f)], "warn")
			continue
		finish_now(f)
		if f.queue.is_empty() or not f.paid:
			continue
		f.training += pace(side) / _economy.ticks_a_day(side) * f.strength / 100.0  # a bombed building works slowly
		if f.training >= days_of(f.queue[0]) - 1.0e-6:
			_finish(f)
	if waiting:  # looking for a free building takes time, so only if it matters
		_share_out(side)


# ---------------------------------------------------------------- newer weapons

## The newer model a unit could be given now ("" if there is none).
func newer_for(u: Unit) -> String:
	if (not u.mobile and not u.fixed) or u.domain == "sea":
		return ""  # (a ship is what it is)
	var best := newest(u.side, u.line)
	return best if best != "" and era_of(best) > era_of(u.kind) else ""


## What giving a unit another model costs: [$M, military goods].
func refit_price(kind: String) -> Array[float]:
	var share := float(_army.types.refit.cost_share)
	var entry: Dictionary = _army.types.kinds[kind]
	return [float(entry.cost) * share, float(entry.goods) * share]


## Start giving a unit the newest model of its line. Returns "" or why not.
func refit(u: Unit) -> String:
	var to := newer_for(u)
	if u.refit_to != "":
		return "%s is getting new weapons already." % u.name
	if to == "":
		return "%s has the newest weapons you know." % u.name
	var price := [0.0, 0.0] if _army.cheats.has("free", u.side) else refit_price(to)
	var e := _economy.of(u.side)
	if e.treasury < price[0]:
		return "Not enough money: new weapons for %s cost %s." % [u.name, CountryEconomy.money(price[0])]
	if e.stock.mil < price[1]:
		return "Not enough military goods: new weapons for %s take %d." % [u.name, ceili(price[1])]
	e.treasury -= price[0]
	e.stock.mil -= price[1]
	u.refit_to = to
	u.refit_days = 0.0 if _army.cheats.has("quick", u.side) else float(_army.types.refit.days)
	return ""


## Can a unit be worked on now? It must stand still on its own land, and not
## have been in battle for a day.
func can_work_on(u: Unit) -> bool:
	return not u.is_moving() and _army.time - u.last_hit > 288.0 \
			and (_politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) == u.side or (u.base != null and u.base.ship != null))


func _refit_hour(side: int) -> void:
	for u in _army.of_side(side):
		if u.refit_to == "" or not u.alive or not can_work_on(u):
			continue
		u.refit_days -= 1.0 / _economy.ticks_a_day(side)
		if u.refit_days > 1.0e-6:
			continue
		# A newer unit may need fewer men, or more.
		var change := (men_of(u.refit_to) - men_of(u.kind)) * u.strength / 100.0
		if change > 0.0:
			_economy.personnel.call_up(side, change)
		else:
			_economy.personnel.send_home(side, -change)
		_army.types.equip(u, u.refit_to)
		u.refit_to = ""
		if side == _army.player:
			message.emit("%s has its new weapons: %s." % [u.name, _army.equipment_of(u).get("name", "")], "good")


func _finish(f: Facility) -> void:
	var kind := f.queue[0]
	var again := f.repeats[0]
	var here := f.only_here[0]
	f.remove_order(0)
	f.paid = false
	f.training = 0.0
	var u := _army.add_unit(kind, f.owner, _army.navy.launch_place(f) if domain_of(f) == "sea" else f.position)
	if u.domain == "air":
		u.base = f
	if f.owner == _army.player:
		message.emit("%s is ready at %s." % [u.name, f.name], "good")
	trained.emit(u, f)
	if again:
		f.add_order(kind, true, here)
	_begin_next(f)


## The building changed hands (it was `was`'s): the units in its queue are
## lost, and their men get away home.
func captured(f: Facility, was: int) -> void:
	if f.paid:
		_economy.personnel.send_home(was, men_of(f.queue[0]))
	f.clear_orders()
	f.paid = false
	f.training = 0.0
	f.told_waiting = false


# ---------------------------------------------------------------- computer countries

## Once a game day: some of the computer countries look at their army.
func day_passed(side: int, day: int) -> void:
	if side != _army.player and not _politics.countries[side].surrendered and (day + side) % THINK_EVERY == 0 and not _army.cheats.has("still", side):
		_recruit(side)
		_recruit_aircraft(side)
		_recruit_launchers(side)
		_recruit_ships(side)
		_guard_sky(side)
		_guard_border(side)


## How many field units of each line a computer country wants now.
func wanted(side: int) -> Dictionary:
	var at_war := _politics.is_at_war(side)
	var out := {}
	for line: String in _first_army[side]:
		out[line] = ceili(_first_army[side][line] * (WAR_SIZE if at_war else 1.0))
	if newest(side, "tank") != "":
		out["tank"] = maxi(1, ceili(out.get("infantry", 0) * TANKS))
	return out


func _recruit(side: int) -> void:
	var bases := places(side, "land")
	var e := _economy.of(side)
	if bases.is_empty():
		# It lost its army base: build a new one.
		_economy.build_somewhere(side, building_for("land"), KEEP_MONEY)
		return
	var missing := wanted(side)
	for u in _army.of_side(side):
		if u.alive and missing.has(u.line):
			missing[u.line] -= 1
	_order_missing(side, bases, missing, KEEP_MONEY)
	# With money left, one unit at a time gets newer weapons.
	if _army.of_side(side).any(func(u: Unit) -> bool: return u.refit_to != ""):
		return
	var newer := {}  # line -> its newest model, looked up once and not for every unit
	for u in _army.of_side(side):
		if not u.alive or not (u.mobile or u.fixed) or u.domain == "sea":
			continue
		if not newer.has(u.line):
			newer[u.line] = newest(side, u.line)
		var to: String = newer[u.line]
		if to != "" and era_of(to) > era_of(u.kind) and can_work_on(u) \
				and e.treasury > refit_price(to)[0] + KEEP_MONEY * 2.0:
			refit(u)
			return


## An airfield and aircraft, once they know how; the army comes first.
func _recruit_aircraft(side: int) -> void:
	var missing := {}
	for line: String in AIRCRAFT:
		if newest(side, line) != "":
			missing[line] = AIRCRAFT[line][int(_politics.is_at_war(side))]
	if missing.is_empty():
		return
	var fields := places(side, "air")
	if fields.is_empty():
		_economy.build_somewhere(side, building_for("air"), KEEP_MONEY * 2.0, _town_near_border(side))
		return
	for u in _army.of_side(side):
		if u.alive and missing.has(u.line):
			missing[u.line] -= 1
	_order_missing(side, fields, missing, KEEP_MONEY * 2.0)


## A missile plant and launchers, in a war and once they know how.
func _recruit_launchers(side: int) -> void:
	var missing := {}
	for line: String in LAUNCHERS:
		var most: int = LAUNCHERS[line][int(_politics.is_at_war(side))]
		if most > 0 and newest(side, line) != "":
			missing[line] = most
	if missing.is_empty():
		return
	var plants := places(side, "missile")
	if plants.is_empty():
		_economy.build_somewhere(side, building_for("missile"), KEEP_MONEY * 2.0)
		return
	for u in _army.of_side(side):
		if u.alive and u.mobile and missing.has(u.line):
			missing[u.line] -= 1
	_order_missing(side, plants, missing, KEEP_MONEY * 2.0)


## Warships, as many as at the start of the game, and more in a war.
func _recruit_ships(side: int) -> void:
	var missing := _army.navy.wanted(side)
	if missing.is_empty():
		return
	var yards := places(side, "sea")
	if yards.is_empty():
		_economy.build_somewhere(side, building_for("sea"), KEEP_MONEY * 2.0)
		return
	for u in _army.ships_of(side):
		if u.alive and missing.has(u.line):
			missing[u.line] -= 1
	_order_missing(side, yards, missing, KEEP_MONEY * 2.0)


## Air-defence sites beside their towns, the capital first.
func _guard_sky(side: int) -> void:
	if newest(side, "airdef") == "" or _economy.of(side).treasury < _economy.price_of(side, "aa_site") + KEEP_MONEY * 2.0:
		return
	var sites := PackedVector2Array()
	for u in _army.of_side(side):
		if u.alive and u.fixed and u.range_air_km > 0.0:
			sites.append(u.position)
	for f in _economy.buildings_of(side):
		if f.kind == "aa_site":
			sites.append(f.position)
	if sites.size() >= AIR_SITES[int(_politics.is_at_war(side))]:
		return
	var towns := _politics.cities.filter(func(c: City) -> bool: return c.owner == side)
	towns.sort_custom(func(a: City, b: City) -> bool: return a.population > b.population if a.is_capital == b.is_capital else a.is_capital)
	for town: City in towns:
		if Array(sites).any(func(at: Vector2) -> bool: return Globe.distance(at, town.position) < 40.0):
			continue
		var h := _economy.hex_near(side, "aa_site", town.position)
		if h >= 0:
			_economy.build(side, "aa_site", h)
			return


## Radar stations and missile sites beside the towns near the border.
func _guard_border(side: int) -> void:
	for kind: String in BORDER_SITES:
		var line: String = _economy.kinds[kind].becomes
		if newest(side, line) == "" or not _economy.unlocked(side, kind) \
				or _economy.of(side).treasury < _economy.price_of(side, kind) + KEEP_MONEY * 2.0:
			continue
		var have := 0
		for u in _army.of_side(side):
			if u.alive and u.fixed and u.line == line:
				have += 1
		for f in _economy.buildings_of(side):
			if f.kind == kind:
				have += 1
		if have >= BORDER_SITES[kind][int(_politics.is_at_war(side))]:
			continue
		var at := _town_near_border(side)
		var h := _economy.hex_near(side, kind, at) if at != Vector2.INF else -1
		if h >= 0:
			_economy.build(side, kind, h)
			return


## The own town nearest to a foreign one (to an enemy's, in a war): early
## aircraft do not fly far, so their airfield must be near the front.
func _town_near_border(side: int) -> Vector2:
	var war := _politics.is_at_war(side)
	var best := Vector2.INF
	var best_d := INF
	for city in _politics.cities:
		if city.owner != side:
			continue
		for other in _politics.cities:
			if other.owner == side or (war and not _politics.at_war(side, other.owner)):
				continue
			var d := Globe.distance(city.position, other.position)
			if d < best_d:
				best_d = d
				best = city.position
	return best


## Free buildings start on whatever is missing most ({ line: how many }), as
## long as `keep` money is left.
func _order_missing(side: int, bases: Array[Facility], missing: Dictionary, keep: float) -> void:
	var e := _economy.of(side)
	for f in bases:
		for kind: String in f.queue:
			var line: String = _army.types.kinds[kind].get("line", kind)
			missing[line] = missing.get(line, 0) - 1
	for f in bases:
		if not f.done or not f.queue.is_empty() or (domain_of(f) == "air" and room(f) <= 0):
			continue
		var most := ""
		for line: String in missing:
			if missing[line] > 0 and (most == "" or missing[line] > missing[most]):
				most = line
		if most == "":
			break
		var kind := newest(side, most)
		if e.treasury <= float(_army.types.kinds[kind].cost) + keep or order(f, kind) != "":
			break
		missing[most] -= 1
