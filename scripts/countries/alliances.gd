## Alliances: countries that help each other.
##
## - On the Earth the friends of the date are allies from the start
##   (data/earth/nations.json). Later, computer countries that like each other
##   ally by themselves, and the player can offer an alliance in the Diplomacy
##   window. An alliance ends when relations get bad, or when one of the two
##   wants it to.
## - Whoever attacks a country is at war with its allies too. The attacker's
##   allies may join him, but nobody holds it against them if they do not. The
##   player is asked, and has some days to answer.
## - Allies who fight the same enemy may march through each other's land and be
##   supplied there. Land they win back for each other goes to its owner.
## - Allies make peace together: a war between two camps ends for all of them.
##   The player always decides for their own country.
##
## Computer countries look at the allies of a country before they attack it (see
## Diplomacy.worth). The numbers are in data/diplomacy.json.
class_name Alliances
extends RefCounted

## Vector2i(lower id, higher id) -> the day it began.
var pairs := {}
## Allies who ask the player for help: ally id -> {"enemy": id, "until": day,
## "attacked": was the ally attacked (or did it begin the war)}.
var calls := {}

var _data := {}
var _politics: PoliticalMap
var _army: Army
var _diplomacy: Diplomacy
var _affairs: ForeignAffairs
var _rng := RandomNumberGenerator.new()
var _day := 0


func setup(parts: Dictionary) -> void:
	_politics = parts.politics
	_army = parts.army
	_diplomacy = parts.diplomacy
	_affairs = _diplomacy.affairs
	_data = _diplomacy.data.alliances
	(parts.combat as Combat).alliances = self
	_rng.randomize()
	if MapPlan.is_earth():
		for pair: Vector2i in _diplomacy.ties:
			if _diplomacy.ties[pair] == 1:
				pairs[pair] = 0


static func _key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


func allied(a: int, b: int) -> bool:
	return pairs.has(_key(a, b)) and not _politics.countries[a].surrendered and not _politics.countries[b].surrendered


func allies_of(side: int) -> Array[int]:
	var out: Array[int] = []
	for pair: Vector2i in pairs:
		if side in [pair.x, pair.y] and allied(pair.x, pair.y):
			out.append(pair.x + pair.y - side)
	out.sort()
	return out


## Begin an alliance.
func ally(a: int, b: int) -> void:
	if a == b or allied(a, b) or _politics.at_war(a, b):
		return
	pairs[_key(a, b)] = _day
	_tell_of(a, b, "%s and %s are allies now.", "good")
	open_borders()
	_diplomacy.wars_changed.emit()


## End one.
func part(a: int, b: int) -> void:
	if not pairs.has(_key(a, b)):
		return
	pairs.erase(_key(a, b))
	calls.erase(a)
	calls.erase(b)
	_tell_of(a, b, "The alliance of %s and %s is over.", "warn")
	open_borders()
	_diplomacy.wars_changed.emit()


# ---------------------------------------------------------------- the player's offers

## Why a country would not ally with the player ("" if it would).
func objection(side: int, other: int) -> String:
	var c := _politics.countries[other]
	if _politics.at_war(side, other):
		return "You are at war."
	for friend in allies_of(other):
		if _politics.at_war(side, friend):
			return "You are at war with its ally %s." % _politics.countries[friend].name
	var needed := float(_data.needs_relations)
	for enemy in _diplomacy.enemies_of(other):
		if _politics.at_war(side, enemy):
			needed = float(_data.needs_with_enemy)
	if _diplomacy.relations(side, other) < needed:
		return "%s wants relations of %d first (now %d). Envoys help: Theaters, Diplomatic focus." % [
				c.name, int(needed), roundi(_diplomacy.relations(side, other))]
	return ""


## The player offers an alliance. Returns "" or why not.
func offer(other: int) -> String:
	var why := objection(_army.player, other)
	if why == "":
		ally(_army.player, other)
	return why


## The player ends an alliance.
func leave(other: int) -> void:
	part(_army.player, other)
	_diplomacy.change_relations(_army.player, other, -float(_data.leaving_costs))


## The player answers an ally's call.
func answer(friend: int, join: bool) -> void:
	if not calls.has(friend):
		return
	var call: Dictionary = calls[friend]
	calls.erase(friend)
	var player := _army.player
	if join and not _politics.at_war(player, call.enemy):
		var camp := _camp(call.enemy, friend)
		for enemy in camp:
			if not allied(player, enemy):
				_begin_war(player, enemy)
		_diplomacy.change_relations(player, friend, float(_data.helping_earns))
		_diplomacy.message.emit("You join %s in the war against %s." % [_politics.countries[friend].name, _names(camp)], "bad")
		_tell_wars()
	elif not join:
		_diplomacy.change_relations(player, friend, -float(_data.refusing_costs if call.attacked else _data.refusing_attack_costs))
		if call.attacked:
			part(player, friend)
	_diplomacy.wars_changed.emit()


