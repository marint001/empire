## Governments: how each country is ruled, by whom, and how firmly the state holds.
##
## - Each country has one of five governments (Country.government). It adds to
##   research, building, taxes and so on (see bonus()), and decides whether a
##   war of attack by a computer country needs the vote of its parliament. (The
##   player is not asked for one: the owner of the game found that no fun.)
## - The leader (Country.leader) has one or two traits that add to the same
##   numbers. Leaders leave by election, death or coup.
## - Stability (0 to 100) is not the same as approval: approval says whether people
##   are content, stability whether the state holds. When it is low there are
##   strikes, then coups and revolutions.
## - Elections go by approval. Losing one does not end the game: a new leader
##   takes over, and what was promised counts for approval.
## - A government can be changed by a reform, which is slow and shakes the
##   state, or by a revolution, which is neither asked for nor slow.
##
## Computer countries follow the same rules. The numbers, and who ruled where at
## which date, are in data/governments.json.
class_name Governments
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)
## A country has another government or leader.
signal changed(side: int)

const DATA_PATH := "res://data/governments.json"
const SHORT := {"a": "absolute", "c": "constitutional", "d": "democracy", "o": "one_party", "m": "dictatorship"}
## The governments of free people like each other, and the others each other.
const FREE := ["constitutional", "democracy"]

var data := {}

var _politics: PoliticalMap
var _army: Army
var _diplomacy: Diplomacy
var _economy: Economy
var _rng := RandomNumberGenerator.new()
var _day := 0
# Country id -> what government, leader and strikes add up to (see bonus()).
var _bonuses := {}


func setup(parts: Dictionary) -> void:
	_politics = parts.politics
	_army = parts.army
	_diplomacy = parts.diplomacy
	_economy = parts.economy
	_economy.governments = self
	_rng.randomize()
	load_data()
	begin(this_year())


func load_data() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))


## The year in which this map's countries begin.
static func this_year() -> float:
	return Starts.year_of(Starts.find(Nations.date)) if MapPlan.is_earth() else 1900.0


## Every country as it was ruled in this year (with a fraction: 1914.6).
func begin(year: float) -> void:
	for c in _politics.country_list():
		_begin(c, year)
	for c in _politics.country_list():
		c.stability = stability_target(c.id)


## A country that is born, or back, in this year.
func begin_country(c: Country, year: float) -> void:
	_begin(c, year)
	c.stability = 55.0


func _begin(c: Country, year: float) -> void:
	c.government = government_at(c, year)
	c.leader = _leader_at(c, year)
	c.reform = {}
	c.promise = {}
	c.strike_until = 0
	c.asked_parliament = 0
	var every := int(kind(c.id).elections)
	c.next_election = _day + _rng.randi_range(every / 4, every) if every > 0 else 0
	_add_up(c)


## The government a country had in a year.
func government_at(c: Country, year: float) -> String:
	var text: String = data.history.get(str(c.code), "") if c.code > 0 else ""
	if text == "":
		for part: String in data.continent:
			if c.name.begins_with(part):
				text = data.continent[part]
	if text == "":
		text = "c"
	var out := ""
	for step in text.split(", "):
		var words := step.split(" ")
		if words.size() == 1 or words[0].to_float() <= year:
			out = SHORT[words[-1]]
	return out


func _leader_at(c: Country, year: float) -> Dictionary:
	var out := known_leader(c, year)
	return out if not out.is_empty() else new_leader(c)


## Who really ruled a country in a year, if that is in the data ({} if not).
func known_leader(c: Country, year: float) -> Dictionary:
	var out := {}
	for entry: Array in data.leaders.get(str(c.code), []) if c.code > 0 else []:
		if float(entry[0]) <= year:
			out = {} if entry[1] == "" else {"name": entry[1], "age": year - float(entry[2]), "traits": Array(entry[3]), "since": _day}
	return out


# ---------------------------------------------------------------- what others ask

## The entry of data/governments.json for a country's government.
func kind(side: int) -> Dictionary:
	return data.governments[_politics.countries[side].government]


## What government, leader and strikes add for one of the things that technologies
## add to as well (see Research.bonus), or "upkeep", "weary" or "stability".
func bonus(side: int, what: String) -> float:
	return _bonuses[side].get(what, 0.0) if _bonuses.has(side) else 0.0


