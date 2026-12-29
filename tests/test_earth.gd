## Tests for the Earth: which countries exist at which date and how large they
## are, a game that begins in 1914 (a world war) and in 2020 (peace), and saving
## and loading there. Run with:
##   godot --headless --path . --script res://tests/test_earth.gd
extends SceneTree

const Game := preload("res://tests/tools/whole_game.gd")

## What must be there, and what must not.
const COUNTRIES := {
	"1900": [["Austria", "Ottoman"], ["Poland", "Pakistan", "Ukraine"]],
	"1914": [["Austria", "Russia"], ["Poland", "Pakistan", "Israel"]],
	"1939": [["Poland", "Turkey"], ["Pakistan", "Israel", "Ukraine"]],
	"1980": [["Pakistan", "Israel", "East Germany"], ["Ukraine", "Croatia"]],
	"2020": [["Ukraine", "Croatia", "South Sudan"], ["Yugoslavia", "Czechoslovakia", "Soviet"]],
}

var _failed := 0


func _initialize() -> void:
	MapPlan.use("earth")
	Nations.date = "2020"
	var world := WorldMap.new()
	world.generate_now(true)
	_test_dates(world)
	_test_peace(world)
	_test_world_war(world)
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


func _countries_at(world: WorldMap, date: String) -> PoliticalMap:
	Nations.date = date
	var politics := PoliticalMap.new()
	politics.setup(world)
	return politics


func _test_dates(world: WorldMap) -> void:
	for start: Dictionary in Starts.data().starts:
		_check(Nations.has_date(start.id), "the Earth has countries for %s" % start.id)
	for date: String in COUNTRIES:
		var politics := _countries_at(world, date)
		var names := politics.country_list().map(func(c: Country) -> String: return c.name)
		var has := func(part: String) -> bool: return names.any(func(n: String) -> bool: return part in n)
		var missing: Array = COUNTRIES[date][0].filter(func(n: String) -> bool: return not has.call(n))
		var extra: Array = COUNTRIES[date][1].filter(has)
		_check(missing.is_empty() and extra.is_empty(), "%s: %d countries; missing %s, too early or late %s" % [date, names.size(), missing, extra])
		var all := 0.0
		for c in politics.country_list():
			all += c.area
		_check(all > 125.0 and all < 140.0, "%s: together they hold %.1f million km2 of land" % [date, all])
		_check(politics.country_list().all(func(c: Country) -> bool:
				return not c.cities.is_empty() and politics.owner_of(c.capital_hex) == c.id), "%s: each has a capital on its own land" % date)
		if date == "2020":
			# The real figures, in million km2.
			for real: Array in [["France", 0.64], ["Brazil", 8.36], ["Australia", 7.69], ["India", 3.0], ["Canada", 9.1], ["Egypt", 1.0]]:
				var c: Country = politics.country_list().filter(func(k: Country) -> bool: return real[0] in k.name)[0]
				_check(absf(c.area / float(real[1]) - 1.0) < 0.18, "%s is as large as in reality: %.2f and %.2f million km2" % [c.name, c.area, real[1]])


func _begin(world: WorldMap, date: String) -> Game:
	Nations.date = date
	var began := Time.get_ticks_msec()
	var game := Game.new(world)
	Starts.apply(Starts.find(date), game.parts)
	print("      %s set up in %.1f s: %d countries, %d units, %d towns" % [date, (Time.get_ticks_msec() - began) / 1000.0,
			game.parts.politics.country_list().size(), game.parts.army.units.size(), game.parts.politics.cities.size()])
	return game


func _test_peace(world: WorldMap) -> void:
	var game := _begin(world, "2020")
	var politics: PoliticalMap = game.parts.politics
	var economy: Economy = game.parts.economy
	var army: Army = game.parts.army
	_check(politics.country_list().all(func(c: Country) -> bool: return not army.of_side(c.id).is_empty()), "every country has troops")
	var people := 0.0
	for c in politics.country_list():
		people += economy.people.total(c.id)
	_check(people > 6500.0 and people < 8500.0, "%.0f million people in 2020" % people)
	var supplied := politics.country_list().filter(func(c: Country) -> bool:
			return game.parts.supply.quality(c.id, c.capital_position) > 0.9)
	_check(supplied.size() == politics.country_list().size(), "capitals are supplied: %d of %d" % [supplied.size(), politics.country_list().size()])
	_test_names(economy.people)
	var land := politics.owner.duplicate()
	var began := Time.get_ticks_msec()
	game.play(2.0)
	print("      two days took %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	_check(politics.owner == land, "in peace no land changes hands")
	_check(politics.country_list().all(func(c: Country) -> bool:
			var e := economy.of(c.id)
			return is_finite(e.treasury) and e.gdp > 0.0 and e.population > 0.0), "every economy has sound figures")
	game.finish()


## A village with the name of a real town stands where that town is.
func _test_names(people: Population) -> void:
	var real := {}
	for each: Array in JSON.parse_string(FileAccess.get_file_as_string(Nations.FOLDER + "places.json")):
		if not real.has(each[0]):
			real[each[0]] = []
		real[each[0]].append(Earth.place(each[1], each[2]))
	var right := 0
	var wrong := 0
	for p in people.places:
		if p.city == null and real.has(p.name):
			if real[p.name].any(func(at: Vector2) -> bool: return Globe.distance(at, p.position) < 50.0):
				right += 1
			else:
				wrong += 1
	_check(right > 300 and wrong == 0, "%d villages have the name of the real town there, %d of a town elsewhere" % [right, wrong])


func _test_world_war(world: WorldMap) -> void:
	var game := _begin(world, "1914")
	var politics: PoliticalMap = game.parts.politics
	var id_of := func(part: String) -> int:
		return politics.country_list().filter(func(c: Country) -> bool: return part in c.name)[0].id
	_check(politics.at_war(id_of.call("France"), id_of.call("German")), "France and Germany are at war in 1914")
	_check(not politics.is_at_war(id_of.call("Sweden")), "Sweden is not")
	game.play(3.0)
	var saver := SaveGame.new(game.parts)
	var state := saver.pack()
	var before := var_to_bytes(state)
	_check(saver.problems.is_empty(), "it can be saved %s" % saver.problems)
	print("      %d kB, %d kB in a file" % [before.size() / 1024, before.compress(FileAccess.COMPRESSION_ZSTD).size() / 1024])
	var other := Game.new(world)
	var loader := SaveGame.new(other.parts)
	loader.unpack(bytes_to_var(before))
	_check(var_to_bytes(loader.pack()) == before, "the loaded game is the saved one%s" % _difference(state, loader.pack()))
	game.play(1.0)
	other.play(1.0)
	var later := saver.pack()
	var later2 := loader.pack()
	_check(var_to_bytes(later) == var_to_bytes(later2), "a day later both are still the same%s" % _difference(later, later2))
	game.finish()
	other.finish()


# What is different between two saved games.
func _difference(a: Dictionary, b: Dictionary) -> String:
	for part: String in a.parts:
		for variable: String in a.parts[part]:
			if var_to_bytes(a.parts[part][variable]) != var_to_bytes(b.parts[part].get(variable)):
				return " (not: %s.%s)" % [part, variable]
	for i in mini(a.objects.size(), b.objects.size()):
		for variable: String in a.objects[i][1]:
			if var_to_bytes(a.objects[i][1][variable]) != var_to_bytes(b.objects[i][1].get(variable)):
				return " (not: %s.%s: %s and %s)" % [a.objects[i][0], variable, a.objects[i][1][variable], b.objects[i][1].get(variable)]
	return ""


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
