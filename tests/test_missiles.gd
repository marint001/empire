## Tests for step 10b: missiles against targets on the ground, from launch to
## impact, the air defence that stops them, and radar stations. Run with:
##   godot --headless --path . --script res://tests/test_missiles.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")
const ME := 1

var _failed := 0
var _game: Game
var politics: PoliticalMap
var army: Army
var economy: Economy
var combat: Combat
var missiles: Missiles
var foe := 0
## In the middle of the player's land, and the enemy's.
var here := Vector2.ZERO
var there := Vector2.ZERO
var said: Array[String] = []


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	_game = Game.new(world)
	politics = _game.parts.politics
	army = _game.parts.army
	economy = _game.parts.economy
	combat = _game.parts.combat
	missiles = combat.missiles
	missiles.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	foe = politics.neighbours[ME][0]
	here = politics.capital_of(ME).position
	there = politics.capital_of(foe).position
	_test_data()
	_test_sites()
	_test_orders()
	_test_building()
	_test_troops()
	_test_defence()
	_test_radar()
	_test_fighters()
	_test_alone()
	_test_computer()
	_test_save(world)
	_game.finish()
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _war(on: bool) -> void:
	politics.set_war(ME, foe, on)
	army.wars_changed()


## Take the units of a check off the map again.
func _clear(units: Array) -> void:
	for u: Unit in units:
		u.alive = false
	army.remove_dead()
	combat._deaths = false
	missiles.flights.clear()
	missiles.shots.clear()
	missiles.salvos.clear()
	missiles.look_again()
	said.clear()


func _fly_until_down() -> void:
	for i in 2000:
		if missiles.flights.is_empty():
			return
		army.time += 0.1
		missiles._fly(0.1)


func _test_data() -> void:
	var production := economy.production
	var bad := []
	for kind: String in army.types.kinds:
		var entry: Dictionary = army.types.kinds[kind]
		if entry.has("strike_km"):
			var works := "sea" if entry.get("domain", "land") == "sea" else "missile"
			if economy.research.needed_for("unit", kind) == "" or kind not in production.unit_kinds(works) \
					or int(entry.salvo) < 1 or int(entry.salvos) < 1:
				bad.append(kind)
		if entry.has("radar_km") and (economy.research.needed_for("unit", kind) == "" or kind in production.unit_kinds("missile")):
			bad.append(kind)
	_check(bad.is_empty(), "every launcher comes from research and a missile plant (or a shipyard), radar is only built %s" % [bad])
	_check(production.oldest("missile") == "missile_first" and production.oldest("radar") == "radar_first", "the first model of a line is known")


func _test_sites() -> void:
	economy.of(ME).treasury = 5000.0
	var h := economy.hex_near(ME, "radar_site", here)
	_check(economy.build(ME, "radar_site", h) != "" and economy.build(ME, "missile_site", h) != "", "both sites need research first")
	for id in ["radar_1", "radar_2", "missile_1"]:
		economy.research.learn(ME, id)
	_check(economy.build(ME, "radar_site", h) == "", "then a radar station can be built")
	_check(economy.build(ME, "missile_site", economy.hex_near(ME, "missile_site", here)) == "", "and a missile site beside it")
	for i in 24 * 36:
		economy._tick(ME)
	var radar := army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.radar_km > 0.0)
	var sites := army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.strike_km > 0.0)
	_check(radar.size() == 1 and radar[0].kind == "radar_long" and radar[0].fixed, "the radar station has the newest model")
	_check(sites.size() == 1 and sites[0].kind == "missile_first" and not sites[0].mobile, "the missile site stands: %s" % sites[0].name)
	_check("missile_first" in economy.production.models(ME, "missile") and "radar_long" not in economy.production.models(ME, "missile"),
			"a missile plant builds launchers, but no radar")
	_test_plant()
	_check("180 km" in economy.purpose_text("missile_site", ME) and "280 km" in economy.purpose_text("radar_site", ME), "the build list says how far they reach")
	_clear(radar + sites)


## Launchers come out of their own building, not out of an army base.
func _test_plant() -> void:
	var production := economy.production
	var base: Facility = production.places(ME, "land")[0]
	_check("missile_first" not in production.models(ME, "land") and "cannot build" in production.order(base, "missile_first"),
			"an army base builds no launchers")
	_check("a missile plant first" in production.order_shared(ME, "missile_first"), "without a missile plant there are none")
	var h := economy.hex_near(ME, "missile_plant", here)
	economy.of(ME).treasury = 5000.0
	economy.of(ME).stock.mil = 500.0
	economy.of(ME).reserve = 100000.0
	_check(economy.build(ME, "missile_plant", h) == "", "the plant can be built")
	army.cheats.rules["quick"] = {ME: true}
	economy.finish_now(ME)
	_check(production.order_shared(ME, "missile_first") == "", "and takes an order for a launcher")
	army.cheats.rules.erase("quick")
	var made := army.units.filter(func(u: Unit) -> bool: return u.side == ME and u.mobile and u.kind == "missile_first")
	_check(made.size() == 1 and made[0].domain == "land", "which then marches like other ground units")
	_check("infantry" not in production.models(ME, "missile"), "a missile plant builds nothing else")
	_clear(made)


