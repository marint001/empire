## Tests for countries that are born while you play: independence in peace and by
## an uprising, the player's answer, conquered countries that rise again, saving.
##   godot --headless --path . --script res://tests/test_new_countries.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	_failed += int(not ok)


func _named(politics: PoliticalMap, part: String) -> Country:
	for c: Country in politics.countries.slice(1):
		if part in c.name:
			return c
	return null


func _initialize() -> void:
	MapPlan.use("earth")
	Nations.date = "1947"
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var economy: Economy = game.parts.economy
	var diplomacy: Diplomacy = game.parts.diplomacy
	var army: Army = game.parts.army
	var births := diplomacy.new_countries
	births._rng.seed = 4
	Starts.apply(Starts.find("1947"), game.parts)
	var said: Array[String] = []
	diplomacy.message.connect(func(text: String, _tone: String) -> void: said.append(text))

	# --- before
	var india := _named(politics, "India")
	var algeria := _named(politics, "Algeria")
	var french := _named(politics, "France")
	var british := politics.countries[politics.owner_of(births._capital_hex(india))]
	army.player = french.id
	var living := politics.country_list().size()
	_check(living == 75 and india.unborn and india not in politics.country_list(), "1947: %d countries; India sleeps, held by %s" % [living, british.name])
	_check(politics.countries.size() > 150 and politics.countries.size() <= 254, "%d countries can exist in this game" % (politics.countries.size() - 1))
	_check(births.inside(french.id).any(func(c: Country) -> bool: return c == algeria), "Algeria is inside %s" % french.name)

	# --- in peace
	var people := economy.people.total(british.id)
	var land := british.land
	var took := Time.get_ticks_msec()
	_check(births.make(india.id, british.id), "India becomes independent")
	took = Time.get_ticks_msec() - took
	_check(politics.country_list().size() == living + 1 and not india.unborn and not india.surrendered, "and is a country like the others (%d ms)" % took)
	_check(absf(india.area / 3.0 - 1.0) < 0.15 and british.land == land - india.land, "with its real size: %.2f million km2" % india.area)
	_check(absf(economy.people.total(india.id) + economy.people.total(british.id) - people) < 1.0 and economy.people.total(india.id) > 250.0,
			"%d million people of the %d million went with it" % [roundi(economy.people.total(india.id)), roundi(people)])
	_check(politics.capital_of(india.id) != null and politics.capital_of(india.id).owner == india.id and politics.capital_of(india.id).is_capital,
			"its capital is %s, with %d towns" % [politics.capital_of(india.id).name, india.cities.size()])
	_check(army.of_side(india.id).size() >= 3 and army.of_side(india.id).all(func(u: Unit) -> bool: return politics.owner_of(HexGrid.hex_at(u.position.x, u.position.y)) == india.id),
			"%d units stand on its land" % army.of_side(india.id).size())
	_check(economy.of(india.id).gdp > 0.0 and economy.of(india.id).treasury > 0.0 and economy.of(india.id).known.size() == economy.of(british.id).known.size(),
			"it has an economy and the technology of the country it left")
	_check(india.government == "democracy" and india.leader.name != "", "it is a democracy under %s" % india.leader.name)
	_check(not politics.at_war(india.id, british.id) and diplomacy.relations(india.id, british.id) > 20.0, "the two are friends")
	var theaters: Theaters = game.parts.army_ai.alerts.theaters
	_check(theaters.theaters[theaters.zones[theaters.zone_of_hex[india.capital_hex]].theater].country == india.id, "its land is theaters of its own")

	# --- the player is asked
	births._ask(algeria, french.id)
	_check(births.demands.has(algeria.id) and "Algeria" in said[-1], "the player is asked about Algeria")
	var stability := french.stability
	for i in 300:  # until a refusal brings an uprising
		if not algeria.unborn:
			break
		births._refused(algeria, french.id, 0.4)
	_check(french.stability < stability and politics.at_war(algeria.id, french.id), "refusing shakes the state, and in the end there is an uprising")
	var tunisia := _named(politics, "Tunisia")
	births._ask(tunisia, french.id)
	births.answer(tunisia.id, true)
	_check(not tunisia.unborn and not politics.at_war(tunisia.id, french.id) and births.demands.is_empty(), "agreeing gives Tunisia its independence in peace")

	# --- time does it by itself, and the war goes on without errors
	game.play(3.0)
	for i in 365 * 14:
		births.day_passed()
		for id: int in births.demands.keys():
			births.answer(id, true)
	var now := politics.country_list().size()
	_check(now > 95 and now < 160, "14 years later there are %d countries (in 1962 there were 119)" % now)
	_check(politics.country_list().all(func(c: Country) -> bool: return c.surrendered or (c.land > 0 and politics.capital_of(c.id) != null)), "each has land and a capital")
	game.play(1.0)

	# --- a conquered country rises again
	var poland := _named(politics, "Poland")
	var victim: int = politics.neighbours[poland.id][0]
	diplomacy.alliances.pairs.clear()
	diplomacy.declare_war(victim, poland.id)
	var size := poland.land
	diplomacy.surrender(poland.id, victim)
	_check(poland.surrendered and poland.land == 0, "Poland is conquered by %s" % politics.countries[victim].name)
	for i in 3000:
		politics.countries[victim].stability = 20.0
		births.day_passed()
		if not poland.surrendered:
			break
	_check(not poland.surrendered and poland.land > size * 0.9 and politics.at_war(poland.id, victim), "it rises when its conqueror is shaky")

	# --- saving
	var state := SaveGame.new(game.parts).pack()
	var other := Game.new(world)
	SaveGame.new(other.parts).unpack(state)
	var again: PoliticalMap = other.parts.politics
	_check(again.country_list().size() == politics.country_list().size() and again.countries[india.id].land == india.land
			and absf(other.parts.economy.people.total(india.id) - economy.people.total(india.id)) < 0.5, "a saved game keeps the new countries")
	var zones: Theaters = other.parts.army_ai.alerts.theaters
	_check(zones.theaters.size() == theaters.theaters.size() and zones.home_of(india.capital_hex) == india.id, "and their theaters")
	other.play(0.5)
	game.finish()
	other.finish()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)
