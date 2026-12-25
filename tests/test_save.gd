## Tests for saving and loading. First without the user interface: a game with
## a war, new units, research and a railway is saved, loaded into a second game
## and compared, and both play on. (test_save_ui does the menu.) Run with:
##   godot --headless --path . --script res://tests/test_save.gd
extends SceneTree

const FOLDER := "user://saves_test"
const DAY := 288.0

var _failed := 0
var _errors := ErrorCounter.new()


## Counts every error Godot reports (see test_ui.gd).
class ErrorCounter extends Logger:
	var count := 0
	var mutex := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, _code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		mutex.unlock()
		print("      ERROR seen: ", rationale)


## A whole game without its pictures.
class Game:
	var parts := {}

	func _init(world: WorldMap) -> void:
		parts = {"world": world, "politics": PoliticalMap.new(), "army": Army.new(), "combat": Combat.new(),
				"diplomacy": Diplomacy.new(), "army_ai": ArmyAI.new(), "economy": Economy.new(),
				"supply": Supply.new(), "works": RoadWorks.new()}
		parts.politics.setup(world)
		parts.army.setup(world, parts.politics)
		parts.army.player = 1
		parts.combat.setup(world, parts.politics, parts.army)
		parts.diplomacy.setup(parts.politics, parts.army, parts.combat)
		parts.army_ai.setup(parts.politics, parts.army, parts.combat)
		parts.economy.setup(world, parts.politics, parts.army)
		parts.works.setup(parts.politics, parts.army, parts.economy)
		parts.supply.setup(parts.politics, parts.army, parts.economy)
		parts.combat.supply = parts.supply
		parts.combat.economy = parts.economy
		parts.army.air.setup(parts.politics, parts.army, parts.combat, parts.economy)

	## Play on. The work on other threads is waited for, so that two equal
	## games stay equal.
	func play(days: float) -> void:
		for i in roundi(days * DAY / 0.05):
			parts.army.pathfinder.wait_all()
			parts.supply.finish()
			parts.combat.finish()
			parts.army.collect_routes()
			for part: String in ["army", "combat", "army_ai", "diplomacy", "economy", "supply", "works"]:
				parts[part].step(0.05)