func _test_orders() -> void:
	var target := army.add_unit("infantry", foe, there)
	var u := army.add_unit("missile_first", ME, Globe.wrap(there + Vector2(100, 0)))
	_check("not at war" in missiles.order_fire(u, target, null), "in peace it does not fire")
	_war(true)
	u.position = Globe.wrap(there + Vector2(400, 0))
	_check("180 km" in missiles.order_fire(u, target, null), "nor at something too far away")
	u.position = Globe.wrap(there + Vector2(100, 0))
	_check(missiles.order_fire(u, target, null) == "", "it fires at an enemy within reach")
	_check(missiles.flights.size() == 2 and is_equal_approx(u.ammo, 50.0), "a salvo of two missiles, half of its load")
	_check("getting ready" in missiles.order_fire(u, target, null), "then it needs some time")
	army.time += 12.0 * 4
	_check(missiles.order_fire(u, target, null) == "" and "loaded" in missiles.why_not(u), "after a second salvo it is empty")
	_clear([u, target])


## One missile, followed from launch to impact.
func _test_building() -> void:
	var town: City = politics.capital_of(foe)
	var f := economy._add(foe, "armybase", economy.hex_near(foe, "armybase", town.position, 90.0), true)
	var u := army.add_unit("missile_exact", ME, Globe.wrap(f.position + Vector2(300, 0)))
	_check(missiles.order_fire(u, null, f) == "", "it fires at a building")
	var one: Dictionary = missiles.flights[0]
	var highest := 0.0
	var way := INF
	var straight := true
	while missiles.flight(one.id) != null:
		army.time += 0.1
		missiles._fly(0.1)
		var share := Missiles.share_of(one)
		highest = maxf(highest, Missiles.height_of(one, share))
		var left := Globe.distance(Missiles.place_of(one, share), one.to)
		straight = straight and left <= way + 0.001
		way = left
	_check(straight and way < 0.01 and highest > 0.99, "it climbs, comes nearer all the time, and comes down on the target")
	_check(one.tracked, "the player sees their own missiles all the way")
	_fly_until_down()
	_check(f.strength < 5.0, "four precise missiles put a building out of action: %d%% left" % f.strength)
	_check(said.size() == 1 and "4 hit" in said[0] and "out of action" in said[0], "and the player hears it: %s" % [said])
	# Early ones are not so precise.
	f.strength = 100.0
	u.ammo = 100.0
	army.time += 1000.0
	army.types.equip(u, "missile_first")
	u.position = Globe.wrap(f.position + Vector2(150, 0))
	var lost := 0.0
	for i in 40:
		f.strength = 100.0
		u.ammo = 100.0
		army.time += 100.0
		missiles.order_fire(u, null, f)
		_fly_until_down()
		lost += (100.0 - f.strength) / 40.0
	_check(lost > 10.0 and lost < 50.0, "a salvo of the first ones takes off %d%% on average" % lost)
	economy.facilities.erase(f)
	economy.buildings_changed()
	_clear([u])


func _test_troops() -> void:
	var target := army.add_unit("infantry", foe, there)
	var near := army.add_unit("infantry", foe, Globe.wrap(there + Vector2(30, 0)))
	var own := army.add_unit("infantry", ME, there)
	var u := army.add_unit("missile_exact", ME, Globe.wrap(there + Vector2(300, 0)))
	combat.scan_contacts()  # (as every sim second)
	missiles.order_fire(u, target, null)
	_fly_until_down()
	_check(target.strength < 60.0 and near.strength == 100.0, "troops at the impact are hurt (%d%% left), others are not" % target.strength)
	_check(own.strength == 100.0, "and never the country's own")
	_clear([target, near, own, u])


## What share of 200 missiles of a kind come through?
func _through(kind: String, guard: Unit) -> float:
	var hit := 0
	var u := army.add_unit(kind, foe, Globe.wrap(here + Vector2(300, 0)))
	var target := army.add_unit("infantry", ME, here)
	missiles.look_again()
	var fired := 0
	for i in 50:
		guard.ammo = 100.0
		guard.strength = 100.0
		u.ammo = 100.0
		target.strength = 100.0
		target.alive = true
		army.time += 1000.0
		missiles._launch(u, here, null, "test", ME)
		# (Only one at a time: how many they stop of a whole salvo is another question.)
		missiles.flights.resize(1)
		var flight: Dictionary = missiles.flights[0]
		missiles.salvos[flight.salvo].left = 2
		_fly_until_down()
		fired += 1
		hit += 1 - int(missiles.salvos[flight.salvo].down)
		missiles.salvos.clear()
	u.alive = false
	target.alive = false
	army.remove_dead()
	combat._deaths = false
	return float(hit) / fired


