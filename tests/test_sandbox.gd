## Tests for sandbox mode: putting units and buildings on the map, money,
## technologies, land, wars, people, the rules, and the ready-made situations.
##   godot --headless --path . --script res://tests/test_sandbox.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0
var _world := WorldMap.new()
var _game: Game
var _army: Army
var _politics: PoliticalMap
var _economy: Economy
var _sandbox: Sandbox


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	_failed += int(not ok)


func _initialize() -> void:
	_world.generate_now(true)
	_new_game()
	_test_units()
	_test_money_and_research()
	_test_land()
	_test_wars()
	_test_people()
	_new_game()
	_test_rules()
	_test_saved()
	_test_situations()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	_game.finish()
	quit(1 if _failed else 0)


func _new_game() -> void:
	if _game != null:
		_game.finish()
	_game = Game.new(_world)
	_army = _game.parts.army
	_politics = _game.parts.politics
	_economy = _game.parts.economy
	_sandbox = Sandbox.new(_game.parts)


func _capital(side: int) -> Vector2:
	return _politics.countries[side].capital_position


func _test_units() -> void:
	var before := _army.of_side(3).size()
	var tanks := _sandbox.place_units(3, "tank_modern", _capital(1), 10)
	_check(tanks.size() == 10 and _army.of_side(3).size() == before + 10, "ten tanks of another country, in the middle of yours")
	var hexes := {}
	for u in tanks:
		var h := HexGrid.hex_at(u.position.x, u.position.y)
		hexes[h] = hexes.get(h, 0) + 1
	_check(hexes.size() == 3 and hexes.values().max() == 4 and tanks.all(func(u: Unit) -> bool:
			return Globe.distance(u.position, _capital(1)) < 25.0), "four in a hex, close together")
	_check(_sandbox.place_units(1, "infantry", Vector2(5, 5)).is_empty(), "none in the middle of the ocean")
	var wings := _sandbox.place_units(2, "fighter_jet", _capital(2), 7)
	_check(wings.size() == 7 and wings.all(func(u: Unit) -> bool: return u.base != null and u.base.owner == 2 and u.base.done),
			"seven fighter wings get airfields of their own")
	_check(_economy.production.room(wings[0].base) >= 0, "not more in one than fit")
	var fort := _sandbox.place_units(1, "fort", _capital(1) + Vector2(50, 0))
	_check(fort.size() == 1 and not fort[0].mobile and fort[0].fixed, "a fort")
	tanks[0].strength = 20.0
	tanks[0].ammo = 3.0
	_sandbox.heal(tanks)
	_sandbox.refill(tanks)
	_check(tanks[0].strength == 100.0 and tanks[0].ammo == 100.0, "healed and supplied")
	_sandbox.move(tanks, _capital(4))
	_check(tanks.all(func(u: Unit) -> bool: return Globe.distance(u.position, _capital(4)) < 25.0), "moved at once")
	_sandbox.remove(tanks)
	_check(_army.of_side(3).size() == before, "and taken away again")
	var lab := _sandbox.place_building(1, "lab", _capital(1))
	_check(lab != null and lab.done and lab.owner == 1, "a building, finished at once")


func _test_money_and_research() -> void:
	_sandbox.set_money(2, 1234.0)
	_sandbox.add_money(2, 1000.0)
	_check(is_equal_approx(_economy.of(2).treasury, 2234.0), "money")
	var other: float = _economy.of(3).stock.oil
	_sandbox.set_goods(2, "", 500.0)
	_sandbox.add_goods(2, "oil", 50.0)
	_check(_economy.of(2).stock.oil == 550.0 and _economy.of(2).stock.coal == 500.0 and _economy.of(3).stock.oil == other, "goods")
	_sandbox.learn(2, "tank_main")
	_check(_economy.research.can_make(2, "unit", "tank_main") and _economy.research.missing(2, "tank_main").is_empty(), "a technology with all it needs")
	_check(not _economy.research.can_make(3, "unit", "tank_main"), "only for that country")
	_sandbox.learn_era(0, 2)
	_check(_politics.country_list().all(func(c: Country) -> bool: return _economy.research.can_make(c.id, "unit", "tank_first")), "an era for the whole world")
	_check(_sandbox.modernise(4) > 0 and _army.of_side(4).any(func(u: Unit) -> bool: return u.kind == "infantry_assault"), "newer weapons for the whole army")


