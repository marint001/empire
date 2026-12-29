## Diplomacy: wars and peace between countries, war weariness, and surrender.
## Ported from the prototype (declareWar, makePeace, aiDiplomacy, surrender
## and the daily checks in econDaily).
##
## The rules, as in the prototype:
## - Every 30 days the computer countries may make peace with each other
##   (15% chance per war), relations between countries shift, and each may
##   start a war with a neighbour if that looks worthwhile: bad relations, a
##   weaker or distracted neighbour, no other war on its hands (see worth()).
##   (In the prototype this was pure chance.)
## - They can attack the player too, but not in the first months, and
##   intelligence warns when troops gather at the border. The numbers are in
##   data/diplomacy.json.
## - A computer country that is losing or weary of a war with the player
##   offers peace; the player accepts it in the Diplomacy window.
## - Countries have allies, who come into a war and leave it together: see
##   Alliances.
## - The player can offer peace. It is accepted if the other country has
##   lost more than 15% of its land, is war-weary, or by chance (25%).
## - A country surrenders when it holds less than 35% of the land it started
##   with, or has lost its capital and holds less than 70%. Everything it
##   holds goes to the country that took its capital (or that last took
##   land from it), its field army is disbanded and its forts change sides.
class_name Diplomacy
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A war started or ended (also on surrender).
signal wars_changed
## The player's country surrendered: the game is over.
signal player_defeated
## A country surrendered to another (the economy hands over its goods).
signal country_surrendered(loser: int, winner: int)

const DAY := 288.0  # sim seconds in a game day
const DATA_PATH := "res://data/diplomacy.json"
## Why a war began, when it is nobody else's business.
const UPRISING := "uprising"

## The data file, as read.
var data := {}
## How often things happen by themselves, as chosen for this game: see Chances.
var chances := Chances.usual()
## Countries that have offered the player peace: id -> true.
var peace_offers := {}
## Envoys and spies, theater by theater, and giving land back.
var affairs := ForeignAffairs.new()
## How each country is ruled, and by whom.
var governments := Governments.new()
## Who helps whom.
var alliances := Alliances.new()
## Countries that are born while the game goes on.
var new_countries := NewCountries.new()

var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _rng := RandomNumberGenerator.new()
var _day_timer := 0.0
var _day := 0
# Relations between two countries, Vector2i(lower id, higher id) -> -100 to 100.
var _relations := {}
## On the Earth: who stands together (1) and who hates each other (-1), as
## Vector2i(lower id, higher id). See closeness().
var ties := {}
# Attacks on the player being prepared: attacker id -> the day it comes.
var _plans := {}
# Neighbours alarmed by the player's full alert: id -> the last day it was on.
var _alarmed := {}
# The day each war with the player began: enemy id -> day.
var _war_since := {}
# While the computer countries decide: how strong each is (power() counts units).
var _powers := {}
var _deciding := false


func setup(politics: PoliticalMap, army: Army, combat: Combat) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_rng.randomize()
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if MapPlan.is_earth():
		data.merge(data.earth, true)
		for pair in Nations.pairs(politics, "enemies"):
			ties[pair] = -1
		for pair in Nations.pairs(politics, "friends"):
			ties[pair] = 1
	for a in politics.country_list():
		for b in politics.country_list():
			if a.id < b.id:
				_relations[Vector2i(a.id, b.id)] = _base_relations(a.id, b.id) + _rng.randf_range(-10, 10)


## A country is born: what it thinks of the others.
func add_country(id: int) -> void:
	var birth: String = _politics.countries[id].birth.get("date", "")
	if birth != "":
		for what: Array in [["enemies", -1], ["friends", 1]]:
			for pair in Nations.pairs(_politics, what[0], birth):
				if id in [pair.x, pair.y]:
					ties[pair] = what[1]
	for c in _politics.country_list():
		if c.id != id:
			_relations[Vector2i(mini(c.id, id), maxi(c.id, id))] = _base_relations(c.id, id) + _rng.randf_range(-10, 10)


## Relations between two countries, -100 (hatred) to 100 (friendship).
func relations(a: int, b: int) -> float:
	return _relations.get(Vector2i(mini(a, b), maxi(a, b)), 0.0)


func change_relations(a: int, b: int, by: float) -> void:
	_relations[Vector2i(mini(a, b), maxi(a, b))] = clampf(relations(a, b) + by, -100.0, 100.0)


