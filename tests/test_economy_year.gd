## Tests for the economy: a year of peace in every country. A test of its own
## because it takes long. Run with:
##   godot --headless --path . --script res://tests/test_economy_year.gd
extends SceneTree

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
	var started := Time.get_ticks_msec()
	for day in 365:
		for h in 24:
			economy.step(Economy.HOUR)
	print("      a year of economy in %d ms" % (Time.get_ticks_msec() - started))
	for c in politics.country_list():
		var e := economy.of(c.id)
		var short := PackedStringArray()
		for k: String in e.shortage:
			if e.shortage[k] > 0.05:
				short.append("%s %d%%" % [k, roundi(e.shortage[k] * 100)])
		print("      after a year %-16s treasury %s  budget %s/day  approval %d%%  unemployment %.1f%%  short: %s" % [
				c.name, CountryEconomy.money(e.treasury), CountryEconomy.money(e.net), roundi(e.approval),
				e.unemployment * 100, ", ".join(short)])
		_check(e.treasury > -2000.0, "%s does not go deeply into debt in a year of peace" % c.name)
		_check(e.approval > 35.0, "%s's people are not in revolt after a year of peace" % c.name)
	var total := economy.facilities.size()
	print("      %d buildings after a year (the computer countries build)" % total)

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