## How much more (or less) a country thinks of attacking others.
func love_of_war(side: int) -> float:
	var out := float(kind(side).war)
	for trait_id: String in _politics.countries[side].leader.traits:
		out += float(data.traits[trait_id].war)
	return out


## Do two countries have governments of the same sort? (points for relations)
func likeness(a: int, b: int) -> float:
	if data.is_empty() or _politics.countries[a].government == "" or _politics.countries[b].government == "":
		return 0.0
	var same := (_politics.countries[a].government in FREE) == (_politics.countries[b].government in FREE)
	return float(data.alike if same else data.unlike)


## Must a parliament agree before this country attacks another?
func has_parliament(side: int) -> bool:
	return kind(side).parliament and not _army.cheats.has("free", side)


## The share of parliament that would vote for attacking a country.
func vote(side: int, target: int) -> float:
	var c := _politics.countries[side]
	var share := 0.3 - _diplomacy.relations(side, target) * 0.004
	share += (_economy.of(side).approval - 50.0) * 0.004
	share += love_of_war(side) * 0.3
	share -= c.weariness * 0.02 + _diplomacy.enemies_of(side).size() * 0.1
	var stronger := _diplomacy.power(side) / maxf(_diplomacy.power(target), 1.0)
	share += clampf(stronger - 1.0, -1.0, 1.0) * 0.12
	return clampf(share, 0.02, 0.98)


## Ask parliament for a war. Returns "" (go ahead) or why not.
func ask_for_war(side: int, target: int) -> String:
	if not has_parliament(side) or _politics.at_war(side, target):
		return ""
	var c := _politics.countries[side]
	if _day < c.asked_parliament:
		return "Parliament has just refused a war. Ask again in %d days." % (c.asked_parliament - _day)
	var share := vote(side, target)
	if share >= 0.5:
		return ""
	c.asked_parliament = _day + int(data.refused_days)
	return "Parliament refuses a war against %s: only %d%% are for it." % [_politics.countries[target].name, roundi(share * 100.0)]


## What pushes stability up or down: Array of [reason, points].
func stability_factors(side: int) -> Array:
	var c := _politics.countries[side]
	var e := _economy.of(side)
	var rules: Dictionary = data.stability
	var traits := 0.0
	for trait_id: String in c.leader.traits:
		traits += float(data.traits[trait_id].bonuses.get("stability", 0.0))
	var out := [
		[kind(side).name, float(kind(side).bonuses.get("stability", 0.0))],
		["The leader", traits],
		["Approval of %d%%" % roundi(e.approval), (e.approval - 55.0) * float(rules.approval_counts)],
		["Law enforcement", (float(e.spending.get("police", 0.0)) * 100.0 - _economy.usual_rate("police")) * float(rules.police)],
		["War weariness", -c.weariness * float(rules.weariness)],
		["Lost land", -maxf(0.0, 1.0 - c.land_share()) * float(rules.lost_land)],
	]
	if not c.reform.is_empty():
		out.append(["The reform", -float(rules.reform)])
	return out


## Where stability is heading.
func stability_target(side: int) -> float:
	var out := float(data.stability.base)
	for factor: Array in stability_factors(side):
		out += factor[1]
	return clampf(out, 0.0, 100.0)


## The chance of winning an election held now, 0 to 1.
func chance_to_win(side: int) -> float:
	var c := _politics.countries[side]
	var out := 0.5 + (_economy.of(side).approval - 50.0) / 40.0 - c.weariness * 0.02
	if _politics.is_at_war(side) and c.weariness < 3.0:
		out += 0.08  # people stand together
	return clampf(out, 0.03, 0.97)


## What a promise of the last election does for approval now.
func promise_points(side: int) -> float:
	var promise: Dictionary = _politics.countries[side].promise
	return 0.0 if promise.is_empty() or promise.result == 0 else float(data.promise_kept if promise.result > 0 else data.promise_broken)


func promise_text(promise: Dictionary) -> String:
	var text: String = data.promises[promise.id]
	return text % promise.goal if "%" in text else text


