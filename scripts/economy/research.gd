## Research: the technologies of every country. The tree is in
## data/research.json; what a country knows is in its CountryEconomy.
##
## A country has a list of technologies it wants (`research_queue`). Each
## finished research centre (the "lab" building) works on one of them, the
## first ones whose needs are known. The money is the Research spending of the
## budget: it is divided over the technologies being worked on, and each can use
## only so much a day. What cannot be used is not spent. No year is needed for
## anything, but what is far ahead of the rest of the world costs more.
##
## What a technology gives (new units and buildings, better roads, more from
## the same buildings...) is asked for by the other parts of the game:
## can_make(), tier(), bonus() and makes_more().
##
## Computer countries follow the same rules and choose for themselves. The
## player can let the centres do that too (auto research), with a preference.
class_name Research
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A country has a new technology.
signal learned(side: int, id: String)

const DATA_PATH := "res://data/research.json"
## Computer countries build research centres up to this many, when this rich.
const AI_CENTRES := 4
const AI_CENTRE_MONEY := 1500.0
## The player hears at most this often (hours) that nobody has work.
const REMIND_EVERY := 24 * 30
## What auto research can prefer: name on the button, and the tabs of the tree
## in the data file it looks at first ([] = everything alike).
const FOCUS := {"balanced": ["A bit of everything", []], "economy": ["Economy first", ["technology"]],
		"army": ["Armed forces first", ["units"]]}
## Everything a technology can add to a country as a number (see bonus()).
const BONUSES := ["growth", "research", "build", "sight", "killed", "income", "approval", "train", "repair", "supply"]

## The data file, as read; and its technologies: id -> entry.
var data := {}
var techs := {}

var _politics: PoliticalMap
var _army: Army
var _economy: Economy
# "unit:tank_first" or "building:uranmine" -> the technology that brings it.
var _brought_by := {}
# What the average country knows, as an era (1.0 = nothing yet), once a day.
var _average := 1.0
## How many technologies can be researched at all.
var open_techs := 0
var _quiet := 0
# Country id -> its finished research centres, counted when first asked for.
var _centres := {}
var _rng := RandomNumberGenerator.new()


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	_rng.seed = MapNoise.SEED + 23
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	data = parsed
	techs = data.techs
	for id: String in techs:
		if not is_soon(id):
			open_techs += 1
		for what: String in ["unit", "building"]:
			for kind: String in techs[id].gives.get(what, []):
				_brought_by["%s:%s" % [what, kind]] = id


# ---------------------------------------------------------------- what is known

func is_known(side: int, id: String) -> bool:
	return _economy.of(side).known.has(id)


## Shown in the tree, but the game has no such units yet.
func is_soon(id: String) -> bool:
	return techs[id].get("soon", false)


## The technology that brings a kind of "unit" or "building" ("" if none is needed).
func needed_for(what: String, kind: String) -> String:
	return _brought_by.get("%s:%s" % [what, kind], "")


## May a country make this kind of "unit" or "building"?
func can_make(side: int, what: String, kind: String) -> bool:
	var id := needed_for(what, kind)
	return id == "" or is_known(side, id)


## The best kind of "rail" or "road" a country can build (1 at the start).
func tier(side: int, way: String) -> int:
	var best := 1
	for id: String in _economy.of(side).known:
		best = maxi(best, int(techs[id].gives.get(way, 1)))
	return best


## Everything a country's technologies add up to for one of BONUSES (0 = nothing).
func bonus(side: int, what: String) -> float:
	return _economy.of(side).bonuses.get(what, 0.0)


## How much more a kind of building makes than in 1900 (1.0 = the same).
func makes_more(side: int, kind: String) -> float:
	return 1.0 + float(_economy.of(side).makes_more.get(kind, 0.0))