func _test_defence() -> void:
	var gun := army.add_fixed("aa_gun", ME, "guns", here)
	_check(_through("missile_guided", gun) == 1.0, "guns stop no ballistic missile")
	_clear([gun])
	var old := army.add_fixed("sam_first", ME, "old missiles", here)
	_check(_through("missile_guided", old) == 1.0, "nor do the first air-defence missiles")
	_clear([old])
	var guard := army.add_fixed("sam_layered", ME, "shield", here)
	var alone := _through("missile_guided", guard)
	var alone_cruise := _through("cruise_first", guard)
	var radar := army.add_fixed("radar_modern", ME, "radar", here)
	var helped := _through("missile_guided", guard)
	_check(alone < 0.9 and helped < alone, "a layered shield lets %d%% through, with a radar station %d%%" % [alone * 100, helped * 100])
	_check(alone_cruise < 0.9, "of cruise missiles %d%%" % [alone_cruise * 100])
	guard.ammo = 0.0
	missiles.look_again()
	var u := army.add_unit("missile_guided", foe, Globe.wrap(here + Vector2(300, 0)))
	missiles._launch(u, here, null, "test", ME)
	for i in 300:
		missiles._fly(0.1)
	_check(guard.ammo == 0.0 and missiles.shots.is_empty(), "without ammunition it does nothing")
	_check(said.any(func(t: String) -> bool: return "missiles from" in t and "Impact near" in t), "the player is warned: %s" % [said.slice(0, 1)])
	_clear([guard, radar, u])


## A place within 270 km that the player neither owns nor sees.
func _unseen(around: Vector2) -> Vector2:
	for km in range(265, 60, -20):
		for turn in 24:
			var p := Globe.wrap(around + Vector2(km, 0).rotated(turn * TAU / 24.0))
			if politics.owner_of(HexGrid.hex_at(p.x, p.y)) != ME and not combat.sees(ME, p):
				return p
	return Vector2.INF


func _test_radar() -> void:
	var radar := army.add_fixed("radar_long", ME, "radar", here)
	missiles.look_again()
	_check(missiles.radar_sees(ME, Globe.wrap(here + Vector2(270, 0))) and not missiles.radar_sees(ME, Globe.wrap(here + Vector2(290, 0))), "it sees 280 km far")
	_check(not missiles.radar_sees(ME, Globe.wrap(here + Vector2(200, 0)), true) and missiles.radar_sees(ME, Globe.wrap(here + Vector2(350, 0)), false, true),
			"less far close to the ground, and further high up")
	_check(not missiles.radar_sees(foe, here), "only for its own country")
	# An aircraft over foreign land that nobody else sees.
	_clear([radar])
	var edge := economy.production._town_near_border(ME)
	radar = army.add_fixed("radar_long", ME, "radar", edge)
	missiles.look_again()
	var at := _unseen(edge)
	var plane := army.add_unit("bomber_jet", foe, at)
	plane.flying = true
	army.update_visibility()
	_check(at != Vector2.INF and plane.visible and army.air.spotted(ME, plane), "radar shows an aircraft that nobody else sees")
	radar.strength = 10.0
	army.update_visibility()
	_check(not plane.visible and not army.air.spotted(ME, plane), "a wrecked station does not")
	var tank := army.add_unit("infantry", foe, at)
	radar.strength = 100.0
	army.update_visibility()
	_check(not tank.visible, "troops on the ground are not seen by radar")
	_clear([radar, plane, tank])


## With radar, fighters rise against bombers that are still outside.
func _test_fighters() -> void:
	var sandbox := Sandbox.new(_game.parts)
	var field := sandbox.place_building(ME, "airfield", economy.production._town_near_border(ME))
	var fighter := army.add_unit("fighter_jet", ME, field.position)
	fighter.base = field
	fighter.stance = Unit.Stance.DEFEND
	var at := _unseen(field.position)
	var bomber := army.add_unit("bomber_jet", foe, at)
	bomber.flying = true
	bomber.mission = "strike"
	bomber.aim = field.position
	bomber.target_building = field
	army.air._scramble()
	army.air._rise_on_radar()
	_check(fighter.mission == "", "without radar the fighters do not know that bombers are coming")
	var radar := army.add_fixed("radar_long", ME, "radar", field.position)
	missiles.look_again()
	army.sync()
	army.air._rise_on_radar()
	_check(fighter.mission == "intercept" and fighter.target == bomber and army.air._still_wanted(fighter), "with radar they rise at once")
	fighter.target = null
	bomber.target_building = null
	economy.facilities.erase(field)
	economy.buildings_changed()
	fighter.base = null
	_clear([fighter, bomber, radar])