func _test_land() -> void:
	var foe: int = _politics.neighbours[1][0]
	var land := _politics.countries[1].land
	var town: City = _politics.countries[foe].cities[1]
	_sandbox.paint(1, town.position, 40.0)
	_check(town.owner == 1 and _politics.countries[1].land > land and _politics.owner_of(town.hex) == 1, "a town and the land around it change hands without a war")
	_check(_game.parts.combat.stats.land_taken == 0, "which does not count as conquered")
	var far := 0
	for c in _politics.country_list():
		if c.id != 1 and c.id not in _politics.neighbours[1]:
			far = c.id
	_sandbox.paint(1, _politics.own_land_near(far, _capital(far)) , 40.0)
	_check(far in _politics.neighbours[1] and 1 in _politics.neighbours[far], "new land brings new neighbours")
	_sandbox.give_country(8, 7)
	_check(_politics.countries[8].surrendered and _politics.countries[8].land == 0, "a whole country is handed over")
	_check(not _politics.is_at_war(7), "and there is no war after it")
	_sandbox.paint(8, _capital(8), 60.0)
	_check(not _politics.countries[8].surrendered and _politics.countries[8].land > 50, "given land, it is back")
	_game.play(1.5)
	_check(not _politics.countries[8].surrendered, "and it does not give up at once")


func _test_wars() -> void:
	_sandbox.war(3, 5)
	_sandbox.war(3, 6)
	_check(_politics.at_war(3, 5) and _politics.at_war(3, 6), "wars between other countries")
	_sandbox.peace(3, 5)
	_check(not _politics.at_war(3, 5) and _politics.at_war(3, 6), "peace between two")
	_sandbox.peace_with_all(3)
	_check(not _politics.is_at_war(3), "and with everybody")
	_sandbox.set_relations(1, 4, -80.0)
	_check(is_equal_approx(_game.parts.diplomacy.relations(1, 4), -80.0), "relations")


func _test_people() -> void:
	_sandbox.set_population(1, 50.0)
	_check(absf(_economy.people.total(1) - 50.0) < 0.5, "50 million people (%.1f)" % _economy.people.total(1))
	_sandbox.set_approval(1, 20.0)
	_check(_economy.of(1).approval == 20.0, "approval")
	_sandbox.hold(1, "approval", 90.0)
	_sandbox.hold(1, "unemployment", 0.02)
	_sandbox.hold(1, "gdp", 5000.0)
	var richer := _economy.of(2).gdp
	_sandbox.hold(2, "gdp_times", 3.0)
	_check(_economy.of(2).gdp > richer * 2.9, "three times the GDP, at once")
	_game.play(3.0)
	_check(_economy.of(1).approval == 90.0 and _economy.of(1).unemployment == 0.02 and _economy.of(1).gdp == 5000.0,
			"approval, unemployment and GDP stay where they are held")
	_check(_economy.of(1).revenue.inc > 0.0, "and taxes follow the GDP")
	_sandbox.release(1, "approval")
	_game.play(3.0)
	_check(_economy.of(1).approval != 90.0, "let go, approval moves again")


