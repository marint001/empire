## Country: one nation on the map. Read from data/countries.json.
##
## Countries are numbered 1 to 8 in the order of the data file. Number 0
## means "nobody" (the sea). The numbers are what the territory arrays
## store for each hex, because plain numbers are small and fast.
class_name Country
extends RefCounted

var id := 0
var name := ""
var colour := Color.WHITE
## "west" or "east": which equipment set the country uses.
var bloc := "west"
var island := false
## How its flag looks (see Flags).
var flag := {}
## The capital's name first, then the other towns.
var town_names: PackedStringArray = []

## Where the capital is, in km (moved onto land).
var capital_position := Vector2.ZERO
var capital_hex := -1
## Where the country's name is written on the map (middle of its land).
var label_position := Vector2.ZERO

## Number of land hexes the country owns now, and at the start of the game.
## The prototype's surrender rule uses these (step 5).
var land := 0
var start_land := 0

## The country's cities, the capital first. (A captured city stays in this
## list; its `owner` says who holds it now.)
var cities: Array[City] = []

## How ready its forces are, an Alerts.Level each; and, for a computer country
## that feels threatened, by whom (0: guard every border).
var alert := {"land": 0, "air": 0, "sea": 0}
var alert_facing := 0

# --- war (step 5)
## War weariness: rises as the country loses units, fades by 2% a day.
## A weary country accepts peace more readily.
var weariness := 0.0
## True once it has surrendered; it no longer exists on the map.
var surrendered := false
## The country that last took land from it (it receives the land on surrender).
var last_lost_to := 0


## Builds a country from one entry of data/countries.json.
static func from_data(entry: Dictionary, country_id: int) -> Country:
	var c := Country.new()
	c.id = country_id
	c.name = entry.name
	var rgb: Array = entry.colour
	c.colour = Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
	c.bloc = entry.get("bloc", "west")
	c.island = entry.get("island", false)
	c.flag = entry.get("flag", {})
	c.town_names = PackedStringArray(entry.towns)
	c.capital_position = Vector2(entry.capital[0], entry.capital[1])
	return c


## Share of its starting land the country still holds, 0 to 1.
func land_share() -> float:
	return float(land) / start_land if start_land > 0 else 0.0
