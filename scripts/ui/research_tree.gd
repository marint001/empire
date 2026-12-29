## ResearchTree: the drawing of one tab of the research window. A row for each
## branch (Industry, Tanks...), a column for each era, a card for each
## technology, and lines from what a technology needs. Click a card to read
## about it; double-click it to put it on the list.
class_name ResearchTree
extends Control

signal picked(id: String)
signal wanted(id: String)

const LEFT := 104.0
const TOP := 40.0
const COLUMN := 151.0
const CARD_WIDTH := 138.0

const KNOWN := Color(0.30, 0.62, 0.32)
const WORKING := Color(0.25, 0.52, 0.85)
const LISTED := Color(0.85, 0.62, 0.22)
const OPEN := Color(0.72, 0.78, 0.82)
const CLOSED := Color(0.36, 0.41, 0.45)

var economy: Economy
var politics: PoliticalMap
var army: Army
## The technology whose details are shown.
var chosen := ""
var card_height := 44.0

# Technology -> where its card is.
var _cards := {}
# [name of the branch, top, height] for each row.
var _rows: Array = []
var _hover := ""


## Lay out the cards of these branches (from data/research.json).
func setup(branches: Array, height: float) -> void:
	card_height = height
	mouse_filter = Control.MOUSE_FILTER_STOP
	var y := TOP
	for branch: Dictionary in branches:
		var used := {}  # era -> cards so far
		var most := 1
		for id: String in economy.research.techs:
			var tech: Dictionary = economy.research.techs[id]
			if tech.branch != branch.id:
				continue
			var era := int(tech.era)
			var place: int = used.get(era, 0)
			used[era] = place + 1
			most = maxi(most, place + 1)
			_cards[id] = Rect2(LEFT + (era - 1) * COLUMN, y + 4.0 + place * (height + 7.0), CARD_WIDTH, height)
		_rows.append([branch.name, y, most * (height + 7.0) + 3.0])
		y += most * (height + 7.0) + 3.0
	custom_minimum_size = Vector2(LEFT + 7 * COLUMN, y + 4.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var now := _at((event as InputEventMouseMotion).position)
		if now != _hover:
			_hover = now
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if now != "" else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id := _at((event as InputEventMouseButton).position)
		if id == "":
			return
		accept_event()
		if event.double_click:
			wanted.emit(id)
		else:
			picked.emit(id)


func _at(p: Vector2) -> String:
	for id: String in _cards:
		if (_cards[id] as Rect2).has_point(p):
			return id
	return ""


func _draw() -> void:
	if economy == null or _cards.is_empty():
		return
	var side := army.player
	var research := economy.research
	var e := economy.of(side)
	var font := get_theme_default_font()
	# Columns and rows.
	for i in 7:
		var x := LEFT + i * COLUMN
		if i % 2 == 0:
			draw_rect(Rect2(x - 6.5, 0, COLUMN, size.y), Color(1, 1, 1, 0.025))
		var era: Dictionary = research.data.eras[i]
		draw_string(font, Vector2(x, 14), era.name, HORIZONTAL_ALIGNMENT_LEFT, CARD_WIDTH, 13, Color(1.0, 0.72, 0.26))
		draw_string(font, Vector2(x, 30), era.years, HORIZONTAL_ALIGNMENT_LEFT, CARD_WIDTH, 11, CLOSED.lightened(0.3))
	for row: Array in _rows:
		draw_line(Vector2(0, row[1]), Vector2(size.x, row[1]), Color(1, 1, 1, 0.08), 1.0)
		draw_multiline_string(font, Vector2(2, row[1] + 20.0), row[0], HORIZONTAL_ALIGNMENT_LEFT, LEFT - 12.0, 13, 3, OPEN)
	# Lines from what is needed; bright for the card under the mouse.
	var focus := _hover if _hover != "" else chosen
	var chain: Array[String] = []
	if focus != "":
		chain = research.missing(side, focus)
		chain.append(focus)
	for bright in [false, true]:
		for id: String in _cards:
			for need: String in research.techs[id].needs:
				var on: bool = id in chain
				if _cards.has(need) and on == bright:
					_link(_cards[need], _cards[id], Color(1.0, 0.85, 0.45, 0.9) if on else Color(0.55, 0.62, 0.68, 0.28), 2.0 if on else 1.2)
	# Cards.
	var working := research.active(side)
	var country := politics.countries[side]
	for id: String in _cards:
		var r: Rect2 = _cards[id]
		var colour := CLOSED
		if research.is_known(side, id):
			colour = KNOWN
		elif id in working:
			colour = WORKING
		elif id in e.research_queue:
			colour = LISTED
		elif not research.is_soon(id) and research.is_open(side, id):
			colour = OPEN
		var soon := research.is_soon(id)
		draw_rect(r, Color(colour.darkened(0.72), 0.97) if colour != OPEN else Color(0.17, 0.20, 0.23, 0.97))
		if id in working or (e.research_done.has(id) and colour != KNOWN):
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - 4), Vector2(r.size.x * research.progress(side, id), 4)), WORKING.lightened(0.2))
		var border := colour if not soon else Color(CLOSED, 0.5)
		if id in chain and colour == CLOSED and not soon:
			border = Color(1.0, 0.85, 0.45)
		draw_rect(r, border if id != focus else Color.WHITE, false, 2.0 if id == focus else 1.3)
		var text := Color.WHITE if colour != CLOSED else Color(0.62, 0.68, 0.72)
		if soon:
			text = Color(0.5, 0.55, 0.59)
		var units: Array = research.techs[id].gives.get("unit", [])
		var width := r.size.x - 10.0 - (46.0 if not units.is_empty() else 0.0)
		draw_multiline_string(font, r.position + Vector2(6, 16), research.techs[id].name, HORIZONTAL_ALIGNMENT_LEFT, width, 12, 3 if card_height > 50 else 2, text)
		if not units.is_empty():
			var picture: String = army.types.kinds[units[0]].get("picture", units[0])
			draw_set_transform(Vector2(r.end.x - 25.0, r.position.y + r.size.y / 2.0 + 4.0), 0.0, Vector2.ONE * 1.12)
			UnitArt.draw(self, picture, country, 1.0, 1.0 if colour != CLOSED else 0.45)
			draw_set_transform(Vector2.ZERO)
		if research.techs[id].has("milestone"):
			draw_star(self, r.end - Vector2(9, 11), 6.0, Color(1.0, 0.72, 0.26))
		if soon:
			draw_string(font, r.position + Vector2(6, r.size.y - 5), "later step", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.5, 0.55, 0.59))
		elif colour == LISTED:
			var place := str(e.research_queue.find(id) + 1)
			draw_circle(Vector2(r.end.x - 1, r.position.y + 1), 9.0, LISTED)
			draw_string(font, Vector2(r.end.x - 10, r.position.y + 5), place, HORIZONTAL_ALIGNMENT_CENTER, 18, 11, Color.BLACK)


## A five-pointed star: a milestone.
static func draw_star(on: CanvasItem, at: Vector2, radius: float, colour: Color) -> void:
	var points := PackedVector2Array()
	for i in 10:
		points.append(at + Vector2.UP.rotated(i * PI / 5.0) * (radius if i % 2 == 0 else radius * 0.42))
	on.draw_colored_polygon(points, colour)


## A line from the card that is needed to the card that needs it.
func _link(from: Rect2, to: Rect2, colour: Color, width: float) -> void:
	var a := Vector2(from.end.x, from.get_center().y)
	var b := Vector2(to.position.x, to.get_center().y)
	if absf(from.position.x - to.position.x) < 1.0:
		# In the same column: round the left side.
		a = Vector2(from.position.x, from.get_center().y)
		draw_polyline(PackedVector2Array([a, a - Vector2(6, 0), b - Vector2(6, 0), b]), colour, width)
		return
	var points := PackedVector2Array()
	var bend := minf(60.0, (b.x - a.x) * 0.5)
	for i in 17:
		points.append(a.bezier_interpolate(a + Vector2(bend, 0), b - Vector2(bend, 0), b, i / 16.0))
	draw_polyline(points, colour, width, true)
