## RouteCosts: everything a route search needs to know for one kind of unit of
## one country. Searches on other threads read it, so it is never changed once
## a search has it: Army makes a new one instead.
##
## All numbers are game hours per km, for each movement cell. The big tables are
## the same for every country (Godot hands arrays over without copying): only
## `allowed` and `ports` are a country's own.
class_name RouteCosts
extends RefCounted

## Marching across open country; INF where nobody can go (the sea).
var open := PackedFloat32Array()
## Marching along a road, and riding a train.
var road := PackedFloat32Array()
var rail := PackedFloat32Array()
## Which way roads and railways leave each cell (see RoadNetwork.ways).
var ways := PackedInt32Array()
## Which country holds each cell, and for every country whether the unit may go
## there (1 or 0). Empty: it may go everywhere.
var holder := PackedByteArray()
var allowed := PackedByteArray()
## Cells it can enter in any case (its own ports, which may be mostly sea), from
## the lowest number to the highest, and the hours per km there.
var ports := PackedInt32Array()
var port_pace := 0.0


## The same costs, but with another table for open country, for everybody.
func with_open(table: PackedFloat32Array) -> RouteCosts:
	var out := RouteCosts.new()
	out.open = table
	out.road = road
	out.rail = rail
	out.ways = ways
	return out


## The same costs, but only for land of the countries in `may_enter`.
func for_country(who_holds: PackedByteArray, may_enter: PackedByteArray, own_ports: PackedInt32Array, pace: float) -> RouteCosts:
	var out := with_open(open)
	out.holder = who_holds
	out.allowed = may_enter
	out.ports = own_ports
	out.ports.sort()
	out.port_pace = pace
	return out


## For the searches in C++ (native/src/open_costs.h).
func limits() -> Array:
	return [holder, allowed, ports, port_pace] if not holder.is_empty() else []


## Hours per km across a cell (INF: closed).
func at(cell: int) -> float:
	if holder.is_empty() or (allowed[holder[cell]] == 1 and open[cell] != INF):
		return open[cell]
	return port_pace if ports.has(cell) else INF


## at() for every cell.
func table() -> PackedFloat32Array:
	if holder.is_empty():
		return open
	var out := open.duplicate()
	for c in out.size():
		if allowed[holder[c]] == 0:
			out[c] = INF
	for c in ports:
		if out[c] == INF:
			out[c] = port_pace
	return out