## A country has worked out a technology (or is given it).
func learn(side: int, id: String) -> void:
	var e := _economy.of(side)
	if e.known.has(id):
		return
	e.known[id] = true
	e.research_queue.erase(id)
	e.research_done.erase(id)
	var gives: Dictionary = techs[id].gives
	for what: String in BONUSES:
		if gives.has(what):
			e.bonuses[what] = e.bonuses.get(what, 0.0) + float(gives[what])
	for kind: String in gives.get("make", {}):
		e.makes_more[kind] = e.makes_more.get(kind, 0.0) + float(gives.make[kind])
	_army.sight_factor[side] = 1.0 + bonus(side, "sight")
	learned.emit(side, id)
	if side == _army.player:
		message.emit("New technology: %s. %s" % [techs[id].name, gives_text(id)], "good")


# ---------------------------------------------------------------- choosing

## Everything a country must still learn before this technology, in order.
func missing(side: int, id: String) -> Array[String]:
	var out: Array[String] = []
	_add_missing(_economy.of(side).known, id, out)
	return out


# Each technology is looked at once: walking every way through the tree would
# take thousands of steps for the last eras.
func _add_missing(known: Dictionary, id: String, out: Array[String]) -> void:
	for need: String in techs[id].needs:
		if not known.has(need) and need not in out:
			_add_missing(known, need, out)
			out.append(need)


## Is everything known that this technology needs?
func is_open(side: int, id: String) -> bool:
	var known := _economy.of(side).known
	for need: String in techs[id].needs:
		if not known.has(need):
			return false
	return true


## Put a technology on the list, with everything it needs first. Returns "" or
## the reason why not.
func add(side: int, id: String) -> String:
	if is_known(side, id):
		return "You know %s already." % techs[id].name
	if is_soon(id):
		return "%s cannot be researched yet: it comes with a later step of the game." % techs[id].name
	var queue := _economy.of(side).research_queue
	for each: String in missing(side, id) + ([id] as Array[String]):
		if each not in queue:
			queue.append(each)
	_economy.work_out_budget(side)
	return ""


## Take a technology off the list, and with it everything that needs it. The
## work done on it is kept.
func remove(side: int, id: String) -> void:
	var queue := _economy.of(side).research_queue
	queue.erase(id)
	for other: String in queue.duplicate():
		if id in missing(side, other):
			queue.erase(other)
	_economy.work_out_budget(side)


## Work on this first (its needs go before it).
func put_first(side: int, id: String) -> void:
	var queue := _economy.of(side).research_queue
	var first: Array[String] = missing(side, id)
	first.append(id)
	for each in first:
		queue.erase(each)
	for i in first.size():
		queue.insert(i, first[i])
	_economy.work_out_budget(side)


# ---------------------------------------------------------------- the work

## A country's finished research centres.
func centres(side: int) -> int:
	if _centres.has(side):
		return _centres[side]
	var n := 0
	for f in _economy.facilities:
		if f.owner == side and f.done and f.kind == "lab":
			n += 1
	_centres[side] = n
	return n


## A building was finished, added or captured: count the centres again.
func buildings_changed() -> void:
	_centres.clear()


## The technologies being worked on now: one for each research centre.
func active(side: int) -> Array[String]:
	var out: Array[String] = []
	var queue := _economy.of(side).research_queue
	if queue.is_empty():
		return out
	var places := centres(side)
	for id in queue:
		if out.size() >= places:
			break
		if is_open(side, id):
			out.append(id)
	return out


## What a technology costs a country in $M today.
func cost(side: int, id: String) -> float:
	var era: Dictionary = data.eras[int(techs[id].era) - 1]
	var ahead := maxf(0.0, float(techs[id].era) - _average - 1.0)
	return float(era.cost) * float(techs[id].get("size", 1.0)) * (1.0 + ahead * float(data.ahead_cost))


## The most a technology can use in a day, in $M. (Its fewest days are the same
## whatever it costs.)
func most_a_day(side: int, id: String) -> float:
	var era: Dictionary = data.eras[int(techs[id].era) - 1]
	return cost(side, id) / (float(era.days) * float(techs[id].get("size", 1.0)))


