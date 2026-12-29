## NewCountries: countries that are born while you play, and conquered ones that
## rise again.
##
## - On the Earth every country that came after the start date (India, Finland,
##   Ukraine...) is in the list of countries from the beginning, but asleep
##   (Country.unborn). Around the time it became independent in reality it asks
##   whoever holds its capital for independence; sooner when that state is shaky.
##   Its land is what it had in reality, as far as that same country holds it.
## - A computer country says yes or no by its kind of government. The player is
##   asked, and answers in the Government window. A no shakes the state, and may
##   bring an uprising: then the new country begins with a war.
## - A country that has surrendered may rise in the same way, on any map, when its
##   conqueror is shaky or tired of war.
##
## A new country gets the towns, people and buildings that are on its land, the
## technologies of the country it leaves, a share of its money, and a small army.
class_name NewCountries
extends RefCounted

## A country is there (again).
signal born(side: int)

## An uprising begins with an army this many times as large as a peaceful birth.
const REBELS := 1.6
## With fewer hexes than this it is not worth it.
const LEAST_LAND := 2
## A town this near to where the capital was in reality is the capital.
const CAPITAL_KM := 60.0

## Who has asked the player for independence: country id -> the last day to answer.
var demands := {}
## Everybody born since the start: [country id, its hexes], in order. (After
## loading a game the theaters are divided again with this.)
var births: Array = []

var _data := {}
var _parts := {}
var _politics: PoliticalMap
var _army: Army
var _diplomacy: Diplomacy
var _economy: Economy
var _rng := RandomNumberGenerator.new()
var _day := 0
# Country id -> do not ask again before this day.
var _waits := {}


func setup(parts: Dictionary) -> void:
	_parts = parts
	_politics = parts.politics
	_army = parts.army
	_diplomacy = parts.diplomacy
	_economy = parts.economy
	_data = _diplomacy.data.independence
	_rng.randomize()


## Those who could still become a country out of land that `side` holds.
func inside(side: int) -> Array[Country]:
	var out: Array[Country] = []
	for c: Country in _politics.countries.slice(1):
		if (c.unborn or c.surrendered) and _politics.owner_of(_capital_hex(c)) == side \
				and _politics.owner_of(_politics.countries[side].capital_hex) == side and c.code != 0:
			out.append(c)
	return out


# Where its capital would be.
func _capital_hex(c: Country) -> int:
	if c.capital_hex < 0:
		c.capital_hex = Nations.hex_of(c.birth.date, c.code, c.capital_position)
	return c.capital_hex


## The land it would get from `from`.
func claim(c: Country, from: int) -> PackedInt32Array:
	var all := Nations.land_of(c.birth.date, c.code) if c.unborn else MapTables.of_owner(_politics.home, c.id)
	var out := PackedInt32Array()
	for h in all:
		if _politics.owner[h] == from:
			out.append(h)
	return out


# ---------------------------------------------------------------- time

## Once a game day (called by Diplomacy).
func day_passed() -> void:
	if _politics == null:
		return  # a test of diplomacy alone
	_day += 1
	for id: int in demands.keys():
		if _day >= int(demands[id]):
			answer(id, false)
	for c: Country in _politics.countries.slice(1):
		if (c.unborn or c.surrendered) and (_day + c.id) % 30 == 0:
			_month(c)


func _month(c: Country) -> void:
	if demands.has(c.id) or _day < int(_waits.get(c.id, 0)) or _army.cheats.has("still", c.id):
		return
	var often := float(_diplomacy.chances.independence)
	if often <= 0.0:
		return
	var from := _politics.owner_of(_capital_hex(c))
	if from <= 0 or from == c.id or _politics.countries[from].surrendered:
		return
	var holder := _politics.countries[from]
	var shaky := holder.stability < float(_data.shaky) or holder.weariness > float(_data.weary)
	if not c.unborn:
		if shaky and _rng.randf() < float(_data.rises_again) * often:
			_refused(c, from, 1.0)
		return
	var year := Governments.this_year() + _day / 365.0
	var early := float(_data.early_years) if shaky else 0.0
	if year < float(c.birth.from) - early:
		return
	var years := maxf(1.0, float(c.birth.to) - float(c.birth.from))
	var chance := float(_data.after) if year >= float(c.birth.to) else 1.5 / (12.0 * years)
	if _rng.randf() > chance * often * (float(_data.shaky_times) if shaky else 1.0):
		return
	if holder.capital_hex in claim(c, from):
		_waits[c.id] = _day + 3650  # (Yugoslavia cannot leave Serbia)
		return
	_ask(c, from)


func _ask(c: Country, from: int) -> void:
	if from == _army.player:
		demands[c.id] = _day + int(_data.answer_days)
		_diplomacy.message.emit("%s wants to be independent. Answer within %d days in Government (L)." % [c.name, int(_data.answer_days)], "warn")
		_diplomacy.wars_changed.emit()
		return
	var free: bool = _politics.countries[from].government in Governments.FREE
	if _rng.randf() < float(_data.free_agree if free else _data.others_agree):
		make(c.id, from)
	else:
		_refused(c, from, float(_data.uprising))


## The player lets a country go, or not.
func answer(id: int, agree: bool) -> void:
	demands.erase(id)
	var c := _politics.countries[id]
	var from := _politics.owner_of(_capital_hex(c))
	if not (c.unborn or c.surrendered):
		return
	if agree:
		make(id, from)
	else:
		_refused(c, from, float(_data.uprising))
	_diplomacy.wars_changed.emit()