# ---------------------------------------------------------------- war

## A war has begun (called by Diplomacy.declare_war, before anybody is told):
## the allies come in.
func war_began(attacker: int, target: int) -> void:
	if _politics == null or pairs.is_empty():
		return
	if pairs.has(_key(attacker, target)):
		pairs.erase(_key(attacker, target))
	var defenders: Array[int] = [target]
	var attackers: Array[int] = [attacker]
	for friend in allies_of(target):
		if allied(friend, attacker) or _politics.at_war(friend, attacker):
			continue
		if friend == _army.player:
			_call(target, attacker, true)
		elif not _army.cheats.has("still", friend):
			defenders.append(friend)
	for friend in allies_of(attacker):
		if allied(friend, target) or friend in defenders or _politics.at_war(friend, target):
			continue
		if friend == _army.player:
			_call(attacker, target, false)
		elif not _army.cheats.has("still", friend) and _follows(friend, attacker, target):
			attackers.append(friend)
	for a in attackers:
		for b in defenders:
			if not _politics.at_war(a, b) and not allied(a, b):
				_begin_war(a, b)
	if defenders.size() > 1:
		_diplomacy.message.emit("%s stand%s by %s against %s." % [_names(defenders.slice(1)), "s" if defenders.size() == 2 else "",
				_politics.countries[target].name, _politics.countries[attacker].name], "bad" if attacker == _army.player else "good" if target == _army.player else "")
	if attackers.size() > 1:
		_diplomacy.message.emit("%s join%s %s against %s." % [_names(attackers.slice(1)), "s" if attackers.size() == 2 else "",
				_politics.countries[attacker].name, _politics.countries[target].name], "bad" if _army.player in defenders else "good" if attacker == _army.player else "")
	open_borders()


# Does a friend of an attacker join the war?
func _follows(friend: int, attacker: int, target: int) -> bool:
	if not _diplomacy.enemies_of(friend).is_empty() or _diplomacy.relations(friend, attacker) < float(_data.follows_from):
		return false
	var rules := _diplomacy.governments
	var wish := float(_data.follows) - _diplomacy.relations(friend, target) * 0.005 + (0.0 if rules.data.is_empty() else rules.love_of_war(friend))
	return _rng.randf() < wish


func _begin_war(a: int, b: int) -> void:
	_politics.set_war(a, b, true)
	_diplomacy.change_relations(a, b, -float(_diplomacy.data.war_costs_target))
	if _army.player in [a, b]:
		_diplomacy.war_with_player_began(a + b - _army.player)


func _tell_wars() -> void:
	open_borders()
	_army.wars_changed()


func _call(friend: int, enemy: int, attacked: bool) -> void:
	calls[friend] = {"enemy": enemy, "until": _day + int(_data.answer_days), "attacked": attacked}
	_diplomacy.message.emit("Your ally %s %s %s and asks for your help. Answer within %d days in Diplomacy (G)." % [
			_politics.countries[friend].name, "is attacked by" if attacked else "attacks", _politics.countries[enemy].name, int(_data.answer_days)], "bad")


# Everybody who fights beside `side` against `enemy`: itself, and its allies at
# war with that enemy.
func _camp(side: int, enemy: int) -> Array[int]:
	var out: Array[int] = [side]
	for friend in allies_of(side):
		if _politics.at_war(friend, enemy):
			out.append(friend)
	return out


# ---------------------------------------------------------------- peace

