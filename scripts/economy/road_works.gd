## RoadWorks: building roads and railways during the game.
##
## The player picks two places in the Build tab's planning mode (WayPlanner);
## plan() finds the best line between them on the country's own land and works
## out its length, price and building time. start() pays for it, and then the
## line grows from its start, one stretch of about 20 km at a time. Trains and
## troops use each stretch as soon as it is finished. Building over an older
## kind of line upgrades it. If the land is lost to an enemy, the work stops
## and the money for the unbuilt part is returned.
##
## Computer countries build railways too: where the way by rail between two of
## their towns is a long detour, or where there is none.
class_name RoadWorks
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

const HOUR := 12.0  # sim seconds in a game hour
## A click this close to a town, or to a line, means that town or line (km).
const SNAP_KM := 15.0
## Following an existing line counts as this much of the way, so that new
## lines join old ones that run nearly the same way, but not on big detours.
const REUSE := 0.85
## Computer countries build where the detour by rail is longer than this.
const AI_DETOUR := 1.5
const AI_LONGEST_KM := 800.0
## On the Earth: how many towns near each other a computer country looks at.
const TOWNS_AT_ONCE := 12


## One line under construction.
class Project:
	var side := 0
	var rail := false
	var tier := 1
	var name := ""
	var cells := PackedInt32Array()
	## Days of work and price of each stretch (0 where a line exists already).
	var days := PackedFloat32Array()
	var costs := PackedFloat32Array()
	## The stretch being worked on, and the days spent on it.
	var stretch := 0
	var spent := 0.0

	## How much of the work is done, 0 to 1.
	func share() -> float:
		var all := 0.0
		var done := spent
		for i in days.size():
			all += days[i]
			if i < stretch:
				done += days[i]
		return done / all if all > 0.0 else 1.0


var projects: Array[Project] = []
## The best railways and roads each country can build: country id -> tier.
## (Research raises it too: see best_tier.)
var rail_tech := {}
var road_tech := {}

var _politics: PoliticalMap
var _army: Army
var _economy: Economy
var _roads: RoadNetwork
var _timer := 0.0
var _hours := 0
# Setting up a later year on the Earth: thousands of villages become towns at
# once, and bring_up_to_date() gives them all their roads together.
var at_once := false
var _new_towns: Array[City] = []


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	_roads = army.roads
	for c in politics.country_list():
		rail_tech[c.id] = 1
		road_tech[c.id] = 1
	economy.people.town_founded.connect(_link_town)


func best_tier(side: int, rail: bool) -> int:
	return maxi(rail_tech.get(side, 1) if rail else road_tech.get(side, 1), _economy.research.tier(side, "rail" if rail else "road"))


## What a place on the map means for a line: the town or the line close to
## it, or the place itself.
func snap(p: Vector2, side: int) -> Vector2:
	var best := p
	var best_d := SNAP_KM
	for city in _politics.cities:
		if city.owner == side and Globe.distance(city.position, p) < best_d:
			best_d = Globe.distance(city.position, p)
			best = city.position
	var cell := MovementGrid.cell_at(p)
	if best == p and cell >= 0 and _roads.has_way(cell):
		return _roads.node_of(cell)
	return best


