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
## For a building that trains units (see Production): the kinds of units in its
## queue, the first one in training. `paid`: its money, goods and men are there
## and it is training; `training`: days of training done.
var queue: Array[String] = []
var paid := false
var training := 0.0
## For each unit in the queue: when it is finished, is the same kind ordered
## again? And did the player want it at this building only? (Else it may move to
## another one that has nothing to do.)
var repeats: Array[bool] = []
var only_here: Array[bool] = []
## The player has been told what the queue is waiting for.
var told_waiting := false
## 0 to 100. Bombs lower it (see AirForce); what it makes scales with it.
var strength := 100.0


## Put a unit at the end of the queue.
func add_order(what: String, again := false, here := false) -> void:
	queue.append(what)
	repeats.append(again)
	only_here.append(here)


## Take a unit out of the queue.
func remove_order(index: int) -> void:
	queue.remove_at(index)
	repeats.remove_at(index)
	only_here.remove_at(index)


func clear_orders() -> void:
	queue.clear()
	repeats.clear()
	only_here.clear()
