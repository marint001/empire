## CountryEconomy: one country's money, goods and people (the prototype's E[s]).
## Plain data; Economy fills it in every game hour.
class_name CountryEconomy
extends RefCounted

## Money in the bank, $M. It can go below zero (debt, with interest).
var treasury := 0.0
## Tax rates and spending, as fractions (0.08 = 8%), keyed by id from data/economy.json.
var taxes := {}
var spending := {}
## When true, surpluses are sold and shortages bought on the world market each hour.
var auto_trade := true
## 0 to 100: how happy the people are with the government.
var approval := 62.0

## Goods in store, by commodity id.
var stock := {}
## Made and used in the last hour, per day, by commodity id.
var produced := {}
var used := {}
## Goods the army took from the stores since the last hour (ammunition, fuel).
var army_drew := {}
## How much of the people's and the army's demand could not be met, 0 to 1.
var shortage := {}

## Millions of people.
var population := 0.0
## Millions of people who can work, soldiers left out; and the soldiers.
var workforce := 0.0
var under_arms := 0.0
## Military service: the share of the people who can work that is kept trained
## as a reserve; and how many reservists there are, wounded who will be back in
## the reserve, and soldiers killed since the start (see Personnel).
var service := 0.0
var reserve := 0.0
var wounded := 0.0
var killed := 0.0
## Millions of jobs in the country's buildings, the workers there are for
## them, and how much of the jobs is filled (1 = all).
var industry_jobs := 0.0
var industry_workers := 0.0
var staffing := 1.0
## Schooling of the workers, 0 to 100. More means more is made.
var skill := 40.0
## Fraction of the workforce without a job.
var unemployment := 0.0
## Value of everything made per day, $M.
var gdp := 0.0
## Per day, $M, by source: taxes (by tax id).
var revenue := {}
## Per day, $M, by item: "facilities", "military", "interest", and each spending id.
var costs := {}
var revenue_total := 0.0
## Budget balance per day, $M.
var net := 0.0
## Private world trade yesterday, $M: exports minus imports (it does not
## go to the treasury; imports pay the tariff).
var trade := 0.0
## The share of its trade that can pass: less when an enemy holds the waters off its ports.
var trade_open := 1.0
var imports := 0.0
var trade_today := 0.0
var imports_today := 0.0
## Research (see Research): what the country knows (technology id -> true), what
## it wants to learn in order, the $M already spent on each, what its knowledge
## adds up to, how much more each kind of building makes (0.1 = 10%), and
## for which half of the tree the centres choose for themselves when they have
## nothing to do (only for the player: computer countries always do).
var known := {}
## Technology -> the game hour in which it was learned (Economy.hour); what was
## known from the start is not in it.
var learned_at := {}
var research_queue: Array[String] = []
var research_done := {}
var bonuses := {}
var makes_more := {}
var auto_research := {"technology": false, "units": false}
## Game days since the start (the AI builds on some days).
var day := 0


func shortage_of(commodity: String) -> float:
	return shortage.get(commodity, 0.0)


## Money as text, like the prototype: "$350M", "$1.25B", "−$12M".
static func money(value: float) -> String:
	var a := absf(value)
	var minus := "−" if value < 0.0 else ""
	if a >= 1000.0:
		return "%s$%.2fB" % [minus, a / 1000.0]
	return "%s$%sM" % [minus, ("%.1f" % a) if a < 10.0 else str(roundi(a))]
