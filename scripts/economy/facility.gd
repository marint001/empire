## Facility: one building of the economy on the map, such as a farm, a coal
## mine or an arsenal. Plain data; Economy runs it, FacilityLayer draws it.
class_name Facility
extends RefCounted

## The kind, a key of "facilities" in data/economy.json ("farm", "coalmine"...).
var kind := ""
## The country that owns it now (it changes hands with its hex).
var owner := 0
var hex := -1
var position := Vector2.ZERO
## For example "Coal mine near Kharz".
var name := ""
## False while it is being built.
var done := true
## Days of building work done so far.
var progress := 0.0
## How hard it worked in the last hour, 0 to 1 (lower when short of inputs).
var rate := 0.0
## 0 to 100. War damage will lower it later; production scales with it.
var strength := 100.0