## The best line between two places: { "error": why it cannot be built, or "",
## "cells", "points" (roughly, for the preview), "km", "cost" ($M), "days",
## "new_km" (without the parts that exist already) }.
## `land` is land_for(), made once while the player moves the mouse around.
func plan(side: int, from: Vector2, to: Vector2, rail: bool, land: PackedFloat32Array) -> Dictionary:
	var out := {"error": "", "cells": PackedInt32Array(), "points": PackedVector2Array(), "km": 0.0,
			"new_km": 0.0, "cost": 0.0, "days": 0.0, "day_list": PackedFloat32Array(),
			"cost_list": PackedFloat32Array(), "tier": best_tier(side, rail)}
	var a := MovementGrid.cell_at(from)
	var b := MovementGrid.cell_at(to)
	for cell in [a, b]:
		if cell < 0 or not _holds(side, cell):
			out.error = "Lines can only be built on your own land."
			return out
	if a == b:
		out.error = "Too short: pick a place further away."
		return out
	var cells := MovementGrid.a_star(a, b, land, REUSE)
	if cells.is_empty():
		out.error = "There is no way there over your own land."
		return out
	out.cells = cells
	var data := _roads.data
	var kind := _roads.kind(rail, out.tier)
	var effort: Dictionary = data.terrain_effort
	out.points.append(_roads.spot(cells[0]))
	for i in cells.size() - 1:
		var here := _roads.spot(cells[i])
		var there := _roads.spot(cells[i + 1])
		out.points.append(there)
		var km := here.distance_to(there)
		out.km += km
		var link := _roads.link_between(cells[i], cells[i + 1])
		var tier_there := 0 if link == null else (link.rail if rail else link.road)
		if tier_there >= out.tier:
			out.day_list.append(0.0)
			out.cost_list.append(0.0)
			continue
		var hard: float = (float(effort[_terrain_key(cells[i])]) + float(effort[_terrain_key(cells[i + 1])])) / 2.0
		var cost: float = km * kind.cost_per_km * hard \
				+ _roads.crossings(cells[i], cells[i + 1]) * float(data.bridge_cost["rail" if rail else "road"])
		if tier_there > 0:
			cost *= data.upgrade_share
		var days: float = km * hard / kind.km_per_day
		out.new_km += km
		out.cost += cost
		out.days += days
		out.day_list.append(days)
		out.cost_list.append(cost)
	if out.new_km == 0.0:
		out.error = "There is already a %s there." % String(kind.name).to_lower()
	return out


## How hard each cell is to build through for a country (see plan).
func land_for(side: int, rail: bool) -> PackedFloat32Array:
	_army.refresh_borders()
	return _roads.land_costs([side], 0xff if rail else 0xff00, REUSE)


## Pay for a line and start building it (`free`: local people build it
## themselves). Returns "" or the reason why not.
func start(side: int, from: Vector2, to: Vector2, rail: bool, free := false) -> String:
	return _start(side, from, to, rail, plan(side, from, to, rail, land_for(side, rail)), free)


func _start(side: int, from: Vector2, to: Vector2, rail: bool, line: Dictionary, free := false) -> String:
	if line.error != "":
		return line.error
	var e := _economy.of(side)
	if free or _army.cheats.has("free", side):
		line.cost = 0.0
		(line.cost_list as PackedFloat32Array).fill(0.0)
	if e.treasury < line.cost:
		return "Not enough money: the line costs %s." % CountryEconomy.money(line.cost)
	e.treasury -= line.cost
	var p := Project.new()
	p.side = side
	p.rail = rail
	p.tier = line.tier
	p.cells = line.cells
	p.days = line.day_list
	p.costs = line.cost_list
	p.name = "%s %s" % [_roads.kind(rail, p.tier).name, _places_text(side, from, to)]
	_roads.plan_line(p.cells)
	projects.append(p)
	if side == _army.player:
		message.emit("Work has begun: %s, %d km, about %d days." % [p.name, line.new_km, ceili(line.days)], "good")
	return ""


## All railways and roads as good as their owners can build them, but no
## high-speed lines yet, and the lines under construction finished (a game that
## starts later than 1900: see Starts).
func bring_up_to_date() -> void:
	for p: Project in projects:
		for i in p.cells.size() - 1:
			_roads.add_link(p.cells[i], p.cells[i + 1], p.rail, p.tier)
	projects.clear()
	_new_towns.sort_custom(func(a: City, b: City) -> bool: return a.owner < b.owner if a.owner != b.owner else a.hex < b.hex)
	var wanted: Array = []
	for city in _new_towns:
		var nearest := _nearest_town(city)
		if nearest != null and not _roads.has_way(MovementGrid.cell_at(city.position)):
			wanted.append([city.position, nearest.position, city.owner])
	if not wanted.is_empty():
		_roads.add_roads(wanted)
	_new_towns.clear()
	at_once = false
	var cells := {}
	for link: RoadNetwork.Link in _roads.links.values():
		cells[link.a] = true
		cells[link.b] = true
		var at := MovementGrid.centre(link.a)
		var side := _politics.owner_of(HexGrid.hex_at(at.x, at.y))
		if side <= 0:
			continue
		if link.rail > 0:
			link.rail = maxi(link.rail, mini(best_tier(side, true), 3))
		if link.road > 0:
			link.road = maxi(link.road, best_tier(side, false))
	_roads.links_changed.emit(_roads.links.values())
	_army.roads_built(PackedInt32Array(cells.keys()))


