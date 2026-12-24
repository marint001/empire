## Production: new units. An army base trains ground units; airfields and
## shipyards will do the same for aircraft and ships once these are researched.
##
## Each such building (a Facility whose kind has "trains" in data/economy.json)
## works through a queue, one unit at a time. When a unit's turn comes, its
## money and military goods are taken and its men are called up from the
## reserve (see Personnel); if something is missing, the queue waits. After its days of
## training the unit stands at the building, ready for orders. What a unit
## costs is in data/units.json.
##
## Computer countries follow the same rules: they replace what they lost, and
## raise a bigger army while they are at war.
class_name Production
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A unit has finished training.
signal trained(u: Unit, at: Facility)

const MAX_QUEUE := 10
## Computer countries: how often they think about their army (days), how much
## bigger it gets in a war, and the money they keep in hand.
const THINK_EVERY := 3
const WAR_SIZE := 1.5
const KEEP_MONEY := 150.0

var _economy: Economy
var _politics: PoliticalMap
var _army: Army
# Country id -> { kind: how many field units it had at the start }.
var _first_army := {}


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	for c in politics.country_list():
		_first_army[c.id] = {}
	for u in army.units:
		if u.mobile:
			_first_army[u.side][u.kind] = _first_army[u.side].get(u.kind, 0) + 1


# ---------------------------------------------------------------- what can be trained

## "land", "air" or "sea" for a building that trains units, "" for any other.
func domain_of(f: Facility) -> String:
	return _economy.kinds[f.kind].get("trains", "")


## The kind of building that trains units of a domain.
func building_for(domain: String) -> String:
	for kind: String in _economy.kinds:
		if _economy.kinds[kind].get("trains", "") == domain:
			return kind
	return ""


## The kinds of units of a domain that can be trained at all (forts and
## balloon posts cannot), researched or not.
func unit_kinds(domain: String) -> Array[String]:
	var out: Array[String] = []
	for kind: String in _army.types.kinds:
		var entry: Dictionary = _army.types.kinds[kind]
		if entry.has("cost") and entry.get("domain", "land") == domain:
			out.append(kind)
	return out


## A country's buildings that train units of a domain, also those being built.
func places(side: int, domain: String) -> Array[Facility]:
	var out: Array[Facility] = []
	for f in _economy.facilities:
		if f.owner == side and domain_of(f) == domain:
			out.append(f)
	return out


## Days of training for a kind of unit.
func days_of(kind: String) -> float:
	return float(_army.types.kinds[kind].days)


## Soldiers of one unit of a kind.
func men_of(kind: String) -> int:
	return int(_economy.people.data.men.get(kind, 0))


## Millions of men in training in a country (they are missing from the workforce too).
func men_in_training(side: int) -> float:
	var men := 0
	for f in _economy.facilities:
		if f.owner == side and f.paid:
			men += men_of(f.queue[0])
	return men / 1.0e6


# ---------------------------------------------------------------- orders

## Put a unit in a building's queue. Returns "" if it was, or why it was not.
func order(f: Facility, kind: String) -> String:
	var entry: Dictionary = _army.types.kinds.get(kind, {})
	if not entry.has("cost") or entry.get("domain", "land") != domain_of(f):
		return "%s cannot train that." % f.name
	if entry.get("needs_research", false):
		return "%s needs research first." % entry.name
	if not f.done:
		return "%s is still being built." % f.name
	if f.queue.size() >= MAX_QUEUE:
		return "The queue of %s is full (%d units)." % [f.name, MAX_QUEUE]
	f.queue.append(kind)
	_begin_next(f)
	return ""


## Take a unit out of the queue. A unit in training gives back the money and
## goods for the days it did not train yet.
func cancel(f: Facility, index: int) -> void:
	if index < 0 or index >= f.queue.size():
		return
	if index == 0 and f.paid:
		var entry: Dictionary = _army.types.kinds[f.queue[0]]
		var left := 1.0 - f.training / days_of(f.queue[0])
		var e := _economy.of(f.owner)
		e.treasury += float(entry.cost) * left
		e.stock.mil += float(entry.goods) * left
		_economy.personnel.send_home(f.owner, men_of(f.queue[0]))
		f.paid = false
		f.training = 0.0
	f.queue.remove_at(index)
	_begin_next(f)


