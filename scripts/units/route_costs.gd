## RouteCosts: everything a route search needs to know for one kind of unit of
## one country. Searches on other threads read it, so it is never changed once
## a search has it: Army makes a new one instead.
##
## All numbers are game hours per km, for each movement cell.
class_name RouteCosts
extends RefCounted

## Marching across open country; INF where the unit may not go (the sea, and
## other countries' land unless at war with them).
var open := PackedFloat32Array()
## Marching along a road, and riding a train.
var road := PackedFloat32Array()
var rail := PackedFloat32Array()
## Which way roads and railways leave each cell (see RoadNetwork.ways).
var ways := PackedInt32Array()


## The same costs, but with another table for open country.
func with_open(table: PackedFloat32Array) -> RouteCosts:
	var out := RouteCosts.new()
	out.open = table
	out.road = road
	out.rail = rail
	out.ways = ways
	return out
