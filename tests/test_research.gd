## Tests for research: the tree, the list, money and centres, what technologies
## give, newer weapons for units in the field, and tanks in battle. (How the
## computer countries use it is in test_research_years.gd.) Run with:
##   godot --headless --path . --script res://tests/test_research.gd
extends SceneTree

const DAY := 24

var _failed := 0
var politics := PoliticalMap.new()
var army := Army.new()
var economy := Economy.new()
var research: Research


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	politics.setup(world)
	army.setup(world, politics)
	army.player = 1
	economy.setup(world, politics, army)
	var works := RoadWorks.new()
	works.setup(politics, army, economy)
	research = economy.research
	var production := economy.production
	var said: Array[String] = []
	research.message.connect(func(text: String, _tone: String) -> void: said.append(text))
	var e := economy.of(1)

	# --- the tree itself
	var bad := []
	for id: String in research.techs:
		var tech: Dictionary = research.techs[id]
		for need: String in tech.needs:
			if not research.techs.has(need) or int(research.techs[need].era) > int(tech.era) \
					or (research.is_soon(need) and not research.is_soon(id)):
				bad.append(id)
		for kind: String in tech.gives.get("unit", []):
			var entry: Dictionary = army.types.kinds.get(kind, {})
			if entry.is_empty() or int(entry.era) != int(tech.era) or entry.equipment.size() != 2 or not entry.has("men"):
				bad.append(kind)
		for kind: String in tech.gives.get("make", {}).keys() + tech.gives.get("building", []):
			if not economy.kinds.has(kind):
				bad.append(kind)
		if not research.is_soon(id) and research.gives_text(id) == "":
			bad.append(id + " gives nothing")
	_check(bad.is_empty(), "every technology fits in the tree %s" % [bad])
	# Newer models of a line are better, and all can be reached.
	var worse := []
	for line in production.lines("land"):
		var kinds := production.unit_kinds("land").filter(func(k: String) -> bool: return army.types.kinds[k].line == line)
		kinds.sort_custom(func(a: String, b: String) -> bool: return production.era_of(a) < production.era_of(b))
		for i in range(1, kinds.size()):
			var a: Dictionary = army.types.kinds[kinds[i - 1]]
			var b: Dictionary = army.types.kinds[kinds[i]]
			if (a.has("damage_per_day") and line != "airdef" and b.damage_per_day <= a.damage_per_day) or b.get("defence", 1.0) <= a.get("defence", 1.0) or b.cost <= a.cost:
				worse.append(kinds[i])
	_check(worse.is_empty(), "every newer model is stronger and dearer than the one before %s" % [worse])

	# --- the list
	_check(research.centres(1) == 2, "a country starts with two research centres")
	_check(research.active(1).is_empty() and research.spending(1) == 0.0, "with nothing to do they cost no research money")
	research.hour_passed(1)
	_check(said.size() == 1 and "nothing to do" in said[0], "the player is told")
	_check(research.add(1, "tank_first") == "", "tanks go on the list")
	_check(e.research_queue.size() == 5 and e.research_queue[-1] == "tank_first",
			"with everything they need before them: %s" % [e.research_queue])
	_check(research.add(1, "sea_1") == "" and "sea_1" in e.research_queue, "warships can be researched")
	research.remove(1, "sea_1")
	var active := research.active(1)
	_check(active.size() == 2, "two centres work on two of them: %s" % [active])
	_check(active.all(func(id: String) -> bool: return research.missing(1, id).is_empty()), "that need nothing first")
	research.remove(1, "machine_guns")
	_check("tank_first" not in e.research_queue and "petrol_engine" in e.research_queue,
			"taking machine guns off takes the tanks off too: %s" % [e.research_queue])
	research.add(1, "tank_first")
	research.put_first(1, "petrol_engine")
	_check(e.research_queue[0] == "petrol_engine", "one can be put first")

	# --- auto research
	var auto := economy.of(4)
	army.player = 4
	research.hour_passed(4)
	_check(auto.research_queue.is_empty(), "without auto research the player's centres wait")
	research.set_auto(4, "technology", true)
	_check(research.active(4).size() == 2, "auto research gives every centre work at once: %s" % [auto.research_queue])
	research.learn(4, auto.research_queue[0])
	research.hour_passed(4)
	_check(research.active(4).size() == 2, "and again when one is finished")
	_check(auto.research_queue.all(func(id: String) -> bool: return research._tab_of[id] == "technology"),
			"only from the technology half: %s" % [auto.research_queue])
	research.set_auto(4, "technology", false)
	auto.research_queue.clear()
	research.hour_passed(4)
	_check(auto.research_queue.is_empty(), "switched off, it stops")
	research.set_auto(4, "units", true)
	var wanted := research._wanted_in(4, "units")
	_check(auto.research_queue.size() >= 2 and auto.research_queue.all(func(id: String) -> bool: return wanted.has(id)),
			"only arms: %s" % [auto.research_queue])
	_check(wanted.has("petrol_engine") and not wanted.has("hygiene"), "arms also need petrol engines, but not clean water")
	auto.research_queue.clear()
	research.set_auto(4, "technology", true)
	var halves := research.active(4).map(func(id: String) -> String: return research._tab_of[id])
	_check("technology" in halves and research.active(4).size() == 2, "with both on, the centres share the work: %s" % [auto.research_queue])
	research.set_auto(4, "technology", false)
	research.set_auto(4, "units", false)
	auto.research_queue.clear()
	army.player = 1

	# --- money and time
	economy._tick(1)
	economy.set_rate(1, "rnd", 0.15)
	var most := research.most_a_day(1, "petrol_engine")
	_check(is_equal_approx(research.shares(1).petrol_engine, most), "a technology uses at most $%.2fM a day" % most)
	_check(e.costs.rnd < e.gdp * 0.15, "money nobody can use stays in the treasury")
	var days := _days_to_learn(1, "petrol_engine", 200)
	_check(absf(days - 60.0) <= 2.0, "a 1900 technology takes 60 days with enough money (%d)" % days)
	_check(said.any(func(t: String) -> bool: return "Petrol engine" in t), "the player hears of it")
	economy.set_rate(1, "rnd", 0.0)
	var before := research.progress(1, research.active(1)[0])
	for h in 48:
		research.hour_passed(1)
	_check(is_equal_approx(research.progress(1, research.active(1)[0]), before), "without money nothing moves")
	_check(research.days_left(1, research.active(1)[0]) == INF, "and it would take for ever")
	economy.set_rate(1, "rnd", 0.03)
	_check(research.cost(1, "tank_modern") > float(research.data.eras[6].cost) * 1.5, "what is far ahead of the world costs more")
	_check(is_equal_approx(research.cost(1, "machine_tools"), float(research.data.eras[0].cost)), "what the world knows does not")

	# --- what they give
	var farm := research.makes_more(1, "farm")
	var skill := economy.purpose_text("farm", 1)
	research.learn(1, "chemistry")
	research.learn(1, "fertiliser")
	_check(is_equal_approx(research.makes_more(1, "farm"), farm + 0.2), "fertiliser: farms make 20%% more (%s, was %s)" % [
			economy.purpose_text("farm", 1), skill])
	economy._tick(1)
	economy._tick(3)
	var growth := economy.people.growth_rate(1)
	research.learn(1, "hygiene")
	_check(economy.people.growth_rate(1) > growth + 0.0015, "clean water: the population grows faster")
	var seen: float = army.sensors(1)[0][1]
	research.learn(1, "wireless")
	_check(is_equal_approx(army.sensors(1)[0][1], seen * 1.1), "wireless: units see further")
	var income: float = e.revenue.inc / e.gdp
	var happy := economy.approval_target(1)
	research.learn(1, "civil_service")
	research.learn(1, "social_insurance")
	economy.work_out_budget(1)
	_check(is_equal_approx(e.revenue.inc / e.gdp, income * 1.03), "a trained civil service: 3% more from the same taxes")
	_check(is_equal_approx(economy.approval_target(1), happy + 2.0), "social insurance: approval 2 points higher")
	var hours_away := Supply.new()
	hours_away.setup(politics, army, economy)
	var far := politics.countries[1].capital_position + Vector2(60, 0)
	var slow := hours_away.hours_to(1, far)
	research.learn(1, "lorries")
	hours_away.update_now(1)
	_check(is_equal_approx(hours_away.hours_to(1, far), slow / 1.15), "lorries: supplies arrive sooner (%.1f hours, was %.1f)" % [hours_away.hours_to(1, far), slow])
	research.learn(1, "general_staff")
	_check(is_equal_approx(production.pace(1), 1.05), "a general staff: units are trained 5% faster")
	e.bonuses.erase("train")  # the training times below are without it
	_check(works.best_tier(1, true) == 1, "only steam railways at first")
	research.learn(1, "diesel_rail")
	_check(works.best_tier(1, true) == 2 and works.best_tier(2, true) == 1, "then diesel railways, for this country only")
	_check(not economy.unlocked(1, "uranmine") and economy.build(1, "uranmine", 0).contains("research"), "uranium mines need research")
	research.learn(1, "nuclear_fission")
	research.learn(1, "nuclear_power")
	_check(economy.unlocked(1, "uranmine") and economy.unlocked(1, "nuclear"), "nuclear power brings them")
	# A nuclear power station buys its first uranium by itself.
	var spots := economy.buildable_hexes("nuclear", 1)
	var plant := economy._add(1, "nuclear", spots[0], true)
	for h in 5 * DAY:
		economy._tick(1)
	_check(plant.rate > 0.2, "a nuclear power station runs on uranium from abroad (%d%%)" % roundi(plant.rate * 100.0))

	# --- compared with others
	var stones := research.milestones()
	_check(stones.size() >= 12 and stones.all(func(id: String) -> bool: return research._tab_of[id] == "technology"),
			"%d milestones, no weapons" % stones.size())
	_check(research.way_to(5, "radio") == 0.0 and research.is_known(5, "wireless") == false, "nothing done yet for radio")
	economy.hour = 50
	said.clear()
	research.learn(5, "wireless")
	_check(is_equal_approx(research.way_to(5, "radio"), 60.0 / 190.0), "the wireless telegraph is a third of the way to radio")
	_check(said.is_empty(), "that is no news for the world")
	research.learn(5, "radio")
	_check(said.any(func(t: String) -> bool: return "first in the world" in t), "but the first country with radio is: %s" % [said])
	_check(research.first_with("radio") == 5 and research.learned_hour(5, "radio") == 50, "it is written down who and when")
	said.clear()
	economy.hour = 60
	research.learn(6, "wireless")
	research.learn(6, "radio")
	_check(said.is_empty() and research.first_with("radio") == 5, "the second one is no news")
	var order := research.ranking()
	_check(order.size() == 8 and research.known_in(order[0], "technology") >= research.known_in(order[1], "technology"), "the most advanced country comes first")
	economy.hour = 0

	# --- units
	var base := production.places(1, "land")[0]
	e.treasury = 9000.0
	e.stock.mil = 900.0
	_check(production.order(base, "tank_first").contains("research"), "tanks cannot be trained before they are known")
	for id: String in research.missing(1, "tank_first") + (["tank_first"] as Array[String]):
		research.learn(1, id)
	_check(production.models(1, "land") == (["infantry_mg", "infantry", "cavalry", "artillery", "tank_first"] as Array[String]),
			"now they can, and machine-gun infantry too: %s" % [production.models(1, "land")])
	_check(production.order(base, "tank_first") == "" and base.paid, "the base trains a tank brigade")
	for h in int(army.types.kinds.tank_first.days) * DAY:
		production.hour_passed(1)
	var tank: Unit = army.units[-1]
	_check(tank.kind == "tank_first" and tank.line == "tank" and tank.name == "1st Tank Brigade", "here it is: %s" % tank.name)
	_check(is_equal_approx(production.upkeep_of("tank_first"), 1.3) and production.men_of("tank_first") == 4000, "it has its own upkeep and crew")

	# --- sharing the work between bases
	base.clear_orders()
	base.paid = false
	var second := economy._add(1, "armybase", economy.buildable_hexes("armybase", 1)[0], true)
	for i in 4:
		production.order_shared(1, "infantry")
	_check(base.queue.size() == 2 and second.queue.size() == 2, "two bases share four orders (%d and %d)" % [base.queue.size(), second.queue.size()])
	_check(base.paid and second.paid, "and both train at the same time")
	base.clear_orders()
	base.paid = false
	production.order_shared(1, "artillery")
	_check(base.queue.size() == 1, "the free base gets the next one")

	# --- newer weapons
	var old: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == 1 and u.kind == "infantry")[0]
	old.last_hit = -1.0e9
	var its_name := old.name
	_check(production.newer_for(old) == "infantry_mg", "an infantry division can get machine guns")
	var money := e.treasury
	_check(production.refit(old) == "" and is_equal_approx(money - e.treasury, 24.0), "for half the price of a new one")
	_check(production.refit(old) != "", "not twice")
	for h in 9 * DAY:
		production.hour_passed(1)
	_check(old.kind == "infantry", "it is not done after nine days")
	for h in DAY:
		production.hour_passed(1)
	_check(old.kind == "infantry_mg" and old.name == its_name and old.damage_per_day > 80.0, "after ten days it has them, and keeps its name")
	_check(army.order_move(old, politics.countries[1].capital_position) == "", "it still takes orders")
	army.pathfinder.wait_all()
	army.collect_routes()
	_check(not old.path.is_empty(), "and finds its way")

	# --- armour
	var rifle := army.types.make("infantry", 2, "rifles", Vector2.ZERO)
	var gun := army.types.make("artillery", 2, "guns", Vector2.ZERO)
	_check(Combat.against(rifle, rifle) == 1.0, "infantry against infantry is the measure")
	_check(Combat.against(rifle, tank) < 0.15, "rifles hardly hurt a tank (%.2f)" % Combat.against(rifle, tank))
	_check(Combat.against(gun, tank) > Combat.against(rifle, tank) * 1.5, "guns do better")
	var modern := army.types.make("tank_modern", 2, "modern", Vector2.ZERO)
	_check(Combat.against(modern, tank) * modern.damage_per_day > 20.0 * Combat.against(tank, modern) * tank.damage_per_day,
			"a tank of today beats one of 1917")
	# Rockets reach further than the next square of the contact search.
	var combat := Combat.new()
	combat.setup(world, politics, army)
	politics.set_war(1, 2, true)
	var rockets := army.add_unit("artillery_precision", 1, Vector2(1500, 1000))
	var victim := army.add_unit("infantry", 2, Vector2(1565, 1000))
	var spotter := army.add_unit("cavalry", 1, Vector2(1555, 1000))
	combat.scan_contacts()
	_check(army.field.is_in_contact(rockets) and victim in army.field.foes_near(rockets), "guided rockets fire at what is seen 65 km away")
	_check(victim not in combat.threats(rockets), "but an enemy that far away does not threaten them")

	# --- held up by a fight
	army.time = 1000.0
	spotter.last_hit = -1.0e9
	combat.damage(spotter, 1.0, victim)
	_check(army.in_battle(spotter), "a unit under fire is held up")
	var pace := 10.0
	spotter.set_route(PackedVector2Array([Vector2(1500, 1000)]), PackedByteArray([0]), PackedFloat32Array([0.0]))
	pace = army.field.speed_to_next(spotter, army.time)
	spotter.position.x -= 14.0
	_check(not army.in_battle(spotter) and army.field.speed_to_next(spotter, army.time) > pace * 4.0, "until it is out of that hex (%.1f km/h, then %.1f)" % [
			pace, army.field.speed_to_next(spotter, army.time)])
	combat.damage(spotter, 1.0, victim)
	_check(not army.in_battle(spotter), "it is not caught again by the same fight")
	army.time += 100.0
	combat.damage(spotter, 1.0, victim)
	_check(army.in_battle(spotter), "but a new fight holds it up again")
	politics.set_war(1, 2, false)
	combat.finish()

	army.pathfinder.wait_all()

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


## Run only the research of a country until it knows this. Returns the days.
func _days_to_learn(side: int, id: String, most: int) -> int:
	for h in most * DAY:
		research.hour_passed(side)
		if research.is_known(side, id):
			return ceili((h + 1) / float(DAY))
	return most


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
