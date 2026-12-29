## Tests for alliances: helping each other, calls to the player, peace together,
## open borders and supplies, and land that goes back to an ally.
##   godot --headless --path . --script res://tests/test_alliances.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	_failed += int(not ok)


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var diplomacy: Diplomacy = game.parts.diplomacy
	var army: Army = game.parts.army
	var supply: Supply = game.parts.supply
	var alliances := diplomacy.alliances
	alliances._rng.seed = 5
	var said: Array[String] = []
	diplomacy.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	army.player = 1
	_check(alliances.pairs.is_empty(), "nobody is allied on the made-up continent of 1900")

	# --- the player's offer
	diplomacy.change_relations(1, 2, -200.0)
	diplomacy.change_relations(1, 2, 110.0)
	_check(alliances.offer(2) != "" and not alliances.allied(1, 2), "a country that hardly knows us refuses: %s" % alliances.objection(1, 2))
	diplomacy.change_relations(1, 2, 50.0)
	_check(alliances.offer(2) == "" and alliances.allied(1, 2) and 1 in alliances.allies_of(2), "a good friend agrees")
	var before := diplomacy.relations(1, 2)
	alliances.leave(2)
	_check(not alliances.allied(1, 2) and diplomacy.relations(1, 2) < before, "leaving it costs relations")

	# --- an attack on a country with allies
	var a := 3
	var b: int = politics.neighbours[a][0]
	if b == 1:
		b = politics.neighbours[a][1]
	var others := politics.country_list().map(func(c: Country) -> int: return c.id).filter(func(id: int) -> bool: return id not in [1, a, b])
	var friend: int = others[0]
	for id: int in politics.neighbours[b]:
		if id in others:
			friend = id
	var alone := diplomacy.worth(a, b)
	alliances.ally(b, friend)
	alliances.ally(b, 1)
	_check(diplomacy.worth(a, b) < alone, "a country with allies looks less worth attacking")
	diplomacy.declare_war(a, b)
	_check(politics.at_war(a, friend), "the ally of the country that is attacked comes in by itself")
	_check(not politics.at_war(a, 1) and alliances.calls.has(b) and alliances.calls[b].attacked, "the player is asked")
	alliances.answer(b, true)
	_check(politics.at_war(a, 1) and alliances.calls.is_empty(), "and is in the war after saying yes")

	# --- open borders and supply
	_check(politics.may_enter(friend, b) and politics.may_enter(1, b) and not politics.may_enter(friend, others[1] if others[1] != friend else others[2]),
			"allies in the same war let each other's troops through, others do not")
	var capital := politics.countries[b].capital_position
	var guest := army.add_unit("infantry", friend, politics.countries[friend].capital_position)
	_check(army.order_move(guest, capital) == "", "troops may march to the ally's capital")
	supply.update_now(friend)
	_check(supply.quality(friend, capital) > 0.0 or supply.hours_to(friend, capital) < INF, "and are supplied there: %.0f hours" % supply.hours_to(friend, capital))
	guest.position = capital
	guest.orders.clear()

	# --- land of an ally that is won back
	var combat: Combat = game.parts.combat
	var hex := politics.countries[b].capital_hex
	var field := -1
	for h in politics.hexes_of(b):
		if h != hex and politics.city_at(h) == null:
			field = h
			break
	combat.take_hex(field, a)
	_check(politics.owner[field] == a, "the enemy takes a field")
	combat.take_hex(field, friend)
	_check(politics.owner[field] == b, "the ally that wins it back gives it to its owner")

	# --- peace together
	var ending := alliances.one_peace(a, b)
	_check(Vector2i(mini(a, friend), maxi(a, friend)) in ending and ending.all(func(p: Vector2i) -> bool: return p.x != 1), "the allies make peace together, but the player decides alone")
	diplomacy.settle(a, b)
	_check(not politics.at_war(a, b) and not politics.at_war(a, friend) and politics.at_war(a, 1), "and so they do")
	_check(not politics.may_enter(friend, b), "then the borders close")
	_check(guest.waiting_for_route or guest.is_moving(), "and the guests march home")
	diplomacy.make_peace(a, 1)

	# --- saying no
	diplomacy.declare_war(a, b)
	_check(alliances.calls.has(b), "asked again")
	before = diplomacy.relations(1, b)
	for i in int(diplomacy.data.alliances.answer_days) + 1:
		alliances.day_passed()
	_check(not alliances.allied(1, b) and diplomacy.relations(1, b) < before - 30.0, "whoever does not answer loses the ally")
	diplomacy.settle(a, b)

	# --- a surrender, and a country that comes back
	alliances.ally(b, friend)
	politics.countries[b].surrendered = false
	diplomacy.declare_war(a, b)
	var land := politics.countries[b].land
	diplomacy.surrender(b, a)
	_check(politics.countries[b].surrendered and politics.at_war(a, friend), "the ally fights on after a surrender")
	diplomacy.surrender(a, friend)
	_check(not politics.countries[b].surrendered and politics.countries[b].land > land * 0.9, "when it wins, its friend gets its land back: %d of %d hexes" % [politics.countries[b].land, land])

	# --- computer countries find each other
	alliances.pairs.clear()
	var free := politics.country_list().filter(func(c: Country) -> bool: return not c.surrendered and c.id != 1)
	diplomacy.change_relations(free[0].id, free[1].id, 200.0)
	for i in 1800:
		alliances.day_passed()
		diplomacy.change_relations(free[0].id, free[1].id, 200.0)
	_check(alliances.allied(free[0].id, free[1].id), "two computer countries that like each other ally within some years")
	diplomacy.change_relations(free[0].id, free[1].id, -150.0)
	for i in 60:
		alliances.day_passed()
	_check(not alliances.allied(free[0].id, free[1].id), "and part when they do not any more")

	# --- saving
	alliances.ally(1, free[0].id)
	var state := SaveGame.new(game.parts).pack()
	var other := Game.new(world)
	SaveGame.new(other.parts).unpack(state)
	_check(other.parts.diplomacy.alliances.allied(1, free[0].id), "a saved game keeps the alliances")
	game.finish()
	other.finish()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)