## Are two countries on the same side? 1: friends, of the same bloc. -1: of the
## other bloc, old enemies. 0: neither (only on the Earth).
func closeness(a: int, b: int) -> int:
	if MapPlan.is_earth():
		return ties.get(Vector2i(mini(a, b), maxi(a, b)), 0)
	return 1 if _politics.countries[a].bloc == _politics.countries[b].bloc else -1


## What relations drift back to.
func _base_relations(a: int, b: int) -> float:
	var base: float = [data.other_bloc, data.get("others", 0), data.same_bloc][closeness(a, b) + 1]
	if b in _politics.neighbours[a]:
		base += data.neighbours
	return base + governments.likeness(a, b)


## How strong a country's field army is: what its units do in battle, by
## their strength. An infantry division at full strength counts for 16.
func power(id: int) -> float:
	if not _deciding:
		return _count_power(id)
	if not _powers.has(id):
		_powers[id] = _count_power(id)
	return _powers[id]


func _count_power(id: int) -> float:
	var sum := 0.0
	for u in _army.of_side(id):
		if u.alive and u.mobile and u.fights():
			sum += u.damage_per_day * u.defence * (1.0 + u.armour) * u.strength / 100.0
		elif u.alive and u.domain == "air":
			sum += (u.damage_air * 0.2 + u.bomb) * u.defence * u.strength / 100.0
	sum += _army.navy.power(id) * float(data.ships_count)
	return sum


## The strength that would stand against a if it attacked b: b and its allies.
func power_against(a: int, b: int) -> float:
	var out := power(b)
	if not alliances.pairs.is_empty():
		for friend in alliances.allies_of(b):
			if friend != a and not alliances.allied(friend, a):
				out += power(friend) * float(data.alliances.counts)
	return out


