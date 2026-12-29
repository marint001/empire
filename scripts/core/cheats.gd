## Cheats: the rules of sandbox mode that are switched on, and the numbers that
## are held at a value. Plain data, saved with the game. Army owns it, so that
## every part of the game can ask: `army.cheats.has("quick", side)`.
##
## Everything here is for one country or for several, not only the player's.
## The window is SandboxPanel; what it does at once (put units on the map, give
## money...) is in Sandbox.
class_name Cheats
extends RefCounted

## The rules: id, name, what it does. "see_all" is only about the player.
const RULES := [
	["quick", "Build and train at once", "Buildings, units, new weapons, railways and roads are finished within an hour."],
	["free", "Everything is free", "Building, training, new weapons and upkeep cost no money, goods or men."],
	["unlocked", "No research needed", "Every unit and building can be made, also those of later years."],
	["supplied", "Always supplied", "Units never run out of ammunition or fuel."],
	["unhurt", "Units cannot be hurt", "Fire, shells and bombs do nothing to its units."],
	["still", "Stands still", "Its generals, its air force and its government do nothing by themselves. It starts no wars."],
]

## True once sandbox mode was ever switched on: the game is marked in its saves.
var sandbox := false
## The player sees every unit in the world, and there is no fog.
var see_all := false
## Rule -> { country id: true }.
var rules := {}
## Country id -> { what: value }: "approval" (0 to 100), "unemployment" (0 to 1),
## "gdp" ($M a day) and "gdp_times" (1 = as it is).
var held := {}


func has(rule: String, side: int) -> bool:
	return rules.has(rule) and rules[rule].has(side)


func set_rule(rule: String, side: int, on: bool) -> void:
	if not rules.has(rule):
		rules[rule] = {}
	if on:
		rules[rule][side] = true
	else:
		rules[rule].erase(side)


## A number that is held for a country, or `otherwise` if it is not.
func hold_or(side: int, what: String, otherwise: float) -> float:
	return held[side].get(what, otherwise) if held.has(side) else otherwise


func is_held(side: int, what: String) -> bool:
	return held.has(side) and held[side].has(what)


func hold(side: int, what: String, value: float) -> void:
	if not held.has(side):
		held[side] = {}
	held[side][what] = value


func release(side: int, what: String) -> void:
	if held.has(side):
		held[side].erase(what)


## For WarField: one number per country, 1 if its units cannot be hurt.
func unhurt(countries: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(countries)
	for side: int in rules.get("unhurt", {}):
		if side < countries:
			out[side] = 1
	return out
