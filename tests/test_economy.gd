## Tests for step 6's economy. (A whole year of it is in test_economy_year.gd.) Run with:
##   godot --headless --path . --script res://tests/test_economy.gd
extends SceneTree

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	politics.setup(world)
	var army := Army.new()
	army.setup(world, politics)
	var economy := Economy.new()
	var started := Time.get_ticks_msec()
	economy.setup(world, politics, army)
	print("      economy set up in %d ms, %d buildings" % [Time.get_ticks_msec() - started, economy.facilities.size()])
	army.player = 1

	for c in politics.country_list():
		var own := economy.facilities.filter(func(f: Facility) -> bool: return f.owner == c.id)
		var e := economy.of(c.id)
		print("      %-16s %4.1fM people  %2d buildings  GDP %s/day  budget %s/day  approval %d%%" % [c.name,
				e.population, own.size(), CountryEconomy.money(e.gdp), CountryEconomy.money(e.net), roundi(e.approval)])
		_check(own.size() >= 8, "%s starts with buildings" % c.name)
		var off := own.filter(func(f: Facility) -> bool: return politics.owner[f.hex] != c.id)
		_check(off.is_empty(), "%s's buildings are on its own land" % c.name)

	# Building: the player builds a farm on a green hex.
	var hexes := economy.buildable_hexes("farm", 1)
	_check(not hexes.is_empty(), "there are hexes where Valdoria can build a farm (%d)" % hexes.size())
	var e1 := economy.of(1)
	e1.treasury = 1000.0
	_check(economy.build(1, "farm", hexes[0]) == "", "Valdoria starts building a farm")
	_check(is_equal_approx(e1.treasury, 930.0), "the farm cost $70M")
	_check(economy.build(1, "farm", hexes[0]) != "", "cannot build twice on the same hex")
	_check(economy.build(1, "uranmine", hexes[1]) != "", "a uranium mine needs research")
	var farm: Facility = economy.facilities[economy.facilities.size() - 1]
	for i in 24 * 30:
		economy.step(Economy.HOUR)
	_check(farm.done, "the farm is finished within 30 days")

	# Trade.
	var food: float = e1.stock.agri
	_check(economy.trade(1, "agri", 10) == "" and is_equal_approx(e1.stock.agri, food + 10.0), "buying 10 food")
	_check(economy.trade(1, "agri", -10) == "", "selling 10 food")

	# Capture: a building changes hands with its hex.
	var target: Facility = null
	for f in economy.facilities:
		if f.owner == 2:
			target = f
			break
	politics.set_war(1, 2, true)
	politics.set_owner(target.hex, 1)
	_check(target.owner == 1, "a captured building changes hands")

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