## Called for every fixed simulation step.
func step(dt: float) -> void:
	_timer += dt
	if _timer < HOUR - 1e-6:
		return
	_timer -= HOUR
	_hours += 1
	_work()
	_army.learn_roads()
	# Every computer country thinks about its railways every 10 days, each at
	# its own hour.
	var turn := _hours % 240
	if turn <= _politics.turns() and turn > 0 and _politics.on_turn(turn) != _army.player:
		_think(_politics.on_turn(turn))


## One hour of work on every line.
func _work() -> void:
	var built := PackedInt32Array()
	for p: Project in projects.duplicate():
		p.spent += 1.0e6 if _army.cheats.has("quick", p.side) else (1.0 + (_economy.of(p.side).spending.infra - 0.03) * 5.0) / 24.0
		while p.stretch < p.days.size():
			var a := p.cells[p.stretch]
			var b := p.cells[p.stretch + 1]
			if _politics.countries[p.side].surrendered or not _holds(p.side, a) or not _holds(p.side, b):
				_abandon(p)
				break
			if p.spent < p.days[p.stretch]:
				break
			p.spent -= p.days[p.stretch]
			if p.days[p.stretch] > 0.0:
				_roads.add_link(a, b, p.rail, p.tier)
				_roads.link_built(a, b)
				built.append_array([a, b])
			p.stretch += 1
		if p.stretch == p.days.size():
			projects.erase(p)
			if p.side == _army.player:
				message.emit("%s is finished." % p.name, "good")
	if not built.is_empty():
		_army.roads_built(built)


## A new town builds a road to the nearest other town, unless it has one.
func _link_town(city: City) -> void:
	if _roads.has_way(MovementGrid.cell_at(city.position)):
		return
	if at_once:
		_new_towns.append(city)
		return
	var nearest := _nearest_town(city)
	if nearest != null:
		start(city.owner, city.position, nearest.position, false, true)


func _nearest_town(city: City) -> City:
	var nearest: City = null
	for other in _politics.towns_of(city.owner):
		if other != city and _politics.island_of(other.hex) == _politics.island_of(city.hex) \
				and (nearest == null or Globe.distance(other.position, city.position)
				< Globe.distance(nearest.position, city.position)):
			nearest = other
	return nearest


func _abandon(p: Project) -> void:
	projects.erase(p)
	var left := 0.0
	for i in range(p.stretch, p.costs.size()):
		left += p.costs[i]
	_economy.of(p.side).treasury += left
	_roads.drop_plan(p.cells)
	# Another project may have planned the same stretch.
	for other in projects:
		_roads.plan_line(other.cells)
	if p.side == _army.player:
		message.emit("Work on the %s has stopped: the land is lost. %s was saved." % [p.name,
				CountryEconomy.money(left)], "bad")