## Is the promise true today?
func is_kept(side: int, promise: Dictionary) -> bool:
	var e := _economy.of(side)
	match promise.id:
		"taxes":
			return e.taxes.inc * 100.0 <= promise.goal + 0.01
		"welfare":
			return e.spending.welfare * 100.0 >= promise.goal - 0.01
		"schools":
			return e.spending.edu * 100.0 >= promise.goal - 0.01
		"army":
			return _soldiers(side) >= promise.goal
	return not _politics.is_at_war(side)


func _soldiers(side: int) -> int:
	return _army.of_side(side).filter(func(u: Unit) -> bool: return u.alive and u.mobile).size()


# ---------------------------------------------------------------- what the player can do

## Which governments a country could become by a reform.
func reforms(side: int) -> Array:
	return kind(side).reforms


func reform_days(side: int) -> int:
	return int(data.reform_days) / (2 if "reformer" in _politics.countries[side].leader.traits else 1)


## Begin a reform. Returns "" or why not.
func start_reform(side: int, to: String) -> String:
	var c := _politics.countries[side]
	if not c.reform.is_empty():
		return "A reform is going on already."
	if to not in reforms(side):
		return "That needs a revolution."
	if c.stability < float(data.reform_least):
		return "The state is too shaky for a reform: stability %d, at least %d is needed." % [roundi(c.stability), int(data.reform_least)]
	c.reform = {"to": to, "days": reform_days(side)}
	c.stability -= float(data.reform_costs)
	_tell(side, "The reform has begun. In %d days your country has another government: %s. Until then the state is shakier." % [
			c.reform.days, String(data.governments[to].name).to_lower()], "warn")
	changed.emit(side)
	return ""


## Give a reform up (what it cost is lost).
func stop_reform(side: int) -> void:
	_politics.countries[side].reform = {}
	changed.emit(side)


## Hold the election now instead of waiting for its day. Returns "" or why not.
func early_election(side: int) -> String:
	var c := _politics.countries[side]
	if int(kind(side).elections) == 0:
		return "Nobody votes in a country like this."
	if _day - int(c.leader.since) < 180 and _day > 180:
		return "The last change was less than half a year ago."
	_election(c)
	return ""


func days_to_election(side: int) -> int:
	return maxi(0, _politics.countries[side].next_election - _day)


func days_to_promise(side: int) -> int:
	return maxi(0, int(_politics.countries[side].promise.get("by", 0)) - _day)


## The sandbox: another government at once.
func set_government(side: int, to: String) -> void:
	_set_government(_politics.countries[side], to)


## The sandbox: somebody else leads.
func replace_leader(side: int) -> void:
	_set_leader(_politics.countries[side], new_leader(_politics.countries[side]))


# ---------------------------------------------------------------- time

## Once a game day (called by Diplomacy).
func day_passed() -> void:
	if _politics == null:
		return  # a test of diplomacy alone
	_day += 1
	for c in _politics.country_list():
		if c.surrendered:
			continue
		c.leader.age += 1.0 / 365.0
		c.stability += (stability_target(c.id) - c.stability) * float(data.stability.drift)
		c.stability = _army.cheats.hold_or(c.id, "stability", c.stability)
		if not c.reform.is_empty():
			c.reform.days -= 1
			if c.reform.days <= 0:
				_finish_reform(c)
		if c.strike_until > 0 and _day >= c.strike_until:
			c.strike_until = 0
			_add_up(c)
			_tell(c.id, "The strikes are over.", "good")
		if not c.promise.is_empty() and _day >= int(c.promise.by):
			_look_at_promise(c)
		if c.next_election > 0 and _day >= c.next_election:
			_election(c)
		if (_day + c.id) % 30 == 0 and not _army.cheats.has("still", c.id):
			_month(c)