func _initialize() -> void:
	OS.add_logger(_errors)
	SaveGame.folder = FOLDER
	_clean()
	_test_whole_game()
	_check(_errors.count == 0, "no errors while saving and loading")
	print("\n%s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed else 0)


func _test_whole_game() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var game := Game.new(world)
	var army: Army = game.parts.army
	var politics: PoliticalMap = game.parts.politics
	var economy: Economy = game.parts.economy

	# Every name in the list of things not to save must exist.
	var saver := SaveGame.new(game.parts)
	var examples := saver._parts.duplicate()
	examples["country"] = politics.countries[1]
	examples["Unit"] = army.units[0]
	var wrong := PackedStringArray()
	for kind: String in SaveGame.SKIP:
		for variable: String in SaveGame.SKIP[kind]:
			if variable != "*" and variable not in examples[kind]:
				wrong.append("%s.%s" % [kind, variable])
	_check(wrong.is_empty(), "the list of what is not saved is right %s" % wrong)

	# Something of everything: a war, training, research, a railway, orders.
	var enemy: int = politics.neighbours[1][0]
	game.parts.diplomacy.declare_war(1, enemy)
	game.parts.army_ai.alerts.set_level(1, "land", Alerts.Level.ATTACK)
	var e := economy.of(1)
	e.treasury = 9000.0
	e.stock.mil = 900.0
	var base := economy.production.places(1, "land")[0]
	economy.production.order(base, "infantry")
	base.repeats[0] = true
	economy.production.order(base, "cavalry")
	economy.research.add(1, economy.research.techs.keys()[0])
	var towns := politics.countries[1].cities
	game.parts.works.start(1, towns[0].position, towns[2].position, false)
	# Aircraft: one bombs a building again and again, one is on patrol.
	var field: Facility = economy._add(1, "airfield", towns[1].hex, true)
	var bomber := army.add_unit("bomber_strategic", 1, field.position)
	var scout := army.add_unit("scout_radar", 1, field.position)
	bomber.base = field
	scout.base = field
	var works: Facility = economy.facilities.filter(func(f: Facility) -> bool: return f.owner == enemy)[0]
	_check(army.air.order_bomb(bomber, works) == "" and army.order_move(scout, field.position + Vector2(20, 0)) == "",
			"aircraft have orders too")
	game.play(6.0)
	# One with two orders after each other (not every unit can take them: the
	# war may have caught it).
	var walker: Unit = null
	for u in army.units:
		if u.side == 1 and u.mobile and army.order_move(u, politics.countries[1].capital_position) == "" \
				and army.order_move(u, base.position, true) == "" and u.orders.size() == 1:
			walker = u
			break

	# Save, load into another game, and save that again: the same?
	var started := Time.get_ticks_msec()
	var state := saver.pack()
	var packed := Time.get_ticks_msec() - started
	var before := var_to_bytes(state)
	_check(saver.problems.is_empty(), "everything can be saved %s" % saver.problems)
	var path := SaveGame.path_for("First: war/peace?")
	var header := {"title": "First", "saved_at": 1.0, "auto": false}
	header.merge(SaveGame.contents(game.parts))
	_check(SaveGame.write(path, header, state) == "", "the file is written")
	print("      packed in %d ms, with writing %d ms, %d kB (%d kB before compression)" % [packed,
			Time.get_ticks_msec() - started, FileAccess.get_file_as_bytes(path).size() / 1024, before.size() / 1024])
	_check(SaveGame.list().size() == 1 and SaveGame.list()[0].title == "First", "it is in the list")
	var other := Game.new(world)
	_check(SaveGame.why_not(SaveGame.read_header(path), other.parts) == "", "it can be loaded")
	started = Time.get_ticks_msec()
	var loader := SaveGame.new(other.parts)
	loader.unpack(SaveGame.read_state(path))
	print("      read and unpacked in %d ms" % (Time.get_ticks_msec() - started))
	var again := loader.pack()
	_check(var_to_bytes(again) == before, "the loaded game is exactly the saved one%s" % _difference(state, again))
	var army2: Army = other.parts.army
	var walker2 := army2.unit_by_id(walker.id)
	_check(walker2 != walker and walker2.name == walker.name and not walker2.path.is_empty() and walker2.path == walker.path and walker2.orders == walker.orders,
			"a unit on the march is still on it: %s" % walker2.name)
	_check(other.parts.politics.at_war(1, enemy), "the war goes on")
	var bomber2 := army2.unit_by_id(bomber.id)
	_check(bomber2.base != null and bomber2.base.hex == field.hex and bomber2.base in other.parts.economy.facilities
			and bomber2.mission == bomber.mission and bomber2.flying == bomber.flying, "aircraft have their airfield and orders back")
	var base2: Facility = other.parts.economy.production.places(1, "land")[0]
	_check(base2.queue == base.queue and base2.paid and base2.repeats == base.repeats, "the queue is still there: %s" % [base2.queue])
	_check(other.parts.politics.countries[1].cities[0] in other.parts.politics.cities
			and army2.sea_lanes.ports.all(func(p: Dictionary) -> bool: return p.city in other.parts.politics.cities),
			"towns are the same object everywhere")

	# Both play on.
	game.play(4.0)
	other.play(4.0)
	var later := saver.pack()
	var later2 := loader.pack()
	_check(var_to_bytes(later) == var_to_bytes(later2), "four days later both are still the same%s" % _difference(later, later2))

	# In older files "repeat" belonged to the building.
	var old_state := saver.pack()
	for object: Array in old_state.objects:
		if object[0] == "Facility":
			object[1].repeat = true
			object[1].erase("repeats")
			object[1].erase("only_here")
	var old := Game.new(world)
	SaveGame.new(old.parts).unpack(old_state)
	var base3: Facility = old.parts.economy.production.places(1, "land")[0]
	_check(base3.repeats.size() == base3.queue.size() and base3.only_here.size() == base3.queue.size() and base3.repeats.all(func(on: bool) -> bool: return on),
			"a game saved before each unit had its own repeat can still be loaded")
	old.play(0.5)

	# A surrendered country stays gone.
	politics.set_war(1, enemy, true)
	game.parts.diplomacy.surrender(enemy, 1)
	var third := Game.new(world)
	SaveGame.new(third.parts).unpack(SaveGame.new(game.parts).pack())
	_check(third.parts.politics.countries[enemy].surrendered
			and third.parts.politics.countries[1].land == politics.countries[1].land, "a country that surrendered stays gone")
	third.play(1.0)

	# Files that cannot be loaded are refused, not opened.
	var bad := SaveGame.read_header(path)
	bad.units = bad.units + ["laser_tank"]
	_check("laser_tank" in SaveGame.why_not(bad, other.parts), "a game with an unknown unit is refused")
	bad = SaveGame.read_header(path)
	bad.version = SaveGame.VERSION + 1
	_check(SaveGame.why_not(bad, other.parts) != "", "a game of a newer version is refused")
	var f := FileAccess.open(FOLDER + "/junk.save", FileAccess.WRITE)
	f.store_string("this is not a saved game, but it is long enough to look at")
	f.close()
	_check(SaveGame.read_header(FOLDER + "/junk.save").is_empty() and SaveGame.list().size() == 1, "other files are left out of the list")
	for g: Game in [game, other, third, old]:
		g.parts.army.pathfinder.wait_all()
		g.parts.supply.finish()
		g.parts.combat.finish()
	_clean()


## Which part differs first, for the message.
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


func _clean() -> void:
	if DirAccess.dir_exists_absolute(FOLDER):
		for file in DirAccess.get_files_at(FOLDER):
			DirAccess.remove_absolute(FOLDER.path_join(file))


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
