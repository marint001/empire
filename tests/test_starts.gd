## Tests for games that begin later than 1900: the dates in data/starts.json,
## what every country has at such a date, wars from the first day, and saving
## such a game. Run with:
##   godot --headless --path . --script res://tests/test_starts.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	# The start screen shows the continent from a file.
	var made: Dictionary = JSON.parse_string(JSON.stringify(preload("res://tools/make_atlas.gd").contents()))
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Atlas.CONTINENT))
	_check(made == saved, "data/continent.json shows the map as it is (if not: run tools/make_atlas.gd)")
	_test_data(world)
	_test_1939(world)
	_test_2020(world)
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _test_data(world: WorldMap) -> void:
	var game := Game.new(world)
	var economy: Economy = game.parts.economy
	var research := economy.research
	var late := PackedStringArray()
	for id: String in research.techs:
		for need: String in research.techs[id].needs:
			if research.techs[need].year > research.techs[id].year:
				late.append("%s before %s" % [id, need])
	_check(late.is_empty(), "nothing is in use before what it needs %s" % late)
	var ids := {}
	var before := -1
	for start: Dictionary in Starts.data().starts:
		ids[start.id] = true
		var known := Starts.known_at(start, research).size()
		_check(known >= before, "%s: %d technologies known" % [start.id, known])
		before = known
	_check(ids.size() == Starts.data().starts.size(), "every start has its own id")
	_check(["1900", "1910", "1920", "1914", "1939"].all(func(id: String) -> bool: return ids.has(id)), "the decades and both world wars are there")
	_check(before < research.open_techs, "even today there is something left to learn")
	_check(Starts.unix_time(Starts.find("1900")) == Time.get_unix_time_from_datetime_string("1900-01-01"), "the first start is 1 January 1900")
	# The start of 1900 changes nothing.
	var money := economy.of(1).treasury
	var army: Army = game.parts.army
	var units := army.units.size()
	Starts.apply(Starts.find("1900"), game.parts)
	_check(army.ships().size() >= 40 and army.units.size() == units + army.ships().size() and economy.of(1).known.keys() == ["petrol_engine"]
			and is_equal_approx(economy.of(1).treasury, money), "1900 starts as always, but for one discovery of its own, and %d warships" % army.ships().size())
	_test_history(game)
	game.finish()


## Not every country is equally far.
func _test_history(game: Game) -> void:
	var politics: PoliticalMap = game.parts.politics
	var research: Research = (game.parts.economy as Economy).research
	var history: Dictionary = Starts.data().history
	var names := politics.country_list().map(func(c: Country) -> String: return c.name)
	_check(history.wars.all(func(w: Dictionary) -> bool: return w.countries.all(func(n: String) -> bool: return n in names))
			and history.breakthroughs.keys().all(func(n: String) -> bool: return n in names), "the history names real countries")
	var wrong := PackedStringArray()
	for n: String in history.breakthroughs:
		for id: String in history.breakthroughs[n]:
			if not research.techs.has(id) or research.techs[id].year < history.breakthroughs[n][id]:
				wrong.append(id)
	_check(wrong.is_empty(), "every breakthrough came before the rest of the world %s" % wrong)
	var start := Starts.find("1950")
	var solvane: Country = politics.country_list().filter(func(c: Country) -> bool: return c.name == "Solvane")[0]
	var draskov: Country = politics.country_list().filter(func(c: Country) -> bool: return c.name == "Draskov")[0]
	_check(Starts.years_ahead(start, solvane) > Starts.years_ahead(start, draskov), "in 1950 a country without wars is ahead (%+.1f years) of one that fought (%+.1f)" % [
			Starts.years_ahead(start, solvane), Starts.years_ahead(start, draskov)])
	for each: Dictionary in Starts.data().starts:
		var text := PackedStringArray()
		for c in politics.country_list():
			var known := Starts.known_at(each, research, c)
			for id: String in known:
				if not research.techs[id].needs.all(func(need: String) -> bool: return known.has(need)):
					_check(false, "%s in %s: %s without what it needs" % [c.name, each.id, id])
			text.append("%s %d" % [c.name.left(4), known.size()])
		print("      %s: %s" % [each.id, ", ".join(text)])


func _test_1939(world: WorldMap) -> void:
	var game := Game.new(world)
	var politics: PoliticalMap = game.parts.politics
	var economy: Economy = game.parts.economy
	var army: Army = game.parts.army
	var start := Starts.find("1939")
	var promised := {}
	for c in politics.country_list():
		promised[c.id] = Starts.army_at(start, c.id, army, economy, politics)
	var people := economy.people.total(1)
	var began := Time.get_ticks_msec()
	Starts.apply(start, game.parts)
	print("      1939 was ready in %d ms" % (Time.get_ticks_msec() - began))
	for c in politics.country_list():
		var have := {}
		for u in army.units:
			if u.side == c.id:
				var line := u.line if u.mobile or u.fixed else u.kind
				if not have.has(line):
					have[line] = [u.kind, 0]
				have[line][1] += 1
		_check(have == promised[c.id], "%s has the army that the start screen shows: %s" % [c.name, have])
	_check(army.units.all(func(u: Unit) -> bool: return u.domain != "air" or u.base.owner == u.side), "every aircraft has an airfield")
	_check(economy.people.total(1) > people * 1.3, "more people: %.1f million instead of %.1f" % [economy.people.total(1), people])
	var link: RoadNetwork.Link = army.roads.links.values().filter(func(l: RoadNetwork.Link) -> bool: return l.rail > 0)[0]
	_check(link.rail == 3, "the railways are electric")
	var wars: int = politics.wars.size()
	_check(wars == 16 and politics.at_war(1, 2) and not politics.at_war(1, 4), "west and east are at war, everyone with everyone (%d wars)" % wars)
	for c in politics.country_list():
		var e := economy.of(c.id)
		_check(e.net > -4.0 and e.treasury > 1000.0 and e.staffing > 0.9 and e.shortage.values().max() < 0.05,
				"%s can live: %+.1f a day, %d%% of the jobs filled" % [c.name, e.net, e.staffing * 100.0])

	# Saving such a game.
	var saver := SaveGame.new(game.parts)
	var state := saver.pack()
	var other := Game.new(world)
	var loader := SaveGame.new(other.parts)
	loader.unpack(bytes_to_var(var_to_bytes(state)))
	_check(var_to_bytes(loader.pack()) == var_to_bytes(state), "saved and loaded, it is the same")
	# The war is fought.
	var days := 0.0
	while days < 3.0 and not army.units.any(func(u: Unit) -> bool: return u.last_hit > 0.0):
		game.play(0.25)
		days += 0.25
	_check(days < 3.0, "there is fighting within three days (%.2f)" % days)
	game.finish()
	other.finish()


func _test_2020(world: WorldMap) -> void:
	var game := Game.new(world)
	var economy: Economy = game.parts.economy
	Starts.apply(Starts.find("2020"), game.parts)
	_check(economy.production.newest(1, "tank") == "tank_modern" and economy.production.newest(1, "fighter") == "fighter_stealth",
			"in 2020 there are digital tanks and stealth fighters")
	_check((game.parts.army as Army).units.all(func(u: Unit) -> bool: return u.kind != "balloon"), "and no balloons")
	_check((game.parts.politics as PoliticalMap).wars.is_empty(), "peace")
	for id in [1, 7]:
		_check(economy.of(id).net > 0.0 and economy.of(id).shortage.values().max() < 0.05, "country %d can live: %+.1f a day" % [id, economy.of(id).net])
	game.finish()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
