## Supply: ammunition and fuel for the armies.
##
## Every unit carries ammunition for a few days of steady fire (data/units.json).
## Firing uses it up. Below a quarter the unit saves its shots and hits less
## hard; with none left it cannot fire. Where supply is good, it waits for the
## next wagons; elsewhere it pulls back by itself to where it can be supplied,
## then returns to where it was. Vehicles use fuel in the same way
## when they drive (none do in 1900: men, horses and trains need no petrol).
##
## New ammunition comes from the depots: the country's own cities and forts. It
## travels by train, then by horse-drawn wagon, and only over the country's own
## land (and that of allies in the same war, see Alliances). So what counts is how many hours a unit is from the nearest depot:
## close to a railway supply is good, far away in the mountains it is poor, and
## a unit surrounded by the enemy gets nothing. The ammunition itself is taken
## from the country's military goods (and fuel from its petroleum).
##
## The hours are worked out for every 20 km cell on a worker thread, one
## country each game hour in turn.
class_name Supply
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A country's supply map was worked out again.
signal updated(side: int)

const HOUR := 12.0  # sim seconds in a game hour
## With less ammunition than this (in percent) a unit fires weakly.
const LOW := 25.0
## A unit that pulled back goes to the front again with this much.
const READY := 85.0
## Supplies come this much later out of the towns of an ally in the same war.
const FROM_ALLIES_HOURS := 6.0
## Aircraft get no bombs or shells when the country has fewer military goods
## than this: the last ones are for the troops.
const TROOPS_FIRST := 20.0

var _politics: PoliticalMap
var _army: Army
var _economy: Economy
var _timer := 0.0
var _turn := 0
# Country id -> hours from the nearest depot for each cell (INF: no way), and
# the next cell on the way to it. On the Earth only for the part of the map the
# country can supply (_boxes; the last columns may be round the world).
var _hours := {}
var _towards := {}
var _boxes := {}
# Searches running on worker threads: Arrays [task, side, result].
var _tasks: Array = []


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	for c in politics.country_list():
		_begin(c.id)
	finish()


## Called for every fixed simulation step.
func step(dt: float) -> void:
	if not _tasks.is_empty():
		_collect(false)
	_timer += dt
	if _timer < HOUR - 1e-6:
		return
	_timer -= HOUR
	_turn = _turn % _politics.turns() + 1
	if not _politics.countries[_politics.on_turn(_turn)].surrendered:
		_begin(_politics.on_turn(_turn))
	for u: Unit in _army.sync().needing_supply():
		_supply(u)


## How many hours a place is from the nearest depot (INF: cut off).
func hours_to(side: int, p: Vector2) -> float:
	var cell := _best_cell(side, p)
	return _hours[side][_place(side, cell)] if cell >= 0 else INF


## How well a unit there would be supplied: 1 = fully, 0 = not at all.
func quality(side: int, p: Vector2) -> float:
	return quality_of(hours_to(side, p))


func quality_of(hours: float) -> float:
	var types := _army.types
	return clampf(inverse_lerp(types.supply_none_hours, types.supply_full_hours, hours), 0.0, 1.0) if hours < INF else 0.0


## The hours for the supply map: [the part of the map, hours for its cells].
func hours_map(side: int) -> Array:
	return [_box(side), _hours.get(side, PackedFloat32Array())]


func _box(side: int) -> Rect2i:
	return _boxes.get(side, Rect2i(0, 0, MovementGrid.COLS, MovementGrid.ROWS))


# Where a cell is in a country's lists (-1: it cannot supply anything there).
func _place(side: int, cell: int) -> int:
	if not _boxes.has(side):
		return cell
	var box: Rect2i = _boxes[side]
	var col := posmod(cell % MovementGrid.COLS - box.position.x, MovementGrid.COLS)
	var row := cell / MovementGrid.COLS - box.position.y
	return row * box.size.x + col if row >= 0 and row < box.size.y and col < box.size.x else -1


