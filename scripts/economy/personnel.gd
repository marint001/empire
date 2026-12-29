## Personnel: the soldiers of every country, active and in reserve.
##
## - Active soldiers serve in the units (and train at the bases). They are
##   missing from the workforce.
## - The reserve is men who did their military service and went home to their
##   jobs. New units, and replacements for hurt units, are called up from it.
##   Without reserves no unit can be trained or filled up.
## - Military service (a slider in the Production window) says how many of the
##   people who can work are kept trained. The reserve grows towards that over
##   about half a year. It costs money, and long service is unpopular.
## - Of the men a unit loses in battle some are killed; the others are wounded
##   or scattered, and are back in the reserve about two months later.
##
## Economy owns this and runs it once a game hour per country. The numbers of
## each country are in its CountryEconomy; the rules in data/population.json.
class_name Personnel
extends RefCounted

## A message for the player. `tone`: "" plain, "good", "bad" or "warn".
signal message(text: String, tone: String)

## The player is told at most once in this many hours that nobody is left.
const COMPLAIN_EVERY := 24 * 20

var _economy: Economy
var _politics: PoliticalMap
var _army: Army
# Hours until the player may be told again.
var _quiet := 0


func setup(politics: PoliticalMap, army: Army, economy: Economy) -> void:
	_politics = politics
	_army = army
	_economy = economy
	for c in politics.country_list():
		var e := economy.of(c.id)
		e.service = rules().service_start
		e.population = economy.people.total(c.id)
		e.reserve = wanted_reserve(c.id)


## The rules, from data/population.json.
func rules() -> Dictionary:
	return _economy.people.data.reserve


## Men (and women) who can work, in persons.
func able(side: int) -> float:
	return _economy.of(side).population * 1.0e6 * Population.CAN_WORK


## How many reservists today's military service leads to.
func wanted_reserve(side: int) -> float:
	return able(side) * _economy.of(side).service


## A country starts with its reserve full (see Starts).
func fill_reserve(side: int) -> void:
	_economy.of(side).population = _economy.people.total(side)
	_economy.of(side).reserve = wanted_reserve(side)


## Active soldiers: in units and in training.
func active(side: int) -> float:
	return _economy.people.under_arms(side) * 1.0e6


## A game hour for a country (or a few: see Economy.ticks_a_day).
func hour_passed(side: int) -> void:
	var per_day := _economy.ticks_a_day(side)
	var e := _economy.of(side)
	if side != _army.player:
		# Computer countries train more men while they are at war.
		e.service = rules().service_war if _politics.is_at_war(side) else rules().service_start
	elif _quiet > 0:
		_quiet -= 1
	# The wounded recover.
	var back: float = e.wounded / (float(rules().wounded_days) * per_day)
	e.wounded -= back
	e.reserve += back
	# Each year's young men are trained; too many reservists grow old.
	var wanted := wanted_reserve(side)
	var pace: float = maxf(wanted, able(side) * 0.01) / (float(rules().days_to_fill) * per_day)
	e.reserve = move_toward(e.reserve, wanted, pace if e.reserve < wanted else pace * 0.3)


## Call up reservists. Returns how many came (fewer if the reserve is empty).
func call_up(side: int, men: float) -> float:
	if _army.cheats.has("free", side):
		return men
	var e := _economy.of(side)
	var come := minf(men, e.reserve)
	e.reserve -= come
	if come < men and side == _army.player and _quiet == 0:
		_quiet = COMPLAIN_EVERY
		message.emit("No reservists are left to fill up your units. Raise military service (B, Soldiers).", "bad")
	return come


## Soldiers go home and are reservists again.
func send_home(side: int, men: float) -> void:
	_economy.of(side).reserve += men


## A unit lost these men in battle.
func lost(side: int, men: float) -> void:
	var e := _economy.of(side)
	var killed: float = men * float(rules().killed_share) * (1.0 - _economy.research.bonus(side, "killed"))
	e.killed += killed
	e.wounded += men - killed
	_economy.people.bury(side, killed)


## What training the reserve costs a day, in $M.
func cost(side: int) -> float:
	return 0.0 if _army.cheats.has("free", side) else _economy.of(side).reserve / 1000.0 * float(rules().cost_per_1000)