func _refused(c: Country, from: int, uprising: float) -> void:
	_waits[c.id] = _day + int(_data.ask_again_days)
	var holder := _politics.countries[from]
	holder.stability = maxf(0.0, holder.stability - float(_data.refusing_costs))
	if _rng.randf() < uprising:
		make(c.id, from, true)
	elif from == _army.player:
		_diplomacy.message.emit("%s stays yours, but the refusal shakes the state." % c.name, "warn")


# ---------------------------------------------------------------- a birth

## A country leaves `from`, in peace or in an uprising. Returns false if there is
## no land for it.
func make(id: int, from: int, uprising := false) -> bool:
	var c := _politics.countries[id]
	var hexes := claim(c, from) if from > 0 else PackedInt32Array()
	if hexes.size() < LEAST_LAND or not (c.unborn or c.surrendered):
		return false
	demands.erase(id)
	var first := c.unborn
	var people_before := _economy.people.total(from)
	if first:
		_economy.add_country(id, from)
	c.surrendered = false
	c.weariness = 0.0
	c.last_lost_to = 0
	_politics.found(id, hexes, first)
	if first:
		births.append([id, hexes])
		(_parts.army_ai as ArmyAI).add_country(id, hexes)
	_choose_capital(c)
	_diplomacy.add_country(id)
	# Forts and posts on its land go with it.
	for u in _army.of_side(from).duplicate():
		if not u.mobile and _politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) == id:
			u.side = id
	_army.units_changed()
	_politics.find_neighbours_again()
	var year := Governments.this_year() + _day / 365.0
	_diplomacy.governments.begin_country(c, year)
	_economy.settle_in(id, from, clampf(_economy.people.total(id) / maxf(people_before, 0.001), 0.0, 0.9), year)
	_raise_army(c, REBELS if uprising else 1.0)
	_army.look_again()
	if uprising:
		_diplomacy.change_relations(id, from, -200.0)
		_diplomacy.message.emit("Uprising! %s declares its independence from %s." % [c.name, _politics.countries[from].name], "bad" if from == _army.player else "")
		_diplomacy.declare_war(from, id, Diplomacy.UPRISING)
	else:
		_diplomacy.change_relations(id, from, float(_data.thanks))
		_diplomacy.message.emit("%s is independent now%s." % [c.name, "" if from == _army.player else " (it belonged to %s)" % _politics.countries[from].name],
				"good" if from == _army.player else "")
		_bring_home(from, id)
	_army.withdraw(id, from)
	_army.update_visibility()
	(_parts.supply as Supply).update_now(id)
	born.emit(id)
	_diplomacy.wars_changed.emit()
	return true


# In peace the troops of the old country leave by ship. (By land there is often no
# way, and the ports are not theirs any more.)
func _bring_home(side: int, out_of: int) -> void:
	for u in _army.of_side(side):
		if u.mobile and u.domain != "air" and not u.at_sea() and _politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) == out_of:
			_army.put_at(u, _army.own_place_near(u))


# The town where its capital was in reality; if there is none, it is founded.
func _choose_capital(c: Country) -> void:
	var best: City = null
	for city in _politics.towns_of(c.id):
		if best == null or Globe.distance(city.position, c.capital_position) < Globe.distance(best.position, c.capital_position):
			best = city
	if best == null or (Globe.distance(best.position, c.capital_position) > CAPITAL_KM and _politics.owner_of(_capital_hex(c)) == c.id):
		var at := _capital_hex(c) if _politics.owner_of(_capital_hex(c)) == c.id else _politics.hexes_of(c.id)[0]
		best = City.new()
		best.name = c.town_names[0] if not c.town_names.is_empty() else c.name
		best.hex = at
		best.position = HexGrid.center(at)
		best.owner = c.id
		best.population = 0.02
		_politics.add_city(best)
		_economy.people.add_town(best)
	best.is_capital = true
	c.capital_hex = best.hex
	c.capital_position = best.position
	c.cities = [best] as Array[City]
	for city in _politics.towns_of(c.id):
		for other: Country in _politics.countries.slice(1):
			if other != c and city in other.cities and other.cities[0] != city:
				other.cities.erase(city)
		if city != best:
			c.cities.append(city)


# Its first soldiers stand near its towns.
func _raise_army(c: Country, times: float) -> void:
	var millions := _economy.people.total(c.id)
	var count := clampi(roundi(Army.ARMY_SIZE * (0.4 + 0.8 * c.technology) * pow(millions, Army.ARMY_POWER) * float(_data.army) * times), 1, 30)
	var lines := ["infantry", "infantry", "artillery", "infantry", "cavalry"]
	for i in count:
		var kind := _economy.production.newest(c.id, lines[i % lines.size()])
		if kind == "":
			kind = _economy.production.newest(c.id, "infantry")
		if kind == "":
			return
		var town: City = c.cities[i % c.cities.size()]
		var h := _politics.land_hex_near(town.position + Vector2.from_angle(i * 2.4) * (12.0 + 5.0 * i / c.cities.size()),
				func(hex: int) -> bool: return _politics.owner[hex] == c.id)
		var u := _army.add_unit(kind, c.id, HexGrid.center(h) if h >= 0 else town.position)
		u.men = _economy.production.men_of(kind)
		u.home = u.position


## After loading a game: the theaters are divided as at the start; do the births
## again there.
func after_loading() -> void:
	for birth: Array in births:
		(_parts.army_ai as ArmyAI).alerts.theaters.add_country(birth[0], birth[1])
