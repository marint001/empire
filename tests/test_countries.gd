## Automated checks for countries, territory, cities and resources:
##   Godot_console.exe --headless --path . --script res://tests/test_countries.gd
extends SceneTree

var _failed := 0


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	var politics := PoliticalMap.new()
	var started := Time.get_ticks_msec()
	politics.setup(world)
	print("      countries set up in %.2f s" % ((Time.get_ticks_msec() - started) / 1000.0))

	var list := politics.country_list()
	_check(list.size() == 8, "8 countries")

	# Every land hex belongs to a country; no sea hex does.
	var wrong := 0
	for h in HexGrid.COUNT:
		if bool(world.hex_land[h]) != (politics.owner[h] > 0):
			wrong += 1
	_check(wrong == 0, "every land hex has an owner, no sea hex has one (%d wrong)" % wrong)

	var land_hexes := 0
	for v in world.hex_land:
		land_hexes += v
	var total := 0
	for c in list:
		total += c.land
		var share := 100.0 * c.land / land_hexes
		print("      %-16s %5d hexes (%4.1f%%)  %d cities  neighbours %s" % [c.name, c.land, share,
				c.cities.size(), ", ".join(Array(politics.neighbours[c.id]).map(func(n): return politics.countries[n].name))])
		_check(share > 2.0, "%s has a real piece of land" % c.name)
		_check(politics.owner_of(c.capital_hex) == c.id, "%s owns its capital" % c.name)
		_check(c.cities.size() >= 2, "%s has at least 2 cities" % c.name)
		_check(politics.owner_of(HexGrid.hex_at(c.label_position.x, c.label_position.y)) == c.id,
				"%s's name is written on its own land" % c.name)
	_check(total == land_hexes, "land counts add up (%d)" % total)

	# Island nations have no land border; continental ones do.
	for c in list:
		if c.island:
			_check(politics.neighbours[c.id].is_empty(), "%s has no land border" % c.name)
		else:
			_check(not politics.neighbours[c.id].is_empty(), "%s has land neighbours" % c.name)

	# Towns stay apart and off the mountains.
	var close := 0
	for a in politics.cities:
		for b in politics.cities:
			if a != b and a.owner == b.owner and a.position.distance_to(b.position) < PoliticalMap.MIN_TOWN_SPACING:
				close += 1
	_check(close == 0, "towns of a country are at least 150 km apart")

	# Capturing a hex moves it, and its city, to the new owner.
	var valdoria := politics.countries[1]
	var town := valdoria.cities[1]
	var changed := []
	politics.hex_changed.connect(func(h): changed.append(h))
	politics.set_owner(town.hex, 2)
	_check(town.owner == 2 and politics.owner_of(town.hex) == 2, "a captured town changes hands")
	_check(valdoria.land == valdoria.start_land - 1 and politics.countries[2].land == politics.countries[2].start_land + 1,
			"land counts follow a capture")
	_check(changed == [town.hex], "capturing tells the map to redraw that hex")

	# Resources: each kind exists, and the rare ones are rare.
	for bit: int in WorldMap.DEPOSIT_NAMES:
		var n := 0
		for h in HexGrid.COUNT:
			if world.hex_deposits[h] & bit:
				n += 1
		print("      %-10s %5d hexes" % [WorldMap.DEPOSIT_NAMES[bit], n])
		_check(n > 30, "there is some %s" % WorldMap.DEPOSIT_NAMES[bit])
		if bit <= WorldMap.Deposit.RUBBER:
			_check(n < 8000, "%s is not everywhere" % WorldMap.DEPOSIT_NAMES[bit])

	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)