## Launchers that fire by themselves.
func _test_alone() -> void:
	var f := economy._add(foe, "armybase", economy.hex_near(foe, "armybase", there, 90.0), true)
	var at := Globe.wrap(f.position + Vector2(150, 0))
	var u := army.add_unit("missile_mobile", ME, at)
	var site := army.add_fixed("missile_mobile", ME, "site", at)
	missiles.look_again()
	u.stance = Unit.Stance.DEFEND
	missiles._think(ME)
	_check(missiles.flights.is_empty(), "the player's launchers wait for an order")
	u.stance = Unit.Stance.ATTACK
	missiles._think(ME)
	_check(missiles.flights.size() == 3 and missiles.flights.all(func(m: Dictionary) -> bool: return m.by == u), "set to Attack they fire by themselves; a site does not")
	_game.parts.army_ai._think_unit(u)
	_check(not u.is_moving() and u.target == null, "and they do not march at the enemy")
	_clear([u, site])
	var theirs := army.add_unit("missile_exact", foe, Globe.wrap(here + Vector2(200, 0)))
	missiles.look_again()
	economy.of(foe).stock.mil = 5.0
	missiles._think(foe)
	_check(missiles.flights.is_empty(), "a computer country keeps its last ammunition for its troops")
	economy.of(foe).stock.mil = 500.0
	missiles._think(foe)
	_check(missiles.flights.size() == 4 and missiles.salvos.values()[0].against == ME, "with enough it fires at what matters most: %s" % missiles.salvos.values()[0].what)
	missiles._think(foe)
	_check(missiles.flights.size() == 4, "and then rests")
	economy.facilities.erase(f)
	economy.buildings_changed()
	_clear([theirs])


func _test_computer() -> void:
	var production := economy.production
	var e := economy.of(foe)
	e.treasury = 9000.0
	production._guard_border(foe)
	var of_kind := func(kind: String) -> int:
		return economy.facilities.filter(func(f: Facility) -> bool: return f.kind == kind and f.owner == foe).size()
	_check(of_kind.call("radar_site") + of_kind.call("missile_site") == 0, "a computer country cannot build what it does not know")
	for id in ["radar_1", "missile_1", "missile_2", "missile_3", "cruise_1"]:
		economy.research.learn(foe, id)
	for i in 6:
		production._guard_border(foe)
	_check(of_kind.call("radar_site") == 2 and of_kind.call("missile_site") == 2, "in a war it builds two radar stations and two missile sites")
	e.stock.mil = 2000.0
	e.reserve = 500000.0
	production._recruit_launchers(foe)
	var plants := production.places(foe, "missile")
	_check(plants.size() == 1, "and then a missile plant")
	economy._complete(plants[0])
	production._recruit_launchers(foe)
	_check(plants[0].queue.size() == 1, "which builds launchers: %s" % [plants[0].queue])


## A game saved while missiles are in the air goes on in the same way.
func _test_save(world: WorldMap) -> void:
	var f := economy._add(foe, "armybase", economy.hex_near(foe, "armybase", there, 90.0), true)
	var guard := army.add_fixed("sam_layered", foe, "shield", there)
	var u := army.add_unit("missile_exact", ME, Globe.wrap(f.position + Vector2(300, 0)))
	missiles.look_again()
	missiles.order_fire(u, null, f)
	_game.play(0.02)
	_check(missiles.flights.size() == 4 and guard.alive, "four missiles are in the air")
	var saver := SaveGame.new(_game.parts)
	var state := saver.pack()
	_check(saver.problems.is_empty(), "everything can be saved %s" % saver.problems)
	var other := Game.new(world)
	var loader := SaveGame.new(other.parts)
	loader.unpack(bytes_to_var(var_to_bytes(state)))
	var flying: Missiles = other.parts.combat.missiles
	_check(flying.flights.size() == 4 and flying.flights[0].by is Unit and flying.flights[0].by.name == u.name, "loaded, they are still there")
	_check(var_to_bytes(loader.pack()) == var_to_bytes(state), "saved and loaded, it is the same")
	_game.play(0.15)
	other.play(0.15)
	_check(missiles.flights.is_empty() and var_to_bytes(saver.pack()) == var_to_bytes(loader.pack()), "and both games go on in the same way")
	other.finish()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