## How the research money is divided today: technology -> $M a day. Everyone
## gets the same, and what one cannot use goes to the others.
func shares(side: int) -> Dictionary:
	var out := {}
	var e := _economy.of(side)
	var left: float = e.gdp * float(e.spending.get("rnd", 0.0))
	var list := active(side)
	list.sort_custom(func(a: String, b: String) -> bool: return most_a_day(side, a) < most_a_day(side, b))
	for i in list.size():
		var share := minf(left / (list.size() - i), most_a_day(side, list[i]))
		out[list[i]] = share
		left -= share
	return out


## What research really costs a day: money nobody can use stays in the treasury.
func spending(side: int) -> float:
	var sum := 0.0
	for share: float in shares(side).values():
		sum += share
	return sum


## How much further the money goes than in 1900: computers and good schools.
func speed(side: int) -> float:
	return (1.0 + bonus(side, "research")) * (1.0 + (_economy.of(side).skill - 40.0) * 0.01)


## How far a technology is, 0 to 1.
func progress(side: int, id: String) -> float:
	return clampf(float(_economy.of(side).research_done.get(id, 0.0)) / cost(side, id), 0.0, 1.0)


## Days until a technology that is being worked on is ready (INF without money).
func days_left(side: int, id: String) -> float:
	var pace: float = shares(side).get(id, 0.0) * speed(side)
	if pace <= 0.0:
		return INF
	return (cost(side, id) - float(_economy.of(side).research_done.get(id, 0.0))) / pace


## One game hour for a country (called by Economy).
func hour_passed(side: int) -> void:
	var e := _economy.of(side)
	if side != _army.player or e.research_auto:
		_keep_busy(side)
	if e.research_queue.is_empty():
		if side != _army.player or e.research_auto:
			pass  # there is nothing left to learn, or no research centre
		elif _quiet > 0:
			_quiet -= 1
		elif centres(side) > 0:
			_quiet = REMIND_EVERY
			message.emit("Your research centres have nothing to do. Press R and pick a technology, or tick Auto research.", "warn")
		return
	var today := shares(side)
	var pace := speed(side) / 24.0
	for id: String in today:
		e.research_done[id] = float(e.research_done.get(id, 0.0)) + float(today[id]) * pace
		if e.research_done[id] >= cost(side, id) - 1.0e-6:
			learn(side, id)


## Once a game day: how far is the world, and do computer countries want more
## research centres?
func day_passed(day: int) -> void:
	var sum := 0.0
	var n := 0
	for c in _politics.country_list():
		if not c.surrendered:
			sum += 1.0 + 7.0 * _economy.of(c.id).known.size() / maxf(1.0, open_techs)
			n += 1
	_average = sum / maxi(1, n)
	for c in _politics.country_list():
		if c.id == _army.player or c.surrendered or (day + c.id) % 20 != 0:
			continue
		var labs := 0
		for f in _economy.facilities:
			if f.owner == c.id and f.kind == "lab":
				labs += 1
		if labs < AI_CENTRES and (labs == 0 or not _politics.is_at_war(c.id)):
			_economy.build_somewhere(c.id, "lab", 0.0 if labs == 0 else AI_CENTRE_MONEY)


## Auto research for the player, on or off, and what it prefers. It starts at
## once, also while the game is paused. What the player put on the list himself
## always goes first.
func set_auto(side: int, on: bool, focus: String) -> void:
	var e := _economy.of(side)
	e.research_auto = on
	e.research_focus = focus
	if on:
		_keep_busy(side)


## Give every research centre without work something to do.
func _keep_busy(side: int) -> void:
	var free := centres(side) - active(side).size()
	if free > 0:
		_choose(side, free)


