## NationsTable: the third tab of the research window. It compares how far
## every country is with the milestones: the technologies that change the
## balance of power (those with "milestone" in data/research.json; weapons are
## not among them).
##
## A column for each country, the player's first and then the most advanced
## ones; a row for each milestone. Green: they have it, and since when. A star:
## they were the first. Blue: how far they are on the way to it, everything it
## needs included. Click a row to read about the technology.
class_name NationsTable
extends Control

signal picked(id: String)

const TOP := 92.0
const ROW := 34.0
const LEFT := 366.0
const COLUMN := 100.0
const DIM := Color(0.663, 0.678, 0.576)
const GOLD := Color(1.0, 0.72, 0.26)

var economy: Economy
var politics: PoliticalMap
var army: Army
## The technology whose details are shown.
var chosen := ""

var _rows: Array[String] = []
var _hover := -1


func setup() -> void:
	_rows = economy.research.milestones()
	custom_minimum_size = Vector2(LEFT + COLUMN * politics.country_list().size(), TOP + ROW * _rows.size() + 6.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _gui_input(event: InputEvent) -> void:
	if event is not InputEventMouse:
		return
	var row := floori(((event as InputEventMouse).position.y - TOP) / ROW)
	if row < 0 or row >= _rows.size():
		row = -1
	if row != _hover:
		_hover = row
		queue_redraw()
	if row >= 0 and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		picked.emit(_rows[row])


## The countries in the order of the columns: the player first, then the most
## advanced.
func columns() -> Array[int]:
	var out := economy.research.ranking()
	out.erase(army.player)
	out.push_front(army.player)
	return out


## "You know 34 of 98 technologies: 3rd of 8. Kharzan leads with 38."
func summary() -> String:
	var research := economy.research
	var order := research.ranking()
	var mine := research.known_in(army.player, "technology")
	var all := research.count_in("technology")
	var place := 1 + order.filter(func(id: int) -> bool: return research.known_in(id, "technology") > mine).size()
	var text := "You know %d of %d technologies (weapons not counted): %s of %d countries." % [mine, all, Army.ordinal(place), order.size()]
	var best := research.known_in(order[0], "technology")
	if place > 1:
		return "%s %s leads with %d." % [text, politics.countries[order[0]].name, best]
	var next := order.filter(func(id: int) -> bool: return id != army.player)
	if next.is_empty():
		return text
	var behind := research.known_in(next[0], "technology")
	return text + (" %s knows just as many." % politics.countries[next[0]].name if behind == mine
			else " You lead; %s follows with %d." % [politics.countries[next[0]].name, behind])


func _draw() -> void:
	if economy == null or _rows.is_empty():
		return
	var font := get_theme_default_font()
	var research := economy.research
	var sides := columns()
	draw_string(font, Vector2(4, 18), summary(), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	draw_string(font, Vector2(4, 48), "Milestones that change the balance of power", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, GOLD)
	draw_string(font, Vector2(4, 66), "Green: they have it. Star: the first to get it.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
	draw_string(font, Vector2(4, 82), "Blue: how far they are on the way to it.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
	for i in sides.size():
		var c := politics.countries[sides[i]]
		var x := LEFT + i * COLUMN
		if c.id == army.player:
			draw_rect(Rect2(x, 28, COLUMN - 4.0, size.y - 28), Color(1, 1, 1, 0.05))
		draw_texture_rect(Flags.of(c), Rect2(x + COLUMN / 2.0 - 14.0, 31, 24, 16), false)
		draw_string(font, Vector2(x, 62), "You" if c.id == army.player else c.name.get_slice(" ", 0),
				HORIZONTAL_ALIGNMENT_CENTER, COLUMN - 4.0, 13, Color.WHITE if c.id == army.player else c.colour.lightened(0.4))
		draw_string(font, Vector2(x, 79), "%d known" % research.known_in(c.id, "technology"),
				HORIZONTAL_ALIGNMENT_CENTER, COLUMN - 4.0, 12, DIM)
	for r in _rows.size():
		var id := _rows[r]
		var y := TOP + r * ROW
		if id == chosen or r == _hover:
			draw_rect(Rect2(0, y, size.x, ROW), Color(1, 1, 1, 0.1 if id == chosen else 0.05))
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.08))
		draw_string(font, Vector2(4, y + 15), research.techs[id].name, HORIZONTAL_ALIGNMENT_LEFT, LEFT - 12.0, 14, Color.WHITE)
		draw_string(font, Vector2(4, y + 29), research.techs[id].milestone, HORIZONTAL_ALIGNMENT_LEFT, LEFT - 8.0, 11, DIM)
		var first := research.first_with(id)
		for i in sides.size():
			_draw_cell(font, sides[i], id, first, Rect2(LEFT + i * COLUMN + 2.0, y + 6.0, COLUMN - 8.0, ROW - 12.0))


func _draw_cell(font: Font, side: int, id: String, first: int, box: Rect2) -> void:
	var research := economy.research
	var middle := Vector2(box.position.x, box.position.y + 15.5)
	if research.is_known(side, id):
		draw_rect(box, ResearchTree.KNOWN.darkened(0.35))
		var since := research.learned_hour(side, id)
		draw_string(font, middle, "known" if since < 0 else _date(since), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 12, Color.WHITE)
		if side == first:
			ResearchTree.draw_star(self, box.position + Vector2(9, box.size.y / 2.0), 6.0, GOLD)
		return
	var share := research.way_to(side, id)
	draw_rect(box, Color(0.14, 0.17, 0.2))
	draw_rect(Rect2(box.position, Vector2(box.size.x * share, box.size.y)),
			ResearchTree.WORKING if id in research.active(side) else ResearchTree.WORKING.darkened(0.45))
	draw_string(font, middle, "%d%%" % floori(share * 100.0), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 12,
			Color.WHITE if share > 0.0 else DIM)


## The month in which something was learned, for example "Mar 1916".
func _date(hour: int) -> String:
	var d := GameClock.date_at(GameClock.sim_time - (economy.hour - hour) * Economy.HOUR)
	return "%s %d" % [GameClock.MONTH_NAMES[d.month - 1], d.year]
