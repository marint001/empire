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
## player can let the centres do that too (auto research), separately for the two
## halves of the tree: technology, and arms ("units" in the data file).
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
## The two halves of the tree in the data file, and their names.
const TABS := {"technology": "Technology", "units": "Arms"}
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
# Technology -> the half of the tree it is in (a key of TABS).
var _tab_of := {}
# Technology -> everything it needs and itself, for way_to().
var _chains := {}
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
	load_data()


func load_data() -> void:
	if not data.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Could not read %s: is it valid JSON?" % DATA_PATH)
		return
	data = parsed
	techs = data.techs
	var tab_of_branch := {}
	for tab: String in TABS:
		for branch: Dictionary in data[tab]:
			tab_of_branch[branch.id] = tab
	for id: String in techs:
		_tab_of[id] = tab_of_branch[techs[id].branch]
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
	if _army.cheats.has("unlocked", side):
		return true
	var id := needed_for(what, kind)
	return id == "" or is_known(side, id)


## The best kind of "rail" or "road" a country can build (1 at the start).
func tier(side: int, way: String) -> int:
	var best := 1
	for id: String in _economy.of(side).known:
		best = maxi(best, int(techs[id].gives.get(way, 1)))
	return best


## Everything a country's technologies, government and leader add up to for one of
## BONUSES (0 = nothing).
func bonus(side: int, what: String) -> float:
	var ruled := _economy.governments.bonus(side, what) if _economy.governments != null else 0.0
	return _economy.of(side).bonuses.get(what, 0.0) + ruled


## How much more a kind of building makes than in 1900 (1.0 = the same).
func makes_more(side: int, kind: String) -> float:
	return 1.0 + float(_economy.of(side).makes_more.get(kind, 0.0))


## A country has worked out a technology (or is given it).
func learn(side: int, id: String) -> void:
	var e := _economy.of(side)
	if e.known.has(id):
		return
	e.known[id] = true
	if _economy.hour > 0:
		e.learned_at[id] = _economy.hour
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
	if _economy.hour > 0 and techs[id].has("milestone") and _politics.country_list().all(func(c: Country) -> bool:
			return c.id == side or not is_known(c.id, id)):
		message.emit("%s first in the world with %s. %s" % ["You are the" if side == _army.player
				else "%s is the" % _politics.countries[side].name, String(techs[id].name).to_lower(), techs[id].milestone],
				"good" if side == _army.player else "warn")


# ---------------------------------------------------------------- compared with others

## The technologies that change the balance of power, oldest first.
func milestones() -> Array[String]:
	var out: Array[String] = []
	for id: String in techs:
		if techs[id].has("milestone"):
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool: return techs[a].year < techs[b].year)
	return out


## How many technologies there are in one half of the tree (a key of TABS), and
## how many of them a country knows.
func count_in(tab: String) -> int:
	return techs.keys().filter(func(id: String) -> bool: return _tab_of[id] == tab and not is_soon(id)).size()


## Is there nothing left that this country could learn?
func knows_all(side: int) -> bool:
	return known_in(side, "technology") >= count_in("technology") and known_in(side, "units") >= count_in("units")


func known_in(side: int, tab: String) -> int:
	return _economy.of(side).known.keys().filter(func(id: String) -> bool: return _tab_of[id] == tab).size()


## The countries that still exist, the most advanced in technology first.
func ranking() -> Array[int]:
	var known := {}
	var out: Array[int] = []
	for c in _politics.country_list():
		if not c.surrendered:
			known[c.id] = known_in(c.id, "technology")
			out.append(c.id)
	out.sort_custom(func(a: int, b: int) -> bool: return known[a] > known[b] if known[a] != known[b] else a < b)
	return out


## How far a country is on the way to a technology, 0 to 1: the work done on it
## and on everything it needs.
func way_to(side: int, id: String) -> float:
	if not _chains.has(id):
		var chain: Array[String] = []
		_add_missing({}, id, chain)
		chain.append(id)
		_chains[id] = chain
	var e := _economy.of(side)
	var done := 0.0
	var all := 0.0
	for each: String in _chains[id]:
		var work := float(data.eras[int(techs[each].era) - 1].cost) * float(techs[each].get("size", 1.0))
		all += work
		if e.known.has(each):
			done += work
		elif e.research_done.has(each):
			done += work * progress(side, each)
	return done / all


## The game hour in which a country learned something (-1: before the game, or
## in a game saved before this was kept).
func learned_hour(side: int, id: String) -> int:
	return _economy.of(side).learned_at.get(id, -1)