## Pairs of countries with better relations than this.
func good_friends(above: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for pair: Vector2i in _relations:
		if _relations[pair] >= above:
			out.append(pair)
	return out


## How worthwhile a war against b looks to a (see data/diplomacy.json).
func worth(a: int, b: int) -> float:
	var stronger := power(a) / maxf(power_against(a, b), 1.0) - 1.0
	var score := relations(a, b) / -50.0 + clampf(stronger, -1.0, 1.5) * float(data.strength_weight)
	if not enemies_of(b).is_empty():
		score += data.distracted
	score -= enemies_of(a).size() * float(data.own_war)
	score -= _politics.countries[a].weariness / 10.0
	if not governments.data.is_empty():
		score += governments.love_of_war(a)
	return score


## Called for every fixed simulation step.
func step(dt: float) -> void:
	_day_timer += dt
	if _day_timer >= DAY:
		_day_timer -= DAY
		_daily()


func declare_war(a: int, b: int, why := "") -> void:
	if a == b or _politics.at_war(a, b) or _politics.countries[a].surrendered \
			or _politics.countries[b].surrendered:
		return
	_politics.set_war(a, b, true)
	var player := _army.player
	change_relations(a, b, -data.war_costs_target)
	for c in _politics.country_list():
		if c.id != a and c.id != b and closeness(c.id, b) == 1:
			change_relations(a, c.id, -data.war_costs_bloc)
	if a == player or b == player:
		war_with_player_began(b if a == player else a)
	_plans.erase(a)
	if a == player:
		_plans.erase(b)
	var text := "%s declared war on %s%s." % [_politics.countries[a].name, _politics.countries[b].name,
			" (%s)" % why if why != "" else ""]
	message.emit(text, "bad" if a == player or b == player else "")
	if why != UPRISING:
		alliances.war_began(a, b)
	if (a == player or b == player) and _politics.countries[player].alert.land < Alerts.Level.FULL:
		message.emit("Not all of your units guard the border. Raise the alert level on the page Forces.", "warn")
	_army.wars_changed()
	wars_changed.emit()


func war_with_player_began(enemy: int) -> void:
	_war_since[enemy] = _day
	_plans.erase(enemy)


## A war that was going on already when the game begins (see Starts).
func is_already_at_war(a: int, b: int) -> void:
	_politics.set_war(a, b, true)
	_relations[Vector2i(mini(a, b), maxi(a, b))] = -85.0
	if a == _army.player or b == _army.player:
		_war_since[b if a == _army.player else a] = _day


## They have all been told.
func wars_are_set() -> void:
	if not alliances.pairs.is_empty():
		alliances.open_borders()
	_army.wars_changed()
	wars_changed.emit()


func make_peace(a: int, b: int) -> void:
	if not _politics.at_war(a, b):
		return
	_end_war(a, b)
	var player := _army.player
	message.emit("%s and %s signed a ceasefire." % [_politics.countries[a].name, _politics.countries[b].name],
			"good" if a == player or b == player else "")
	alliances.peace_made([Vector2i(mini(a, b), maxi(a, b))])
	_army.withdraw(a, b)
	wars_changed.emit()


func _end_war(a: int, b: int) -> void:
	_politics.set_war(a, b, false)
	_relations[Vector2i(mini(a, b), maxi(a, b))] = float(data.after_peace)
	peace_offers.erase(a)
	peace_offers.erase(b)
	_politics.waters.give_back(a, b)


## Peace between two countries and everybody who fights beside them (see
## Alliances.one_peace).
func settle(a: int, b: int) -> void:
	var ending := alliances.one_peace(a, b)
	if ending.size() < 2:
		make_peace(a, b)
		return
	for pair in ending:
		_end_war(pair.x, pair.y)
	message.emit("%s and %s signed a ceasefire, and their allies with them." % [_politics.countries[a].name, _politics.countries[b].name],
			"good" if _army.player in [a, b] else "")
	alliances.peace_made(ending)
	for pair in ending:
		_army.withdraw(pair.x, pair.y)
	wars_changed.emit()


## The player offers peace to a country. Returns true if it was accepted.
func offer_peace(to: int) -> bool:
	var player := _army.player
	if not _politics.at_war(player, to):
		return false
	var c := _politics.countries[to]
	if peace_offers.has(to) or c.land_share() < 0.85 or c.weariness > 8.0 or _rng.randf() < 0.25:
		settle(player, to)
		return true
	message.emit("%s refused your peace offer." % c.name, "warn")
	return false


## The countries a country is at war with.
func enemies_of(id: int) -> Array[int]:
	var out: Array[int] = []
	for c in _politics.country_list():
		if _politics.at_war(id, c.id):
			out.append(c.id)
	return out


# ---------------------------------------------------------------- daily

func _daily() -> void:
	_day += 1
	for c in _politics.country_list():
		c.weariness *= 0.98
	_combat.take_pockets()
	for c in _politics.country_list():
		if c.surrendered:
			continue
		var share := c.land_share()
		var capital := _politics.capital_of(c.id)
		var capital_lost := capital != null and capital.owner != c.id
		if share < 0.35 or (capital_lost and share < 0.7):
			surrender(c.id, capital.owner if capital_lost else c.last_lost_to)
	affairs.day_passed()
	governments.day_passed()
	alliances.day_passed()
	new_countries.day_passed()
	_carry_out_plans()
	_react_to_alert()
	if _day % 10 == 0:
		_offer_peace()
	if _day % 30 == 0:
		_ai_diplomacy()


func _ai_diplomacy() -> void:
	_powers.clear()
	_deciding = true
	_decide()
	_deciding = false


func _decide() -> void:
	var player := _army.player
	var looked_at := {}
	for pair: Vector2i in _politics.wars.keys():
		if pair.x == player or pair.y == player or looked_at.has(pair):
			continue
		var together := alliances.one_peace(pair.x, pair.y)
		for other in together:
			looked_at[other] = true
		if _rng.randf() < alliances.chance_of_peace(together.size()):
			settle(pair.x, pair.y)
	# Relations shift: back towards their base, by chance, and by incidents.
	for pair: Vector2i in _relations:
		if _politics.at_war(pair.x, pair.y):
			continue
		var change := (_base_relations(pair.x, pair.y) - relations(pair.x, pair.y)) * 0.05 \
				+ _rng.randf_range(-1, 1) * float(data.drift)
		if pair.y in _politics.neighbours[pair.x] and _rng.randf() < data.incident_chance:
			change -= data.incident
			if pair.x == player or pair.y == player:
				message.emit("A border incident with %s sours relations." %
						_politics.countries[pair.x + pair.y - player].name, "warn")
		change_relations(pair.x, pair.y, change)
	if _day < data.peaceful_days:
		return
	# Each computer country looks at its neighbours for a war worth starting.
	var list := _politics.country_list()
	for i in range(list.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var other := list[i]
		list[i] = list[j]
		list[j] = other
	for a: Country in list:
		if a.id == player or a.surrendered or _plans.has(a.id) or _army.cheats.has("still", a.id):
			continue
		var best := 0
		var best_worth: float = data.threshold
		for b: int in _politics.neighbours[a.id]:
			if _politics.countries[b].surrendered or _politics.at_war(a.id, b) or alliances.pairs.has(Vector2i(mini(a.id, b), maxi(a.id, b))) \
					or (b == player and _day < data.peaceful_days_player) or relations(a.id, b) > float(data.get("least_hatred", 100)):
				continue
			if worth(a.id, b) > best_worth:
				best_worth = worth(a.id, b)
				best = b
		if best == 0 or _rng.randf() > best_worth * float(data.chance) * float(chances.wars):
			continue
		if best == player:
			_plans[a.id] = _day + int(data.warning_days)
			message.emit("Intelligence: %s is gathering troops at your border." % a.name, "bad")
		elif governments.data.is_empty() or governments.ask_for_war(a.id, best) == "":
			declare_war(a.id, best, "border dispute")


## Attacks on the player whose day has come, unless they no longer look worthwhile.
func _carry_out_plans() -> void:
	for id: int in _plans.keys():
		if _day < _plans[id]:
			continue
		_plans.erase(id)
		var c := _politics.countries[id]
		if c.surrendered or _politics.at_war(id, _army.player) or _army.cheats.has("still", id):
			continue
		if worth(id, _army.player) > data.threshold * 0.8:
			declare_war(id, _army.player, "border dispute")
		else:
			message.emit("Intelligence: %s has sent its troops at the border home." % c.name, "good")


## The player's neighbours do not like an army on full alert at their border:
## relations drop, and they put their own army on full alert. During a war
## of the player they understand it.
func _react_to_alert() -> void:
	var player := _army.player
	var high: bool = _politics.countries[player].alert.values().max() >= Alerts.Level.FULL
	var worried := PackedStringArray()
	var calm := PackedStringArray()
	for id: int in _politics.neighbours[player]:
		var c := _politics.countries[id]
		if c.surrendered:
			continue
		if _alarmed.has(id):
			if high or _politics.at_war(player, id):
				_alarmed[id] = _day
				if _day % 10 == 0 and not _politics.is_at_war(player):
					change_relations(player, id, -data.alert_costs_later)
			elif _day - _alarmed[id] >= int(data.alert_calm_days):
				_alarmed.erase(id)
				c.alert.land = Alerts.Level.LOW
				c.alert_facing = 0
				calm.append(c.name)
		elif high and not _politics.is_at_war(player):
			_alarmed[id] = _day
			change_relations(player, id, -data.alert_costs * (0.5 if relations(player, id) > 40.0 else 1.0))
			c.alert.land = Alerts.Level.FULL
			c.alert_facing = player
			worried.append(c.name)
	if not worried.is_empty():
		message.emit("Your full alert alarms %s: relations drop, and troops move to your border." % " and ".join(worried), "bad")
	if not calm.is_empty():
		message.emit("%s: the troops at your border go home." % " and ".join(calm), "good")


## Computer countries that want out of a war with the player say so.
func _offer_peace() -> void:
	for id in enemies_of(_army.player):
		var c := _politics.countries[id]
		var tired := c.land_share() < 0.85 or c.weariness > 6.0 or _day - int(_war_since.get(id, _day)) > 200
		if tired and not peace_offers.has(id) and _rng.randf() < 0.4:
			peace_offers[id] = true
			message.emit("%s offers you peace. Open Diplomacy (G) to accept." % c.name, "good")
			wars_changed.emit()


## A country gives up: all it holds goes to the winner.
func surrender(loser: int, winner: int) -> void:
	var c := _politics.countries[loser]
	if c.surrendered:
		return
	if winner <= 0 or _politics.countries[winner].surrendered or not _politics.at_war(loser, winner):
		winner = 0
		for e in enemies_of(loser):
			if not _politics.countries[e].surrendered:
				winner = e
				break
	if winner == 0:
		return
	var w := _politics.countries[winner]
	alliances.calls.erase(loser)
	_politics.transfer_all(loser, winner)
	for u in _army.units:
		if u.side != loser:
			continue
		if u.kind == "fort":
			u.side = winner
		else:
			u.alive = false
	_army.units_changed()
	_army.remove_dead()
	for pair: Vector2i in _politics.wars.keys():
		if pair.x == loser or pair.y == loser:
			_politics.set_war(pair.x, pair.y, false)
	c.surrendered = true
	c.weariness = 0.0
	country_surrendered.emit(loser, winner)
	if not alliances.pairs.is_empty():
		alliances.liberate(winner)
		alliances.open_borders()
	_army.wars_changed()
	wars_changed.emit()
	if loser == _army.player:
		message.emit("%s has surrendered to %s. Your country is gone." % [c.name, w.name], "bad")
		player_defeated.emit()
	else:
		message.emit("%s has surrendered. All of its land now belongs to %s." % [c.name, w.name],
				"good" if winner == _army.player else "")