func _test_rules() -> void:
	_sandbox.set_rule("free", 1, true)
	_sandbox.set_rule("quick", 1, true)
	_sandbox.set_rule("unlocked", 1, true)
	_economy.of(1).treasury = 0.0
	var spots := _economy.buildable_hexes("farm", 1)
	var farms := _economy.facilities.size()
	_check(_economy.build(1, "farm", spots[0]) == "" and _economy.facilities.size() == farms + 1 and _economy.facilities[-1].done
			and _economy.of(1).treasury == 0.0, "a building is free and finished at once")
	_check(_economy.of(1).costs.military == 0.0 and _economy.of(1).costs.facilities == 0.0 and _economy.of(2).costs.military > 0.0, "no upkeep, only for that country")
	var base := _economy.production.places(1, "land")[0]
	var count := _army.of_side(1).size()
	_check(_economy.production.order(base, "tank_modern") == "" and _army.of_side(1).size() == count + 1, "a modern tank brigade in 1900, at once")
	_check(_economy.production.order(base, "tank_modern") == "" and _army.of_side(1).size() == count + 2, "and another one")
	_check(_economy.production.order(_economy.production.places(2, "land")[0], "tank_modern") != "", "others need research")

	# Cannot be hurt, always supplied.
	var ours := _sandbox.place_units(1, "infantry", _capital(1) + Vector2(60, 0), 1)[0]
	var theirs := _sandbox.place_units(2, "infantry", _capital(1) + Vector2(60, 0), 1)[0]
	_sandbox.set_rule("unhurt", 1, true)
	_sandbox.set_rule("supplied", 1, true)
	_sandbox.war(1, 2)
	_game.play(1.0)
	_check(ours.strength == 100.0 and (theirs.strength < 60.0 or not theirs.alive), "a unit that cannot be hurt wins its battle (%d to %d)" % [ours.strength, theirs.strength])
	_check(ours.ammo > 60.0, "without running out of ammunition (%d%%)" % ours.ammo)
	_check(theirs.alive or ours.kills == 1, "and its victories are counted")
	_sandbox.set_rule("unhurt", 1, false)
	_army.field.hit(ours, 10.0, null, _army.time)
	_check(ours.strength < 100.0, "the rule can be switched off again")

	# Standing still.
	_sandbox.set_rule("still", 0, true)
	for u in _army.units:
		if u.side == 2 and u.mobile:
			u.target = null
			_army.halt(u)
	var where := {}
	for u in _army.of_side(2):
		where[u] = u.position
	_game.play(4.0)
	_check(where.keys().all(func(u: Unit) -> bool: return u.position == where[u] or not u.alive), "generals that stand still do nothing, in the middle of a war")

	# See everything.
	_sandbox.set_see_all(true)
	_check(_army.units.all(func(u: Unit) -> bool: return u.visible or u.side == 1), "every unit in the world can be seen")
	_sandbox.set_see_all(false)
	_check(not _army.units.all(func(u: Unit) -> bool: return u.visible or u.side == 1), "and no more")


func _test_saved() -> void:
	_army.cheats.sandbox = true
	_sandbox.hold(3, "gdp_times", 2.0)
	var theaters: Theaters = _game.parts.army_ai.alerts.theaters
	theaters.set_theater(1, 0, Theaters.Priority.HIGH)
	theaters.set_zone(1, 5, Theaters.Priority.HIGH, Theaters.Focus.OFFENSIVE)
	var saver := SaveGame.new(_game.parts)
	var state := saver.pack()
	_check(saver.problems.is_empty(), "a sandbox game can be saved %s" % saver.problems)
	var other := Game.new(_world)
	SaveGame.new(other.parts).unpack(bytes_to_var(var_to_bytes(state)))
	var cheats: Cheats = other.parts.army.cheats
	_check(cheats.sandbox and cheats.has("free", 1) and not cheats.has("free", 2) and cheats.hold_or(3, "gdp_times", 1.0) == 2.0, "its rules are saved with it")
	var after: Theaters = other.parts.army_ai.alerts.theaters
	_check(after.priority_of_theater(1, 0) == Theaters.Priority.HIGH and after.focus_of(1, 5) == Theaters.Focus.OFFENSIVE
			and after.zones.size() == theaters.zones.size(), "and what theaters and battle zones were set to")
	other.finish()


## Every situation in the file can be made, and plays on for a while.
func _test_situations() -> void:
	for situation: Dictionary in Situations.list():
		var began := Time.get_ticks_msec()
		_new_game()
		var me := Situations.country_named(_politics, situation.country)
		_army.player = me
		Starts.apply(Starts.find(situation.start), _game.parts)
		var maker := Situations.new(_game.parts, _sandbox)
		maker.make(situation)
		var ok: bool = _army.cheats.sandbox and me > 0
		match String(situation.id):
			"late_game":
				ok = ok and _army.of_side(me).size() >= 4000 and _army.units.size() >= 9000
			"surrender":
				var foe := _politics.countries[Situations.country_named(_politics, situation.foe)]
				ok = ok and foe.land_share() > 0.38 and foe.land_share() < 0.5
			"pocket":
				ok = ok and _army.of_side(me).filter(func(u: Unit) -> bool: return is_equal_approx(u.ammo, 35.0)).size() == 8
			"zones":
				ok = ok and not _game.parts.army_ai.alerts.theaters.to_attack(me).is_empty()
		if situation.id not in ["builder"]:
			ok = ok and _politics.is_at_war(me)
		var made := Time.get_ticks_msec() - began
		_game.play(0.02 if situation.id == "late_game" else 0.5)
		_check(ok and not _politics.countries[me].surrendered, "%s: %d units, made in %.1f s" % [situation.name, _army.units.size(), made / 1000.0])