## A computer country looks for the two of its towns with the worst way by
## rail between them, and builds a railway there if it can afford it.
func _think(side: int) -> void:
	var e := _economy.of(side)
	if _politics.countries[side].surrendered or e.treasury < 800.0 \
			or projects.any(func(p: Project) -> bool: return p.side == side):
		return
	var own := _politics.towns_of(side)
	var land := PackedFloat32Array()
	var tries: Array = []  # [how bad, from, to]
	if MapPlan.is_earth():
		tries = _worst_ways(own)
		own = []
	for i in own.size():
		var reach := _roads.rail_distances(MovementGrid.cell_at(own[i].position))
		for j in range(i + 1, own.size()):
			var km := Globe.distance(own[i].position, own[j].position)
			if km > AI_LONGEST_KM or _politics.island_of(own[i].hex) != _politics.island_of(own[j].hex):
				continue
			var detour: float = reach.get(MovementGrid.cell_at(own[j].position), km * 10.0) / maxf(km, 1.0)
			if detour > AI_DETOUR:
				tries.append([detour, own[i].position, own[j].position])
	tries.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	for t: Array in tries.slice(0, 3):
		if land.is_empty():
			land = land_for(side, true)
		var line := plan(side, t[1], t[2], true, land)
		# Not when the best line is a detour as well (round a bay, say).
		if line.error == "" and line.cost < e.treasury * 0.35 \
				and line.km < Globe.distance(t[1], t[2]) * minf(t[0], 3.0) * 0.85:
			_start(side, t[1], t[2], true, line)
			return


## On the Earth a country can have hundreds of towns: each time it looks at one of
## them and those around it. Returns what _think() needs: [how bad, from, to].
func _worst_ways(own: Array[City]) -> Array:
	var out: Array = []
	if own.size() < 2 or MovementGrid.native == null:
		return out
	var middle := own[(_hours / 240 * 7) % own.size()]
	var near: Array = []
	for city in own:
		var km := Globe.distance(city.position, middle.position)
		if km < AI_LONGEST_KM and _politics.island_of(city.hex) == _politics.island_of(middle.hex):
			near.append([km, city])
	near.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	near = near.slice(0, TOWNS_AT_ONCE)
	var cells := PackedInt32Array()
	for pair: Array in near:
		cells.append(MovementGrid.cell_at((pair[1] as City).position))
	for i in near.size() - 1:
		var reach := _roads.rail_km(cells[i], cells.slice(i + 1), ceili(AI_LONGEST_KM * 2.0 / MovementGrid.CELL_KM))
		for j in range(i + 1, near.size()):
			var a: Vector2 = near[i][1].position
			var b: Vector2 = near[j][1].position
			var km := Globe.distance(a, b)
			var detour := minf(reach[j - i - 1], km * 10.0) / maxf(km, 1.0)
			if km <= AI_LONGEST_KM and cells[i] != cells[j] and detour > AI_DETOUR:
				out.append([detour, a, b])
	return out


## Does a country hold a cell? A coastal town's cell can be mostly sea, so
## the spot where lines meet (the town) counts as well as the centre.
func _holds(side: int, cell: int) -> bool:
	for p: Vector2 in [MovementGrid.centre(cell), _roads.spot(cell)]:
		if _politics.owner_of(HexGrid.hex_at(p.x, p.y)) == side:
			return true
	return false


func _terrain_key(cell: int) -> String:
	var key: String = UnitTypes.TERRAIN_KEYS[_army.grid.terrain[cell]]
	return key if _roads.data.terrain_effort.has(key) else "plains"


## "from Valdris to Halden", or "from Valdris to a point 90 km east of Halden".
func _places_text(side: int, from: Vector2, to: Vector2) -> String:
	var names: Array[String] = []
	for p: Vector2 in [from, to]:
		var nearest: City = null
		for city in _politics.cities:
			if city.owner == side and (nearest == null
					or Globe.distance(city.position, p) < Globe.distance(nearest.position, p)):
				nearest = city
		if nearest == null:
			names.append("the coast")
		elif Globe.distance(nearest.position, p) < SNAP_KM:
			names.append(nearest.name)
		else:
			var way := Globe.delta(nearest.position, p)
			var compass := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
			names.append("a point %d km %s of %s" % [roundi(way.length() / 10.0) * 10,
					compass[posmod(roundi(way.angle() / (TAU / 8.0)), 8)], nearest.name])
	return "from %s to %s" % names
