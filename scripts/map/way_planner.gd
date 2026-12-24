## WayPlanner: planning a road or railway on the map, and showing the lines
## the player is building.
##
## Planning takes two clicks: where the line starts and where it ends. In
## between, the best line to the mouse is shown with its length, price and
## building time. Lines under construction are dashed in amber, with how much
## is done.
class_name WayPlanner
extends Node2D

const LINE := Color(0.5, 1.0, 0.5, 0.95)
const BAD := Color(1.0, 0.4, 0.35, 0.95)
const WORK := Color(1.0, 0.77, 0.3, 0.95)

var works: RoadWorks
var politics: PoliticalMap
var army: Army
## True while the player is planning a line, and which kind.
var active := false
var rail := true

var _zoom := 1.0
# Where the line starts (Vector2.INF: not picked yet) and the place under the mouse.
var _from := Vector2.INF
var _to := Vector2.INF
var _line := {}
var _land := PackedFloat32Array()
var _timer := 0.0


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func start(by_rail: bool) -> void:
	active = true
	rail = by_rail
	_from = Vector2.INF
	_to = Vector2.INF
	_line = {}
	queue_redraw()


func stop() -> void:
	active = false
	queue_redraw()


## Right-click or Esc: first forget the start, then leave planning.
func back() -> void:
	if _from != Vector2.INF:
		start(rail)
	else:
		stop()


func set_hover(at: Vector2) -> void:
	var to := works.snap(at, army.player)
	if to == _to:
		return
	# Work the line out again only when the mouse is in another cell.
	var moved := MovementGrid.cell_at(to) != MovementGrid.cell_at(_to) if _to != Vector2.INF else true
	_to = to
	if _from != Vector2.INF and moved:
		_line = works.plan(army.player, _from, _to, rail, _land)
	queue_redraw()


## A click: the start of the line, or its end. Returns a reason if it was
## refused. With `keep`, the next line starts where this one ended.
func click(at: Vector2, keep: bool) -> String:
	var p := works.snap(at, army.player)
	if _from == Vector2.INF:
		var cell := MovementGrid.cell_at(p)
		if cell < 0 or politics.owner_of(HexGrid.hex_at(p.x, p.y)) != army.player:
			return "A line must start on your own land."
		_from = p
		_land = works.land_for(army.player, rail)
		queue_redraw()
		return ""
	var refused := works.start(army.player, _from, p, rail)
	if refused != "":
		return refused
	if keep:
		start(rail)
		_from = p
		_land = works.land_for(army.player, rail)
	else:
		stop()
	return ""


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0 and works != null:
		_timer = 0.5
		queue_redraw()


func _draw() -> void:
	if works == null:
		return
	var px := 1.0 / _zoom
	for p in works.projects:
		if p.side != army.player:
			continue
		for i in range(p.stretch, p.cells.size() - 1):
			var link := army.roads.link_between(p.cells[i], p.cells[i + 1], true)
			if link == null or p.days[i] == 0.0:
				continue
			var points := link.points(p.rail)
			for k in points.size() - 1:
				if k % 2 == 0:
					draw_line(points[k], points[k + 1], WORK, 2.2 * px)
		if _zoom > 0.4:
			var at := army.roads.node_of(p.cells[p.stretch])
			_label(at, "%s · %d%%" % [army.roads.kind(p.rail, p.tier).name, roundi(p.share() * 100.0)], WORK)
	if not active:
		return
	if _from != Vector2.INF:
		draw_arc(_from, 6.0 * px, 0, TAU, 20, LINE, 2.0 * px)
		if _to != Vector2.INF and not _line.is_empty():
			var ok: bool = _line.error == ""
			if _line.points.size() > 1:
				draw_polyline(_line.points, LINE if ok else BAD, 2.5 * px)
			var text: String = _line.error
			if ok:
				text = "%s · %d km · %s · about %d days" % [army.roads.kind(rail, _line.tier).name, _line.new_km,
						CountryEconomy.money(_line.cost), ceili(_line.days)]
				if _line.new_km < _line.km - 1.0:
					text += " (joins existing lines)"
			_label(_to, text, LINE if ok else BAD)
	elif _to != Vector2.INF:
		draw_arc(_to, 6.0 * px, 0, TAU, 20, Color(LINE, 0.7), 1.5 * px)
		_label(_to, "Click where the %s starts" % ("railway" if rail else "road"), LINE)


func _label(at: Vector2, text: String, colour: Color) -> void:
	var font := ThemeDB.fallback_font
	draw_set_transform(at, 0.0, Vector2.ONE / _zoom)
	draw_string_outline(font, Vector2(12, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color.BLACK)
	draw_string(font, Vector2(12, -10), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, colour)
	draw_set_transform(Vector2.ZERO)
