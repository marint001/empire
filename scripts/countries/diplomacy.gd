## Diplomacy: wars and peace between countries, war weariness, and surrender.
## Ported from the prototype (declareWar, makePeace, aiDiplomacy, surrender
## and the daily checks in econDaily).
##
## The rules, as in the prototype:
## - Every 30 days the computer countries may make peace with each other
##   (15% chance per war) and one of them may start a war with a neighbour
##   (35% chance; "border dispute"). They never declare war on the player:
##   the player chooses their own wars.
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

var _politics: PoliticalMap
var _army: Army
var _combat: Combat
var _rng := RandomNumberGenerator.new()
var _day_timer := 0.0
var _day := 0


func setup(politics: PoliticalMap, army: Army, combat: Combat) -> void:
	_politics = politics
	_army = army
	_combat = combat
	_rng.randomize()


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
	var text := "%s declared war on %s%s." % [_politics.countries[a].name, _politics.countries[b].name,
			" (%s)" % why if why != "" else ""]
	message.emit(text, "bad" if a == player or b == player else "")
	_army.wars_changed()
	wars_changed.emit()


func make_peace(a: int, b: int) -> void:
	if not _politics.at_war(a, b):
		return
	_politics.set_war(a, b, false)
	var player := _army.player
	message.emit("%s and %s signed a ceasefire." % [_politics.countries[a].name, _politics.countries[b].name],
			"good" if a == player or b == player else "")
	_army.withdraw(a, b)
	wars_changed.emit()


## The player offers peace to a country. Returns true if it was accepted.
func offer_peace(to: int) -> bool:
	var player := _army.player
	if not _politics.at_war(player, to):
		return false
	var c := _politics.countries[to]
	if c.land_share() < 0.85 or c.weariness > 8.0 or _rng.randf() < 0.25:
		make_peace(player, to)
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
	if _day % 30 == 0:
		_ai_diplomacy()


func _ai_diplomacy() -> void:
	var player := _army.player
	for pair: Vector2i in _politics.wars.keys():
		if pair.x != player and pair.y != player and _rng.randf() < 0.15:
			make_peace(pair.x, pair.y)
	if _rng.randf() < 0.35:
		var list := _politics.country_list()
		var a: Country = list[_rng.randi_range(0, list.size() - 1)]
		if a.id == player or a.surrendered:
			return
		var options := []
		for b: int in _politics.neighbours[a.id]:
			if b != player and not _politics.countries[b].surrendered and not _politics.at_war(a.id, b):
				options.append(b)
		if not options.is_empty():
			declare_war(a.id, options[_rng.randi_range(0, options.size() - 1)], "border dispute")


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
	_politics.transfer_all(loser, winner)
	for u in _army.units:
		if u.side != loser:
			continue
		if u.kind == "fort":
			u.side = winner
		else:
			u.alive = false
	_army.remove_dead()
	for pair: Vector2i in _politics.wars.keys():
		if pair.x == loser or pair.y == loser:
			_politics.set_war(pair.x, pair.y, false)
	c.surrendered = true
	c.weariness = 0.0
	country_surrendered.emit(loser, winner)
	_army.wars_changed()
	wars_changed.emit()
	if loser == _army.player:
		message.emit("%s has surrendered to %s. Your country is gone." % [c.name, w.name], "bad")
		player_defeated.emit()
	else:
		message.emit("%s has surrendered. All of its land now belongs to %s." % [c.name, w.name],
				"good" if winner == _army.player else "")
