## ForcesDesk: the page Forces of the command bar while no units are selected: the
## alert levels, and a button for each type of unit. (With units selected,
## SelectionPanel takes its place.)
class_name ForcesDesk
extends DeskPage

var alerts: AlertPanel
var forces: ForcesBar


func _build() -> void:
	section("Alert level", 330.0).add_child(alerts)
	section("Select units: all of a type").add_child(forces)
	forces.size_flags_vertical = Control.SIZE_EXPAND_FILL
	windows([["Build units", "tank", "production", 0, "New ground units, aircraft, missiles, ships and newer weapons (B)"],
			["Soldiers and reserve", "man", "production", 3, "How many soldiers you call up (B, Soldiers)"],
			["New weapons", "flask", "research", 1, "The Arms tree (R)"]], 190.0)


func refresh() -> void:
	alerts.refresh()
	forces.refresh()
