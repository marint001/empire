## Tests for research: how the computer countries use it in 400 days. A test of
## its own because it takes long. Run with:
##   godot --headless --path . --script res://tests/test_research_years.gd
extends SceneTree

const DAY := 24

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	army.player = 1
	var economy := Economy.new()
	economy.setup(world, politics, army)
	var production := economy.production
	for day in 400:
		for h in DAY:
			economy.step(Economy.HOUR)
	var known := 0
	for id in range(2, politics.countries.size()):
		known += economy.of(id).known.size()
		_check(economy.of(id).known.size() >= 3, "%s learned %d technologies in 400 days: %s" % [politics.countries[id].name,
				economy.of(id).known.size(), ", ".join(economy.of(id).known.keys())])
	_check(known < 7 * 20, "not everything at once (%d)" % known)
	var newer := army.units.filter(func(u: Unit) -> bool: return u.side > 1 and production.era_of(u.kind) > 0).size()
	_check(newer > 0, "they give their armies newer weapons (%d units)" % newer)
	_check(range(2, politics.countries.size()).all(func(id: int) -> bool: return economy.of(id).treasury > 0.0), "and nobody goes broke")
	army.pathfinder.wait_all()

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
