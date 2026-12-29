## A whole game without its pictures, for tests: every part of the simulation,
## set up as Main does it.
extends RefCounted

const DAY := 288.0

var parts := {}


func _init(world: WorldMap) -> void:
	parts = {"world": world, "politics": PoliticalMap.new(), "army": Army.new(), "combat": Combat.new(),
			"diplomacy": Diplomacy.new(), "army_ai": ArmyAI.new(), "economy": Economy.new(),
			"supply": Supply.new(), "works": RoadWorks.new()}
	parts.politics.setup(world)
	parts.army.setup(world, parts.politics)
	parts.army.player = 1
	parts.combat.setup(world, parts.politics, parts.army)
	parts.diplomacy.setup(parts.politics, parts.army, parts.combat)
	parts.army_ai.setup(parts.politics, parts.army, parts.combat)
	parts.economy.setup(world, parts.politics, parts.army)
	parts.army_ai.alerts.theaters.name_after_villages(parts.economy.people.places)
	parts.works.setup(parts.politics, parts.army, parts.economy)
	parts.supply.setup(parts.politics, parts.army, parts.economy)
	parts.combat.supply = parts.supply
	parts.combat.economy = parts.economy
	parts.army.air.setup(parts.politics, parts.army, parts.combat, parts.economy)
	parts.diplomacy.affairs.setup(parts)
	parts.diplomacy.governments.setup(parts)
	parts.diplomacy.alliances.setup(parts)
	parts.diplomacy.new_countries.setup(parts)


## Play on. The work on other threads is waited for, so that two equal
## games stay equal.
func play(days: float) -> void:
	for i in roundi(days * DAY / 0.05):
		parts.army.pathfinder.wait_all()
		parts.supply.finish()
		parts.combat.finish()
		parts.army.collect_routes()
		for part: String in ["army", "combat", "army_ai", "diplomacy", "economy", "supply", "works"]:
			parts[part].step(0.05)


## Let the work on other threads end, before the game is thrown away.
func finish() -> void:
	for u: Unit in parts.army.ships():  # (a ship and its deck hold on to each other)
		if u.deck != null:
			u.deck.ship = null
			u.deck = null
	parts.army.take_new_ports(true)
	parts.army.pathfinder.wait_all()
	parts.supply.finish()
	parts.combat.finish()
