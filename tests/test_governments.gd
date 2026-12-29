## Tests for governments: who rules at which date, what governments and leaders
## add, stability, strikes, coups, revolutions, elections, reforms and parliament.
##   godot --headless --path . --script res://tests/test_governments.gd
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
	var economy: Economy = game.parts.economy
	var diplomacy: Diplomacy = game.parts.diplomacy
	var army: Army = game.parts.army
	var rules := diplomacy.governments
	rules._rng.seed = 3
	var me := politics.countries[1]
	var said: Array[String] = []
	rules.message.connect(func(text: String, _tone: String) -> void: said.append(text))

	# --- at the start, and at other dates
	_check(politics.country_list().all(func(c: Country) -> bool:
			return rules.data.governments.has(c.government) and c.leader.name != "" and c.leader.traits.size() > 0 and c.stability > 0.0),
			"every country has a government, a leader and some stability")
	var of_1900 := politics.country_list().map(func(c: Country) -> String: return c.government)
	rules.begin(1995.0)
	var of_1995 := politics.country_list().map(func(c: Country) -> String: return c.government)
	_check(of_1900.count("absolute") > of_1995.count("absolute") and of_1995.count("democracy") > of_1900.count("democracy"),
			"1900: %d absolute monarchies and %d democracies; 1995: %d and %d" % [of_1900.count("absolute"), of_1900.count("democracy"), of_1995.count("absolute"), of_1995.count("democracy")])
	var german := Country.new()
	german.code = 255
	_check(rules.government_at(german, 1900.0) == "constitutional" and rules.government_at(german, 1939.5) != "democracy"
			and rules.known_leader(german, 1914.6).get("name", "") != "", "the German Empire of 1914 is ruled by %s" % rules.known_leader(german, 1914.6).get("name", "nobody"))
	_check(rules.data.names.all(func(list: Dictionary) -> bool: return String(list.first).split(" ").size() >= 3 and String(list.last).split(" ").size() >= 3),
			"there are names for made-up leaders everywhere")

	# --- what a government adds
	var leader := {"name": "Test", "age": 40.0, "traits": ["scholar"], "since": 0}
	me.leader = leader
	rules.set_government(1, "absolute")
	var slow := economy.research.bonus(1, "research")
	rules.set_government(1, "democracy")
	_check(is_equal_approx(economy.research.bonus(1, "research") - slow, 0.22), "a democracy learns 22 points faster than an absolute monarchy")
	economy.work_out_budget(1)
	var dear := economy.of(1).net
	rules.set_government(1, "dictatorship")
	economy.work_out_budget(1)
	_check(not is_equal_approx(economy.of(1).net, dear), "the budget follows the government")
	var names := economy.approval_factors(1).map(func(f: Array) -> String: return f[0])
	_check("Government and leader" in names, "approval shows what the government adds")

	# --- stability
	rules.set_government(1, "constitutional")
	economy.of(1).approval = 60.0
	me.weariness = 0.0
	var calm := rules.stability_target(1)
	me.weariness = 10.0
	_check(is_equal_approx(calm - rules.stability_target(1), 15.0), "war weariness shakes the state: %d instead of %d" % [roundi(rules.stability_target(1)), roundi(calm)])
	me.weariness = 0.0
	me.stability = 20.0
	for i in 200:
		me.next_election = 1 << 30
		economy.of(1).approval = 60.0
		me.stability += (rules.stability_target(1) - me.stability) * float(rules.data.stability.drift)
	_check(absf(me.stability - calm) < 2.0, "it drifts to where it is heading: %d" % roundi(me.stability))
	army.cheats.hold(1, "stability", 30.0)
	for i in 300:
		economy.of(1).approval = 10.0
		rules.day_passed()
	army.cheats.hold(1, "stability", 5.0)
	economy.of(1).approval = 10.0
	economy.of(1).treasury = 1000.0
	var before: String = me.leader.name
	var struck := false
	for i in 720:
		economy.of(1).approval = minf(economy.of(1).approval, 10.0)
		rules.day_passed()
		struck = struck or me.strike_until > 0
		if me.leader.name != before and me.government != "constitutional":
			break
	_check(struck or said.any(func(t: String) -> bool: return "Strikes" in t), "an unhappy, shaky country has strikes")
	_check(me.leader.name != before and me.government != "constitutional", "and then a coup or a revolution: %s under %s" % [me.government, me.leader.name])
	_check(said.any(func(t: String) -> bool: return "coup" in t or "revolution" in t), "which is reported: %s" % said[-1])
	army.cheats.release(1, "stability")

	# --- elections
	rules.set_government(1, "democracy")
	economy.of(1).approval = 90.0
	var good := rules.chance_to_win(1)
	economy.of(1).approval = 20.0
	_check(good > 0.9 and rules.chance_to_win(1) < 0.1, "approval wins elections: %d%% and %d%%" % [roundi(good * 100.0), roundi(rules.chance_to_win(1) * 100.0)])
	for i in 40:
		me.next_election = rules._day + 1
		me.leader.age = 40.0
		me.promise = {}
		me.stability = 60.0
		economy.of(1).approval = 20.0
		rules.day_passed()
		if not me.promise.is_empty():
			break
	_check(not me.promise.is_empty() and me.next_election > rules._day + 1000, "after a lost election a new leader goes on, with a promise: %s" % rules.promise_text(me.promise))
	me.promise = {"id": "peace", "goal": 0, "by": rules._day + 1, "result": 0}
	for pair: Vector2i in politics.wars.keys():
		diplomacy.make_peace(pair.x, pair.y)
	_check(rules.promise_points(1) == 0.0, "a promise does not count before its day")
	rules.day_passed()
	_check(rules.promise_points(1) > 0.0, "a promise that is kept helps approval")
	diplomacy.declare_war(2, 1)
	for i in 31:
		me.stability = 60.0
		me.next_election = 1 << 30
		rules.day_passed()
	_check(rules.promise_points(1) < 0.0 or me.promise.is_empty(), "and one that is broken costs approval")
	diplomacy.make_peace(1, 2)

	# --- reforms
	me.leader = leader.duplicate(true)
	rules.set_government(1, "absolute")
	me.stability = 30.0
	_check(rules.start_reform(1, "constitutional") != "", "a shaky state cannot reform")
	me.stability = 70.0
	_check(rules.start_reform(1, "democracy") != "", "from absolute monarchy to democracy there is no reform")
	_check(rules.start_reform(1, "constitutional") == "" and me.stability < 60.0, "a reform shakes the state")
	for i in int(rules.data.reform_days):
		me.leader.age = 40.0
		me.stability = 60.0
		economy.of(1).approval = 60.0
		rules.day_passed()
	_check(me.government == "constitutional" and me.next_election > 0, "after half a year the crown shares its power, and people vote")

	# --- parliament
	me.asked_parliament = 0
	economy.of(1).approval = 50.0
	diplomacy.change_relations(1, 2, 200.0)
	_check(rules.ask_for_war(1, 2) != "" and rules.ask_for_war(1, 2).contains("again"), "parliament refuses to attack a friend, and will not hear of it again soon")
	diplomacy.change_relations(1, 2, -200.0)
	me.asked_parliament = 0
	economy.of(1).approval = 85.0
	_check(rules.vote(1, 2) > 0.5 and rules.ask_for_war(1, 2) == "", "it agrees to attack a hated country: %d%%" % roundi(rules.vote(1, 2) * 100.0))
	army.cheats.set_rule("free", 1, true)
	_check(not rules.has_parliament(1), "nobody needs asking with the sandbox rule for free play")
	army.cheats.set_rule("free", 1, false)
	rules.set_government(1, "dictatorship")
	_check(rules.ask_for_war(1, 3) == "", "a dictator asks nobody")

	# --- death, and long years for everybody
	me.leader.age = 118.0
	before = me.leader.name
	for i in 720:
		me.stability = 60.0
		rules.day_passed()
	_check(me.leader.name != before, "leaders do not live for ever: %s follows %s" % [me.leader.name, before])
	var changes := [0]
	rules.changed.connect(func(_side: int) -> void: changes[0] += 1)
	for i in 365 * 30:
		rules.day_passed()
	_check(changes[0] > 5 and changes[0] < 400, "30 years: %d changes of leader or government in 8 countries" % changes[0])
	_check(politics.country_list().all(func(c: Country) -> bool: return c.stability >= 0.0 and c.stability <= 100.0), "stability stays between 0 and 100")

	# --- how often things happen is the player's choice
	var counts := []
	for often: float in [0.0, 0.5, 2.0]:
		diplomacy.chances.strikes = often
		var strikes := 0
		for i in 600:
			me.stability = 12.0
			me.strike_until = 0
			me.leader.age = 40.0
			diplomacy.chances.coups = 0.0
			rules._month(me)
			strikes += int(me.strike_until > 0)
		counts.append(strikes)
	_check(counts[0] == 0 and counts[1] > 50 and counts[2] > counts[1] * 1.5, "strikes in 600 bad months with none, low and high: %s" % [counts])
	counts = []
	diplomacy.chances.strikes = 0.0
	for often: float in [0.0, 0.5, 2.0]:
		diplomacy.chances.coups = often
		var falls := [0]
		var count := func(_side: int) -> void: falls[0] += 1
		rules.changed.connect(count)
		for i in 600:
			me.stability = 8.0
			me.leader.age = 40.0
			economy.of(1).approval = 35.0
			rules._month(me)
		rules.changed.disconnect(count)
		counts.append(falls[0])
	_check(counts[0] == 0 and counts[1] > 5 and counts[2] > counts[1] * 1.5, "coups in 600 very bad months: %s" % [counts])

	# --- saving
	var state := SaveGame.new(game.parts).pack()
	var other := Game.new(world)
	SaveGame.new(other.parts).unpack(state)
	var same: Country = other.parts.politics.countries[1]
	_check(same.government == me.government and same.leader.name == me.leader.name and is_equal_approx(same.stability, me.stability)
			and other.parts.diplomacy.governments.bonus(1, "train") == rules.bonus(1, "train"), "a saved game keeps government, leader and stability")
	game.finish()
	other.finish()
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)