## The country that was the first with a technology (0: nobody has it, or it was
## known from the start).
func first_with(id: String) -> int:
	var first := 0
	for c in _politics.country_list():
		if not is_known(c.id, id):
			continue
		if learned_hour(c.id, id) < 0:
			return 0
		if first == 0 or learned_hour(c.id, id) < learned_hour(first, id):
			first = c.id
	return first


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
	for f in _economy.buildings_of(side):
		if f.done and f.kind == "lab":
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
	var by_itself: bool = side != _army.player or e.auto_research.values().has(true)
	if by_itself:
		_keep_busy(side)
	if e.research_queue.is_empty():
		if by_itself or knows_all(side):
			pass  # there is nothing left to learn, or no research centre
		elif _quiet > 0:
			_quiet -= 1
		elif centres(side) > 0:
			_quiet = REMIND_EVERY
			message.emit("Your research centres have nothing to do. Pick a technology under Research (R), or let them choose for themselves.", "warn")
		return
	var today := shares(side)
	var pace := speed(side) / _economy.ticks_a_day(side)
	for id: String in today:
		e.research_done[id] = float(e.research_done.get(id, 0.0)) + float(today[id]) * pace
		if e.research_done[id] >= cost(side, id) - 1.0e-6:
			learn(side, id)


## Once a game day: does a computer country want more research centres?
func day_passed(side: int, day: int) -> void:
	if side == _army.player or _politics.countries[side].surrendered or (day + side) % 20 != 0:
		return
	var labs := 0
	for f in _economy.buildings_of(side):
		if f.kind == "lab":
			labs += 1
	if labs < AI_CENTRES and (labs == 0 or not _politics.is_at_war(side)):
		_economy.build_somewhere(side, "lab", 0.0 if labs == 0 else AI_CENTRE_MONEY)


## How far is the average country? (What is ahead of it costs more.)
func look_at_world() -> void:
	var sum := 0.0
	var n := 0
	for c in _politics.country_list():
		if not c.surrendered:
			sum += 1.0 + 7.0 * _economy.of(c.id).known.size() / maxf(1.0, open_techs)
			n += 1
	_average = sum / maxi(1, n)


## Auto research for the player on or off, for one half of the tree (a key of
## TABS). It starts at once, also while the game is paused. What the player put
## on the list himself always goes first.
func set_auto(side: int, tab: String, on: bool) -> void:
	_economy.of(side).auto_research[tab] = on
	if on:
		_keep_busy(side)


## Give every research centre without work something to do.
func _keep_busy(side: int) -> void:
	for i in centres(side) - active(side).size():
		var found := false
		for tab in _tabs_for(side):
			if _choose(side, tab):
				found = true
				break
		if not found:
			return


## Which half of the tree the next free centre works on: the half with the
## fewest centres first, so that with both on neither is forgotten. Computer
## countries pick from everything ("").
func _tabs_for(side: int) -> Array[String]:
	if side != _army.player:
		return [""]
	var auto: Dictionary = _economy.of(side).auto_research
	var out: Array[String] = []
	var working := {}
	for id in active(side):
		working[_tab_of[id]] = working.get(_tab_of[id], 0) + 1
	for tab: String in TABS:
		if auto[tab]:
			if not out.is_empty() and working.get(tab, 0) < working.get(out[0], 0):
				out.push_front(tab)
			else:
				out.append(tab)
	return out


## Pick one thing to learn in a half of the tree ("" for all of it): from the
## oldest era with anything left (or one further), and more often a weapon while
## the country is at war. False if there is nothing to pick.
func _choose(side: int, tab: String) -> bool:
	var able: Array[String] = []
	var first := 99
	var queue := _economy.of(side).research_queue
	var useful := _wanted_in(side, tab) if tab != "" else techs
	for id: String in useful:
		if not is_known(side, id) and not is_soon(id) and is_open(side, id) and id not in queue:
			able.append(id)
			first = mini(first, int(techs[id].era))
	var war := _politics.is_at_war(side)
	var best := ""
	var best_score := -INF
	for id in able:
		var score := _rng.randf() - (int(techs[id].era) - first) * 0.6
		if techs[id].gives.has("unit"):
			score += 0.5 if war else 0.15
		if score > best_score:
			best_score = score
			best = id
	return best != "" and add(side, best) == ""


## What is left to learn in a half of the tree, in its oldest era with anything
## left and the next one, with everything that needs from the other half: whoever
## wants tanks must also learn about petrol engines.
func _wanted_in(side: int, tab: String) -> Dictionary:
	var left: Array[String] = []
	var first := 99
	for id: String in techs:
		if _tab_of[id] == tab and not is_soon(id) and not is_known(side, id):
			left.append(id)
			first = mini(first, int(techs[id].era))
	var out := {}
	for id in left:
		if int(techs[id].era) <= first + 1:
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
