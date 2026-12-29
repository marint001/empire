## ForeignAffairs: what a country's ministers do abroad by themselves, theater by
## theater (the settings are in Theaters), and giving land back.
##
## - Envoys (the diplomatic focus: none, limited, balanced or aggressive offers)
##   make friends: relations with the countries that hold land in the theater
##   rise a little every day, up to a limit.
## - Spies (the espionage priority: none, cautious, moderate or aggressive)
##   watch a few battle zones of the theater each day, so that the units there
##   can be seen; now and then they bring home a technology; and now and then
##   they are caught, which costs relations and stops their work for a while.
## - Both cost a share of the GDP. The numbers are in data/diplomacy.json.
##
## Land that was another country's at the start can be released: it goes back to
## that country, also when it had surrendered: then it is a country again.
class_name ForeignAffairs
extends RefCounted

const LEVELS := 4
## A country is in a theater when it holds this share of its land.
const IN_THEATER := 0.1

var _data := {}
var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _diplomacy: Diplomacy
var _theaters: Theaters
var _economy: Economy
var _rng := RandomNumberGenerator.new()
# Until which day spies lie low after some were caught: "country theater" -> day.
var _hiding := {}
var _day := 0


func setup(parts: Dictionary) -> void:
	_politics = parts.politics
	_army = parts.army
	_combat = parts.combat
	_diplomacy = parts.diplomacy
	_theaters = (parts.army_ai as ArmyAI).alerts.theaters
	_economy = parts.economy
	_economy.affairs = self
	_data = _diplomacy.data
	_rng.randomize()


## What envoys and spies cost a country, in $M a day.
func cost(side: int) -> float:
	var share := 0.0
	for t: int in _theaters.theater_envoys.get(side, {}):
		share += float(_data.envoys.cost[_theaters.envoys_of(side, t)])
	for t: int in _theaters.theater_spies.get(side, {}):
		share += float(_data.spies.cost[_theaters.spies_of(side, t)])
	return share * _economy.of(side).gdp


## The other countries that hold land in a theater.
func countries_in(side: int, theater: int) -> Array[int]:
	var land := {}
	var all := 0
	for zone: int in _theaters.theaters[theater].zones:
		for h: int in _theaters.zones[zone].hexes:
			var who := _politics.owner[h]
			land[who] = land.get(who, 0) + 1
			all += 1
	var out: Array[int] = []
	for who: int in land:
		if who > 0 and who != side and land[who] >= all * IN_THEATER:
			out.append(who)
	out.sort()
	return out


## Once a game day (called by Diplomacy).
func day_passed() -> void:
	if _politics == null:
		return  # a test of diplomacy alone
	_day += 1
	var eyes_side := PackedInt32Array()
	var eyes_at := PackedVector2Array()
	for c in _politics.country_list():
		if c.surrendered:
			continue
		if _theaters.theater_envoys.has(c.id):
			_envoys(c.id)
		if _theaters.theater_spies.has(c.id):
			for p in _spies(c.id):
				eyes_side.append(c.id)
				eyes_at.append(p)
	_army.set_eyes(eyes_side, eyes_at)


func _envoys(side: int) -> void:
	var level_of := {}  # country -> the hardest work in any theater
	for t: int in _theaters.theater_envoys[side]:
		for other in countries_in(side, t):
			level_of[other] = maxi(level_of.get(other, 0), _theaters.envoys_of(side, t))
	for other: int in level_of:
		var level: int = level_of[other]
		var now := _diplomacy.relations(side, other)
		var most := float(_data.envoys.up_to[level])
		if not _politics.at_war(side, other) and now < most:
			_diplomacy.change_relations(side, other, minf(float(_data.envoys.a_month[level]) / 30.0, most - now))


## A day of spying. Returns the places they watch.
func _spies(side: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for t: int in _theaters.theater_spies[side]:
		var level := _theaters.spies_of(side, t)
		var key := "%d %d" % [side, t]
		if _day < _hiding.get(key, 0):
			continue
		var others := countries_in(side, t)
		if others.is_empty():
			continue
		var abroad: Array = _theaters.theaters[t].zones.filter(func(zone: int) -> bool:
				var at: Vector2 = _theaters.zones[zone].middle
				return _politics.owner_of(HexGrid.hex_at(at.x, at.y)) != side)
		for i in mini(int(_data.spies.watch[level]), abroad.size()):
			var zone: int = abroad[_rng.randi_range(0, abroad.size() - 1)]
			abroad.erase(zone)
			out.append(_theaters.zones[zone].middle)
		var target := others[_rng.randi_range(0, others.size() - 1)]
		if _rng.randf() < float(_data.spies.steal_a_month[level]) / 30.0:
			_steal(side, target)
		if _rng.randf() < float(_data.spies.caught_a_month[level]) / 30.0:
			_hiding[key] = _day + int(_data.spies.hide_days)
			_diplomacy.change_relations(side, target, -float(_data.spies.caught_costs[level]))
			if side == _army.player:
				_diplomacy.message.emit("%s has caught some of your spies: relations drop." % _politics.countries[target].name, "bad")
			elif target == _army.player:
				_diplomacy.message.emit("We have caught spies from %s." % _politics.countries[side].name, "warn")
	return out


func _steal(side: int, from: int) -> void:
	var can: Array[String] = []
	for id: String in _economy.of(from).known:
		if not _economy.research.is_known(side, id) and _economy.research.is_open(side, id):
			can.append(id)
	if can.is_empty():
		return
	can.sort()
	var id := can[_rng.randi_range(0, can.size() - 1)]
	if side == _army.player:
		_diplomacy.message.emit("Your spies bring plans home from %s." % _politics.countries[from].name, "good")
	_economy.research.learn(side, id)


# ---------------------------------------------------------------- releasing land

## Give all land in these battle zones that was another country's at the start
## back to that country. Not to one we are at war with. Returns
## { "hexes": how many, "to": the countries, "at_war": hexes kept }.
func release(side: int, which: Array) -> Dictionary:
	var done := {"hexes": 0, "to": [] as Array[int], "at_war": 0}
	var by_home := {}
	for h in _theaters.foreign_land(side, which):
		var home := _politics.home[h]
		if _politics.at_war(side, home):
			done.at_war += 1
			continue
		if not by_home.has(home):
			by_home[home] = PackedInt32Array()
		by_home[home].append(h)
	for home: int in by_home:
		give_home(side, home, by_home[home])
		done.hexes += by_home[home].size()
		done.to.append(home)
	return done


## Give these hexes of `side` back to the country they belong to.
func give_home(side: int, home: int, hexes: PackedInt32Array) -> void:
	var stats := _combat.stats.duplicate()
	for h in hexes:
		_combat.take_hex(h, home)
	_combat.stats = stats  # nobody fought for it
	bring_back(home)
	_diplomacy.change_relations(side, home, minf(float(_data.release_most), hexes.size() * float(_data.release_a_hex)))
	_army.withdraw(side, home)


## A country has been given land. If it had surrendered, it is back in the world.
func bring_back(side: int) -> void:
	var c := _politics.countries[side]
	if c.surrendered:
		c.surrendered = false
		c.last_lost_to = 0
		_economy.of(side).treasury = maxf(_economy.of(side).treasury, float(_economy.data.start.treasury))
	# It would give up at once if it were still measured against its old size.
	# (Then more may come back, piece by piece.)
	c.start_land = c.land if c.land_share() < 0.7 else maxi(c.start_land, c.land)
	_politics.find_neighbours_again()
	_army.remove_dead()
	_army.look_again()
	_army.update_visibility()