# A unit's cell, or the best one next to it: at the front, the cell a unit
# stands in may still count as the enemy's.
func _best_cell(side: int, p: Vector2) -> int:
	var cell := MovementGrid.cell_at(p)
	if cell < 0 or not _hours.has(side):
		return -1
	var hours: PackedFloat32Array = _hours[side]
	var here := _place(side, cell)
	if here >= 0 and hours[here] < INF:
		return cell
	var best := -1
	var least := INF
	for i in 8:
		var step: Vector3 = MovementGrid.STEPS[i]
		var row := cell / MovementGrid.COLS + int(step.y)
		if row < 0 or row >= MovementGrid.ROWS:
			continue
		var n := row * MovementGrid.COLS + posmod(cell % MovementGrid.COLS + int(step.x), MovementGrid.COLS)
		var place := _place(side, n)
		if place >= 0 and hours[place] < least:
			best = n
			least = hours[place]
	return best


# ---------------------------------------------------------------- the map

func _begin(side: int) -> void:
	var depots := {}
	for city in _politics.towns_of(side):
		depots[MovementGrid.cell_at(city.position)] = 0.0
	for friend in _politics.lets_through(side):
		for city in _politics.towns_of(friend):
			depots[MovementGrid.cell_at(city.position)] = FROM_ALLIES_HOURS
	for cell in _army.navy.beaches(side):  # by ship, to where troops landed
		if not depots.has(cell):
			depots[cell] = FROM_ALLIES_HOURS
	for p in _army.sync().fort_positions(side):
		depots[MovementGrid.cell_at(p)] = 0.0
	if _economy != null:
		for f in _economy.buildings_of(side):
			if f.kind == "port" and f.done:
				depots[MovementGrid.cell_at(f.position)] = 0.0
	var costs := _army.supply_costs(side, depots.keys())
	var result := []
	var task := WorkerThreadPool.add_task(func() -> void:
			var found := MovementGrid.spread(depots, costs, 0, 0)
			if MapPlan.is_earth():
				var boxed := MapTables.boxed(found[0], found[1], MovementGrid.COLS)
				found = [boxed[1], boxed[2], boxed[0]]
			result.append_array(found), false, "Supply")
	_tasks.append([task, side, result])


func _collect(wait: bool) -> void:
	var still: Array = []
	for t: Array in _tasks:
		if not wait and not WorkerThreadPool.is_task_completed(t[0]):
			still.append(t)
			continue
		WorkerThreadPool.wait_for_task_completion(t[0])
		var hours: PackedFloat32Array = t[2][0]
		var faster := 1.0 + _economy.research.bonus(t[1], "supply") if _economy != null else 1.0
		if faster > 1.0:
			hours = MapTables.divided(hours, faster)
		_hours[t[1]] = hours
		_towards[t[1]] = t[2][1]
		if t[2].size() > 2:
			_boxes[t[1]] = t[2][2]
		updated.emit(t[1])
	_tasks = still


## Wait for the searches that are running (set-up and tests).
func finish() -> void:
	_collect(true)


## Work out one country's map now (for tests).
func update_now(side: int) -> void:
	_begin(side)
	finish()


# ---------------------------------------------------------------- the units

## One hour of supply for a unit.
func _supply(u: Unit) -> void:
	if _army.cheats.has("supplied", u.side):
		u.ammo = 100.0
		u.fuel = 100.0
		u.ran_out = false
		u.cut_off = false
	if u.at_sea():
		return
	if u.domain == "air":
		_ready_aircraft(u)
		return
	if u.domain == "sea":
		_army.navy.supply(u)
		return
	if u.ammo >= 100.0 and u.fuel >= 100.0:
		if u.resupplying:
			_send_back(u)
		return
	var good := quality(u.side, u.position)
	if u.ammo <= 0.0 and not u.ran_out and u.mobile and u.ammo_days > 0.0 and u.strike_km <= 0.0:
		u.ran_out = true
		if good < 0.5:
			_pull_back(u)
	elif u.cut_off and good > 0.0:
		u.cut_off = false  # there is a way out again
		if u.ammo <= LOW and good < 0.5 and not u.is_moving():
			_pull_back(u)
	if good > 0.0:
		var share := good * 100.0 / _army.types.refill_hours
		if _army.time - u.last_hit < 2.0 or _army.time - u.last_fired < 2.0:
			share *= 0.5  # carrying it forward under fire
		# The last ammunition is for the troops, not for missiles.
		if u.strike_km <= 0.0 or _economy == null or _economy.of(u.side).stock.mil >= TROOPS_FIRST:
			u.ammo = minf(100.0, u.ammo + _draw(u.side, "mil", u.ammo_goods, minf(share, 100.0 - u.ammo)))
		u.fuel = minf(100.0, u.fuel + _draw(u.side, "oil", u.fuel_goods, minf(share, 100.0 - u.fuel)))
	if u.resupplying:
		# Also when the stores are empty and there is nothing to wait for.
		var empty: bool = _economy != null and _economy.of(u.side).stock.mil <= 0.0
		if u.ammo >= READY or (empty and u.ammo > LOW and not u.is_moving()):
			_send_back(u)
	elif u.ammo > LOW:
		u.ran_out = false


