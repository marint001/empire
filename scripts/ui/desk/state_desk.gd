## StateDesk: the page State of the command bar: the leader, how firmly the state
## holds, and who is a friend or an enemy.
class_name StateDesk
extends DeskPage

var _flag := TextureRect.new()
var _ruler: RichTextLabel
var _approval: Dictionary
var _stability: Dictionary
var _why: Label
var _wars: RichTextLabel
var _friends: RichTextLabel


func _build() -> void:
	var on := section("Government", 330.0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_flag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_flag)
	on.add_child(row)
	_ruler = rich(row)
	on = section("How the people see it", 330.0)
	_approval = bar(on, "Approval", GOOD, 76.0)
	_stability = bar(on, "Stability", GOOD, 76.0)
	_why = label("", DIM, 13)
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_why.custom_minimum_size.x = 330.0
	on.add_child(_why)
	_wars = rich(section("At war with"))
	_friends = rich(section("Allies"))
	windows([["Government", "state", "government", -1, "Your leader, elections, reforms and lands that want independence (L)"],
			["Diplomacy", "pact", "diplomacy", -1, "War, peace and alliances with every country (G)"],
			["Envoys and spies", "eye", "zones", -1, "Diplomatic focus and espionage, for each theater (Z)"]], 170.0)


func refresh() -> void:
	var side := army.player
	var c := politics.countries[side]
	var governments := diplomacy.governments
	_flag.texture = Flags.of(c)
	var kind := governments.kind(side)
	var text := "[b]%s[/b]\n%s" % [c.leader.get("name", ""), kind.get("name", "")]
	if int(kind.get("elections", 0)) > 0:
		text += "\n[color=#a9ad93]Next election in %d days[/color]" % governments.days_to_election(side)
	if not diplomacy.new_countries.demands.is_empty():
		text += "\n[color=#ffb842]%d land%s for independence: open Government[/color]" % [diplomacy.new_countries.demands.size(),
				" asks" if diplomacy.new_countries.demands.size() == 1 else "s ask"]
	say(_ruler, text)
	for pair: Array in [[_approval, economy.of(side).approval, 55.0, 35.0], [_stability, c.stability, 50.0, 35.0]]:
		var colour: Color = GOOD if pair[1] >= pair[2] else GOLD if pair[1] >= pair[3] else BAD
		(pair[0].bar as ProgressBar).value = pair[1] / 100.0
		tint(pair[0].bar, colour)
		put(pair[0].value, "%d%%" % roundi(pair[1]), colour)
	# What pushes approval most, up and down.
	var factors := economy.approval_factors(side)
	factors.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[1]) > absf(b[1]))
	var words := PackedStringArray()
	for factor: Array in factors.slice(0, 3):
		if absf(factor[1]) >= 0.5:
			words.append("%s %s%d" % [String(factor[0]).get_slice(" (", 0), "+" if factor[1] > 0.0 else "−", roundi(absf(factor[1]))])
	put(_why, "On approval: " + ", ".join(words) if not words.is_empty() else "", DIM)
	say(_wars, _names(diplomacy.enemies_of(side), "Nobody: you are at peace"))
	say(_friends, _names(diplomacy.alliances.allies_of(side), "None yet"))


func _names(ids: Array[int], none: String) -> String:
	if ids.is_empty():
		return "[color=#a9ad93]%s[/color]" % none
	var out := PackedStringArray()
	for id in ids:
		var c := politics.countries[id]
		var note := " [color=#a5d86a]offers peace[/color]" if diplomacy.peace_offers.has(id) \
				else " [color=#ffb842]asks for help[/color]" if diplomacy.alliances.calls.has(id) else ""
		out.append("%s%s" % [c.name, note])
	return "\n".join(out)