## Pick so many things to learn: from the oldest era with anything left (or one
## further), more often a weapon while the country is at war, and more often
## what the country prefers.
func _choose(side: int, how_many: int) -> void:
	var able: Array[String] = []
	var first := 99
	var queue := _economy.of(side).research_queue
	for id: String in techs:
		if not is_known(side, id) and not is_soon(id) and is_open(side, id) and id not in queue:
			able.append(id)
			first = mini(first, int(techs[id].era))
	var preferred := _preferred(side, first + 1)
	var war := _politics.is_at_war(side)
	for place in how_many:
		var best := ""
		var best_score := -INF
		for id in able:
			var score := _rng.randf() - (int(techs[id].era) - first) * 0.6
			if techs[id].gives.has("unit"):
				score += 0.5 if war else 0.15
			if preferred.has(id):
				score += 1.0
			if score > best_score:
				best_score = score
				best = id
		if best == "":
			return
		able.erase(best)
		add(side, best)


## The technologies up to an era that a country prefers, with everything they
## need: so whoever wants tanks first also learns about petrol engines.
func _preferred(side: int, up_to: int) -> Dictionary:
	var branches := {}
	for tab: String in FOCUS[_economy.of(side).research_focus][1]:
		for branch: Dictionary in data[tab]:
			branches[branch.id] = true
	var out := {}
	if branches.is_empty():
		return out
	for id: String in techs:
		if branches.has(techs[id].branch) and int(techs[id].era) <= up_to and not is_soon(id) and not is_known(side, id):
			out[id] = true
			for need in missing(side, id):
				out[need] = true
	return out


# ---------------------------------------------------------------- in words

## What a technology gives: "New unit: Tank brigade." and so on.
func gives_text(id: String) -> String:
	var parts := PackedStringArray()
	var gives: Dictionary = techs[id].gives
	for kind: String in gives.get("unit", []):
		parts.append("New unit: %s." % _army.types.kinds[kind].name)
	for kind: String in gives.get("building", []):
		parts.append("New building: %s." % _economy.kinds[kind].name)
	if gives.has("make"):
		# Buildings with the same bonus together: "+15%: arsenal, sawmill".
		var by_size := {}
		for kind: String in gives.make:
			var size: float = gives.make[kind]
			if not by_size.has(size):
				by_size[size] = PackedStringArray()
			by_size[size].append(String(_economy.kinds[kind].name).to_lower())
		for size: float in by_size:
			parts.append("Makes %d%% more: %s." % [roundi(size * 100.0), ", ".join(by_size[size])])
	if gives.has("growth"):
		parts.append("Population grows %.1f%% a year faster." % (float(gives.growth) * 100.0))
	if gives.has("killed"):
		parts.append("%d%% fewer of the wounded die." % roundi(float(gives.killed) * 100.0))
	if gives.has("research"):
		parts.append("Research is %d%% faster." % roundi(float(gives.research) * 100.0))
	if gives.has("build"):
		parts.append("Construction is %d%% faster." % roundi(float(gives.build) * 100.0))
	if gives.has("income"):
		parts.append("Taxes bring in %d%% more." % roundi(float(gives.income) * 100.0))
	if gives.has("approval"):
		parts.append("Approval +%d." % int(gives.approval))
	if gives.has("train"):
		parts.append("Units are trained %d%% faster." % roundi(float(gives.train) * 100.0))
	if gives.has("repair"):
		parts.append("Hurt units recover %d%% faster." % roundi(float(gives.repair) * 100.0))
	if gives.has("supply"):
		parts.append("Supplies travel %d%% faster, so they reach further." % roundi(float(gives.supply) * 100.0))
	if gives.has("sight"):
		parts.append("All units and towns see %d%% further." % roundi(float(gives.sight) * 100.0))
	for way: String in ["rail", "road"]:
		if gives.has(way):
			parts.append("You can build: %s." % String(_army.roads.kind(way == "rail", int(gives[way])).name).to_lower())
	return " ".join(parts)