func _month(c: Country) -> void:
	# Few people die young.
	var age: float = c.leader.age
	var a_year := 0.003 if age < 50.0 else 0.003 * pow(1.115, age - 50.0)
	if _rng.randf() < a_year / 12.0:
		_death(c)
		return
	var often := float(_diplomacy.chances.coups)
	# (More often also means: sooner.)
	var weak := float(data.stability.coup) * (0.7 + 0.3 * often)
	var approval := _economy.of(c.id).approval
	if c.stability < weak and often > 0.0:
		var chance := (weak - c.stability) / weak * 0.25 * often
		if approval < 30.0 and _rng.randf() < chance * 1.5:
			_revolution(c)
			return
		if _rng.randf() < chance * float(kind(c.id).coups):
			_coup(c)
			return
	often = float(_diplomacy.chances.strikes)
	if c.stability < float(data.stability.strikes) * (0.7 + 0.3 * often) and c.strike_until == 0 and _rng.randf() < 0.4 * often:
		c.strike_until = _day + int(data.strike_days)
		_add_up(c)
		_tell(c.id, "Strikes! For %d days less is built and fewer taxes come in. Raise approval or stability to end them for good." % int(data.strike_days), "bad")
	# Computer countries: a crown that feels the ground shake gives in.
	if c.id != _army.player and c.reform.is_empty() and approval < 42.0 and not (c.government in FREE) and _rng.randf() < 0.08:
		start_reform(c.id, reforms(c.id)[0])


func _finish_reform(c: Country) -> void:
	var to: String = c.reform.to
	c.reform = {}
	_set_government(c, to)
	_economy.of(c.id).approval += 6.0 if to in FREE else -8.0
	_news(c, "has reformed itself: %s" % String(kind(c.id).name).to_lower(), "good")


func _set_government(c: Country, to: String) -> void:
	c.government = to
	var every := int(kind(c.id).elections)
	c.next_election = _day + every if every > 0 else 0
	c.promise = {}
	c.reform = {}
	_add_up(c)
	changed.emit(c.id)


func _set_leader(c: Country, leader: Dictionary) -> void:
	c.leader = leader
	_add_up(c)
	changed.emit(c.id)


func _election(c: Country) -> void:
	c.next_election = _day + int(kind(c.id).elections)
	if _rng.randf() < chance_to_win(c.id):
		c.stability = minf(100.0, c.stability + 4.0)
		c.promise = {}
		_tell(c.id, "%s has won the election and goes on." % c.leader.name, "good")
		changed.emit(c.id)
		return
	var before: String = c.leader.name
	_set_leader(c, new_leader(c))
	c.promise = _new_promise(c)
	_economy.of(c.id).approval = minf(100.0, _economy.of(c.id).approval + 6.0)
	_tell(c.id, "%s has lost the election. You go on with %s (%s), who promised: %s. You have a year." % [before, c.leader.name,
			traits_text(c.leader).to_lower(), promise_text(c.promise)], "warn")


## Something that is not so yet, and could be.
func _new_promise(c: Country) -> Dictionary:
	var e := _economy.of(c.id)
	var able: Array = [["taxes", maxf(2.0, roundf(e.taxes.inc * 100.0 * 0.85))],
			["welfare", snappedf(e.spending.welfare * 100.0 * 1.25 + 0.1, 0.1)], ["schools", snappedf(e.spending.edu * 100.0 * 1.2 + 0.1, 0.1)]]
	if _politics.is_at_war(c.id):
		able = [["peace", 0]]
	elif love_of_war(c.id) > 0.0:
		able.append(["army", ceili(_soldiers(c.id) * 1.15) + 1])
	var one: Array = able[_rng.randi_range(0, able.size() - 1)]
	return {"id": one[0], "goal": one[1], "by": _day + int(data.promise_days), "result": 0}


func _look_at_promise(c: Country) -> void:
	c.promise.by = _day + 30  # and again next month
	var result := 1 if is_kept(c.id, c.promise) else -1
	# (Peace that was made counts, also when somebody attacks later.)
	if c.id != _army.player:
		result = 1 if _rng.randf() < 0.5 else -1
		c.promise.by = _day + 100000
	if c.promise.result == result:
		return
	c.promise.result = result
	_tell(c.id, "The election promise is %s: %s." % ["kept" if result > 0 else "broken", promise_text(c.promise)], "good" if result > 0 else "bad")


func _death(c: Country) -> void:
	var before: String = c.leader.name
	var how: String = kind(c.id).succession
	_set_leader(c, new_leader(c, how == "heir"))
	c.stability = maxf(0.0, c.stability - {"heir": 5.0, "deputy": 3.0, "party": 8.0, "struggle": 20.0}[how])
	_news(c, "mourns %s. %s follows%s" % [before, c.leader.name, " after a struggle for power" if how == "struggle" else ""], "warn")