## The wars that end together with the one between two countries, as pairs
## Vector2i(lower id, higher id), this one first. The player's own wars only when
## the player is one of the two.
func one_peace(a: int, b: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = [_key(a, b)]
	if _politics == null or pairs.is_empty():
		return out
	var player := _army.player
	var sides := [_camp(a, b), _camp(b, a)]
	if player in [a, b]:
		# The player makes peace with the enemy and everybody beside it; the
		# player's own allies go on, if they like.
		sides[0 if a == player else 1] = [player]
	for x: int in sides[0]:
		for y: int in sides[1]:
			var pair := _key(x, y)
			if _politics.at_war(x, y) and pair not in out and (player in [a, b] or player not in [x, y]):
				out.append(pair)
	return out


## The chance in a month that computer countries end a war of so many pairs.
func chance_of_peace(wars: int) -> float:
	return 0.15 / sqrt(wars)


## Peace between these two: land that belongs to an ally goes home, and friends
## who fight on feel left alone by the player.
func peace_made(ended: Array[Vector2i]) -> void:
	if _politics == null or pairs.is_empty():
		return
	var player := _army.player
	var done := {}
	for pair in ended:
		for side: int in [pair.x, pair.y]:
			if not done.has(side):
				done[side] = true
				liberate(side)
		if player in [pair.x, pair.y]:
			for friend in allies_of(player):
				if _politics.at_war(friend, pair.x + pair.y - player):
					_diplomacy.change_relations(player, friend, -float(_data.separate_peace_costs))
	open_borders()


## Give the land of allies (also of those that had surrendered) back to them. The
## player does this in the Theaters window.
func liberate(side: int) -> void:
	if side == _army.player:
		return
	var homes := {}
	for pair: Vector2i in pairs:
		if side in [pair.x, pair.y]:
			homes[pair.x + pair.y - side] = PackedInt32Array()
	if homes.is_empty():
		return
	for h in _politics.abroad_of(side):
		var home := _politics.home[h]
		if homes.has(home):
			homes[home] = homes[home] + PackedInt32Array([h])
	for home: int in homes:
		if homes[home].size() >= 5:
			var back := _politics.countries[home].surrendered
			_affairs.give_home(side, home, homes[home])
			if back:
				_diplomacy.message.emit("%s has given %s its land back: it is a country again." % [_politics.countries[side].name, _politics.countries[home].name], "good")


## Whose a hex becomes when `side` takes it: an ally's, if it was that ally's at
## the start.
func new_owner(h: int, side: int) -> int:
	if pairs.is_empty():
		return side
	var home := _politics.home[h]
	return home if home > 0 and home != side and allied(side, home) and not _politics.at_war(side, home) else side


## Allies with a common enemy let each other's troops and supplies through.
func open_borders() -> void:
	var fights := {}  # country -> its enemies
	for war: Vector2i in _politics.wars:
		for side: int in [war.x, war.y]:
			if not fights.has(side):
				fights[side] = {}
			fights[side][war.x + war.y - side] = true
	var open := {}
	for pair: Vector2i in pairs:
		if fights.has(pair.x) and fights.has(pair.y) and allied(pair.x, pair.y) and not _politics.at_war(pair.x, pair.y):
			for enemy: int in fights[pair.x]:
				if fights[pair.y].has(enemy):
					open[pair] = true
					break
	var closed := _politics.set_open_borders(open)
	for pair in closed:
		_army.withdraw(pair.x, pair.y)
	if closed.is_empty():
		_army.wars_changed()


# ---------------------------------------------------------------- time

## Once a game day (called by Diplomacy).
func day_passed() -> void:
	if _politics == null:
		return  # a test of diplomacy alone
	_day += 1
	for friend: int in calls.keys():
		if not _politics.at_war(friend, calls[friend].enemy) or _politics.countries[friend].surrendered:
			calls.erase(friend)
		elif _day >= int(calls[friend].until):
			_diplomacy.message.emit("%s waited for your help in vain." % _politics.countries[friend].name, "bad")
			answer(friend, false)
	if _day % 30 == 15:
		_month()


func _month() -> void:
	var player := _army.player
	var number := {}
	for pair: Vector2i in pairs.keys():
		if _diplomacy.relations(pair.x, pair.y) < float(_data.ends_below) and not _politics.at_war(pair.x, pair.y):
			part(pair.x, pair.y)
			continue
		number[pair.x] = number.get(pair.x, 0) + 1
		number[pair.y] = number.get(pair.y, 0) + 1
	for pair in _diplomacy.good_friends(float(_data.computer_from)):
		if player in [pair.x, pair.y] or pairs.has(pair) or number.get(pair.x, 0) >= int(_data.most) or number.get(pair.y, 0) >= int(_data.most):
			continue
		if _politics.countries[pair.x].surrendered or _politics.countries[pair.y].surrendered or _rng.randf() > float(_data.chance):
			continue
		if objection(pair.x, pair.y) == "" and objection(pair.y, pair.x) == "":
			ally(pair.x, pair.y)
			number[pair.x] = number.get(pair.x, 0) + 1
			number[pair.y] = number.get(pair.y, 0) + 1


# ---------------------------------------------------------------- words

func _names(ids: Array[int]) -> String:
	var out := PackedStringArray()
	for id in ids.slice(0, 4):
		out.append(_politics.countries[id].name)
	if ids.size() > 4:
		return ", ".join(out) + " and %d more" % (ids.size() - 4)
	return ", ".join(out.slice(0, -1)) + " and " + out[-1] if out.size() > 1 else out[0]


# News for the player when it is about their country or a neighbour.
func _tell_of(a: int, b: int, text: String, tone: String) -> void:
	var player := _army.player
	var near: PackedInt32Array = _politics.neighbours[player]
	if player in [a, b] or a in near or b in near:
		_diplomacy.message.emit(text % [_politics.countries[a].name, _politics.countries[b].name], tone if player in [a, b] else "")
