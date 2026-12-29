## ResearchDesk: the page Research of the command bar: what the research centres
## work on, what comes next, and the switches that let them choose for themselves.
class_name ResearchDesk
extends DeskPage

const MOST := 5

var _bars: Array[Dictionary] = []
var _nothing: Label
var _next: RichTextLabel
var _auto := {}
var _known: Label
var _centres: Label
var _money: Label


func _build() -> void:
	var on := section("Being worked on")
	_nothing = label("", GOLD)
	_nothing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	on.add_child(_nothing)
	for i in MOST:
		var one := bar(on, "", Color(0.35, 0.75, 0.95), 250.0)
		(one.value as Label).custom_minimum_size.x = 76.0
		_bars.append(one)
	_next = rich(section("After that", 230.0))
	on = section("Your centres", 290.0)
	_known = line(on, "Technologies known")
	_centres = line(on, "Research centres", "Each works on one technology. Build more under Build.")
	_money = line(on, "Spent a day")
	for entry: Array in [["technology", "Choose technologies themselves"], ["units", "Choose weapons themselves"]]:
		var box := TickBox.new()
		box.text = entry[1]
		box.toggled.connect(func(yes: bool) -> void:
				economy.research.set_auto(army.player, entry[0], yes)
				refresh())
		on.add_child(box)
		_auto[entry[0]] = box
	windows([["Technology", "flask", "research", 0, "The tree of technologies (R)"], ["Arms", "tank", "research", 1, "New weapons and units (R, Arms)"],
			["Other nations", "globe", "research", 2, "Who has reached what (R, Nations)"]], 170.0)


func refresh() -> void:
	var side := army.player
	var research := economy.research
	var e := economy.of(side)
	var working := research.active(side)
	var places := research.centres(side)
	_nothing.visible = working.is_empty()
	put(_nothing, "You know everything there is to know." if research.knows_all(side) else "Nothing. Open Technology or Arms and double-click what you want, or let them choose." if places > 0
			else "You have no research centre: build one.", GOLD)
	for i in MOST:
		(_bars[i].row as Control).visible = i < working.size()
		if i < working.size():
			put(_bars[i].name, research.techs[working[i]].name)
			(_bars[i].bar as ProgressBar).value = research.progress(side, working[i])
			var days := research.days_left(side, working[i])
			put(_bars[i].value, "no money" if days == INF else "%d days" % ceili(days), BAD if days == INF else DIM)
	var later := PackedStringArray()
	for id in e.research_queue:
		if id not in working:
			later.append(research.techs[id].name)
	say(_next, "\n".join(later) if not later.is_empty() else "[color=#a9ad93]Nothing on the list[/color]")
	put(_known, "%d of %d" % [e.known.size(), research.open_techs])
	put(_centres, str(places))
	put(_money, CountryEconomy.money(research.spending(side)))
	for tab: String in _auto:
		(_auto[tab] as TickBox).set_pressed_no_signal(e.auto_research[tab])