func _coup(c: Country) -> void:
	var before: String = c.leader.name
	_set_government(c, "dictatorship")
	var leader := new_leader(c)
	if "general" not in leader.traits:
		leader.traits[0] = "general"
	_set_leader(c, leader)
	c.stability = 45.0
	_economy.of(c.id).approval = clampf(_economy.of(c.id).approval, 35.0, 100.0)
	_news(c, "has seen a coup: the army has thrown out %s, and %s rules now" % [before, c.leader.name], "bad")


func _revolution(c: Country) -> void:
	var before: String = c.leader.name
	var to: String = {"absolute": "one_party", "constitutional": "one_party", "democracy": "dictatorship",
			"one_party": "democracy", "dictatorship": "democracy"}[c.government]
	if to == "one_party" and _rng.randf() < 0.5:
		to = "democracy"
	_set_government(c, to)
	_set_leader(c, new_leader(c))
	var e := _economy.of(c.id)
	e.approval = 58.0
	e.treasury = minf(e.treasury, e.treasury * 0.7)
	c.stability = 42.0
	c.weariness = 0.0
	_news(c, "has had a revolution: %s is gone, %s leads now (%s)" % [before, c.leader.name, String(kind(c.id).name).to_lower()], "bad")


# ---------------------------------------------------------------- leaders

## Somebody new, made up: a name that fits the country, an age and one or two traits.
func new_leader(c: Country, young := false) -> Dictionary:
	var traits: Array = data.traits.keys()
	var mine: Array = [traits[_rng.randi_range(0, traits.size() - 1)]]
	var other: String = traits[_rng.randi_range(0, traits.size() - 1)]
	var pair := [mine[0], other]
	if other != mine[0] and _rng.randf() < 0.6 and not (("warmonger" in pair and "peacemaker" in pair) or ("iron_fist" in pair and "charming" in pair)):
		mine.append(other)
	return {"name": _new_name(c), "age": _rng.randf_range(24.0, 42.0) if young else _rng.randf_range(42.0, 66.0), "traits": mine, "since": _day}


func _new_name(c: Country) -> String:
	for list: Dictionary in data.names:
		if c.code >= int(list.from) and c.code <= int(list.to) and (c.code > 0 or int(list.from) == 0):
			var firsts := String(list.first).split(" ")
			var lasts := String(list.last).split(" ")
			var name := firsts[_rng.randi_range(0, firsts.size() - 1)]
			var family := lasts[_rng.randi_range(0, lasts.size() - 1)]
			return "%s %s" % ([family, name] if list.get("last_first", false) else [name, family])
	return "The leader"


## "General, Reformer".
func traits_text(leader: Dictionary) -> String:
	return ", ".join(leader.traits.map(func(id: String) -> String: return data.traits[id].name))


# ---------------------------------------------------------------- small things

# Adds up what bonus() answers.
func _add_up(c: Country) -> void:
	var out := {}
	var sources: Array = [kind(c.id).bonuses]
	for trait_id: String in c.leader.traits:
		sources.append(data.traits[trait_id].bonuses)
	if c.strike_until > 0:
		sources.append(data.strike)
	for source: Dictionary in sources:
		for what: String in source:
			out[what] = out.get(what, 0.0) + float(source[what])
	_bonuses[c.id] = out


## Work out again what follows from the rest (after loading a game, or when the
## sandbox changed something).
func refresh() -> void:
	if _politics == null:
		return
	for c in _politics.country_list():
		if c.government == "" or c.leader.is_empty():  # a game saved before there were governments
			c.government = government_at(c, 1900.0)
			c.leader = new_leader(c)
			c.stability = 55.0
		_add_up(c)


## Only for the player's own country.
func _tell(side: int, text: String, tone: String) -> void:
	if side == _army.player:
		message.emit(text, tone)


## About any country: for the player's own and its neighbours, and great powers.
func _news(c: Country, what: String, tone: String) -> void:
	if c.id == _army.player:
		message.emit("Your country %s." % what, tone)
	elif c.id in _politics.neighbours[_army.player] or _economy.of(c.id).gdp > _economy.of(_army.player).gdp * 0.7:
		message.emit("%s %s." % [c.name, what], "")