## What the first unit in the queue is waiting for ("" if nothing).
func waiting_for(f: Facility) -> String:
	if f.queue.is_empty() or f.paid:
		return ""
	var entry: Dictionary = _army.types.kinds[f.queue[0]]
	var e := _economy.of(f.owner)
	if e.treasury < float(entry.cost):
		return "money (%s)" % CountryEconomy.money(entry.cost)
	if e.stock.mil < float(entry.goods):
		return "military goods (%d, in store %d)" % [entry.goods, e.stock.mil]
	if e.reserve < men_of(f.queue[0]):
		return "men (%s, in reserve %s)" % [Population.text(men_of(f.queue[0])), Population.text(e.reserve)]
	# At most this share of the people who can work may be soldiers.
	var soldiers := _economy.people.under_arms(f.owner) + men_of(f.queue[0]) / 1.0e6
	if soldiers > e.population * Population.CAN_WORK * float(_economy.people.data.most_soldiers):
		return "men: too many are soldiers already"
	return ""


## Start training the first unit in the queue if everything for it is there.
func _begin_next(f: Facility) -> void:
	if f.queue.is_empty() or f.paid or waiting_for(f) != "":
		return
	var entry: Dictionary = _army.types.kinds[f.queue[0]]
	var e := _economy.of(f.owner)
	e.treasury -= float(entry.cost)
	e.stock.mil -= float(entry.goods)
	_economy.personnel.call_up(f.owner, men_of(f.queue[0]))
	f.paid = true
	f.training = 0.0
	f.told_waiting = false


# ---------------------------------------------------------------- time

## One game hour for a country (called by Economy).
func hour_passed(side: int) -> void:
	for f in _economy.facilities:
		if f.owner != side or f.queue.is_empty() or not f.done:
			continue
		if not f.paid:
			_begin_next(f)
			if not f.paid and not f.told_waiting and side == _army.player:
				f.told_waiting = true
				message.emit("%s waits for %s." % [f.name, waiting_for(f)], "warn")
			continue
		f.training += 1.0 / 24.0
		if f.training >= days_of(f.queue[0]) - 1.0e-6:
			_finish(f)


func _finish(f: Facility) -> void:
	var kind: String = f.queue.pop_front()
	f.paid = false
	f.training = 0.0
	var u := _army.add_unit(kind, f.owner, f.position)
	if f.owner == _army.player:
		message.emit("%s has finished training at %s." % [u.name, f.name], "good")
	trained.emit(u, f)
	_begin_next(f)


## The building changed hands (it was `was`'s): the units in its queue are
## lost, and the men in training get away home.
func captured(f: Facility, was: int) -> void:
	if f.paid:
		_economy.personnel.send_home(was, men_of(f.queue[0]))
	f.queue.clear()
	f.paid = false
	f.training = 0.0
	f.told_waiting = false


# ---------------------------------------------------------------- computer countries

## Once a game day: some of the computer countries look at their army.
func day_passed(day: int) -> void:
	for c in _politics.country_list():
		if c.id != _army.player and not c.surrendered and (day + c.id) % THINK_EVERY == 0:
			_recruit(c.id)


## How many field units of each kind a computer country wants now.
func wanted(side: int) -> Dictionary:
	var at_war := _politics.is_at_war(side)
	var out := {}
	for kind: String in _first_army[side]:
		out[kind] = ceili(_first_army[side][kind] * (WAR_SIZE if at_war else 1.0))
	return out


func _recruit(side: int) -> void:
	var bases := places(side, "land")
	var e := _economy.of(side)
	if bases.is_empty():
		# It lost its army base: build a new one.
		_economy.build_somewhere(side, building_for("land"), KEEP_MONEY)
		return
	var missing := wanted(side)
	for u in _army.units:
		if u.side == side and u.alive and missing.has(u.kind):
			missing[u.kind] -= 1
	var best: Facility = null
	for f in bases:
		for kind: String in f.queue:
			missing[kind] = missing.get(kind, 0) - 1
		if f.done and f.queue.is_empty() and best == null:
			best = f
	if best == null:
		return
	var most := ""
	for kind: String in missing:
		if missing[kind] > 0 and (most == "" or missing[kind] > missing[most]):
			most = kind
	if most != "" and e.treasury > float(_army.types.kinds[most].cost) + KEEP_MONEY:
		order(best, most)