## An hour of refuelling and rearming for an aircraft unit at its airfield.
func _ready_aircraft(u: Unit) -> void:
	if u.flying or u.base == null:
		return
	var good := quality(u.side, u.position) if u.base.ship == null else 1.0
	var share := good * 100.0 / float(_army.types.air.refill_hours)
	if short_of(u) != "military goods":
		u.ammo = minf(100.0, u.ammo + _draw(u.side, "mil", u.ammo_goods, minf(share, 100.0 - u.ammo)))
	u.fuel = minf(100.0, u.fuel + _draw(u.side, "oil", u.fuel_goods, minf(share, 100.0 - u.fuel)))


## What the country lacks to get an aircraft unit ready ("" if nothing).
func short_of(u: Unit) -> String:
	if _economy == null:
		return ""
	var stock := _economy.of(u.side).stock
	if u.ammo < 99.0 and u.ammo_goods > 0.0 and stock.mil < TROOPS_FIRST:
		return "military goods"
	return "petroleum" if u.fuel < 99.0 and stock.oil <= 0.01 else ""


## Take goods for `percent` of a full load from the country's stores. Returns
## the percentage it got.
func _draw(side: int, commodity: String, full_load: float, percent: float) -> float:
	if percent <= 0.0:
		return 0.0
	if full_load <= 0.0 or _economy == null:
		return percent
	var e := _economy.of(side)
	var want := full_load * percent / 100.0
	var got := minf(want, maxf(0.0, e.stock[commodity]))
	e.stock[commodity] -= got
	e.army_drew[commodity] = e.army_drew.get(commodity, 0.0) + got
	return percent * got / want


## Out of ammunition: go back along the way the supplies come, to the first
## place where they arrive well.
func _pull_back(u: Unit) -> void:
	var cell := _best_cell(u.side, u.position)
	var own := u.side == _army.player
	if cell < 0:
		u.cut_off = true
		if own:
			message.emit("%s is cut off and out of ammunition." % u.name, "bad")
		return
	var hours: PackedFloat32Array = _hours[u.side]
	var towards: PackedInt32Array = _towards[u.side]
	var steps := 0
	# At least 40 km back, out of the enemy's reach.
	while towards[_place(u.side, cell)] != -1 and (quality_of(hours[_place(u.side, cell)]) < 0.8 or steps < 2):
		cell = towards[_place(u.side, cell)]
		steps += 1
	if steps == 0:
		if own:
			message.emit("%s is out of ammunition and waits for supplies." % u.name, "warn")
		return
	var spot := _army.roads.node_of(cell)
	var was := u.position
	var target := u.target
	var ordered := u.player_order
	if _army.order_move(u, spot) != "":
		return
	u.player_order = ordered  # it goes on with the player's order afterwards
	u.resupplying = true
	u.came_from = was
	u.old_target = target
	if own:
		message.emit("%s is out of ammunition and pulls back to resupply." % u.name, "warn")


func _send_back(u: Unit) -> void:
	var target := u.old_target
	var place := u.came_from
	u.resupplying = false
	u.ran_out = false
	u.old_target = null
	if u.side != _army.player:
		return  # the computer generals decide
	message.emit("%s has fresh ammunition and returns to its position." % u.name, "good")
	var ordered := u.player_order
	if target == null or not target.alive or not target.seen or _army.order_attack(u, target) != "":
		_army.order_move(u, place)
	u.player_order = ordered
