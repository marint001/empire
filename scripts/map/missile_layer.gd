## MissileLayer: draws missiles in the air: their track from the launch on, how high
## a ballistic missile is, the interceptors that go after them, and where the
## player's own will come down.
##
## Only what the player knows is drawn: their own missiles, and those of others
## while a radar station or somebody on the ground sees them (see Missiles).
class_name MissileLayer
extends Node2D

const OWN := Color(0.5, 0.85, 1.0)
const ENEMY := Color(1.0, 0.45, 0.32)
const OTHER := Color(0.85, 0.85, 0.8)
const INTERCEPTOR := Color(0.88, 0.96, 1.0, 0.9)
## A ballistic missile is drawn this much of its range above the ground at the top
## of its way.
const ARCH := 0.22
## The track is drawn with so many lines at most.
const PIECES := 28
## Zoomed out further than this, the time to impact is not written beside it.
const TEXT_ZOOM := 0.5
## Missiles closer together than this (in pixels) share one text.
const TEXT_APART := 70.0

var combat: Combat
var army: Army
var politics: PoliticalMap

var _zoom := 1.0
var _was_empty := true
# Where the time to impact is written already in this picture.
var _texts_at: Array[Vector2] = []


func set_zoom(zoom: float) -> void:
	_zoom = zoom
	queue_redraw()


func _process(_delta: float) -> void:
	if combat == null:
		return
	var empty := combat.missiles.flights.is_empty()
	if not empty or not _was_empty:
		queue_redraw()
	_was_empty = empty


## Where a missile is drawn. `start`: its launcher, as near to the middle of the
## screen as the round world allows.
static func _drawn(f: Dictionary, start: Vector2, way: Vector2, share: float) -> Vector2:
	return start + way * share + Vector2(0.0, -Missiles.height_of(f, share) * way.length() * ARCH)


func _draw() -> void:
	if combat == null or combat.missiles.flights.is_empty():
		return
	var middle := DrawnPart.on_screen(self).get_center()
	var ahead := combat.since_tick()
	var heads := {}
	_texts_at.clear()
	for f: Dictionary in combat.missiles.flights:
		if not f.tracked or f.time < 0.0:
			continue
		var share := Missiles.share_of(f, ahead)
		var start := middle + Globe.delta(middle, f.from)
		var way := Globe.delta(f.from, f.to)
		var colour := OWN if f.side == army.player else ENEMY if politics.at_war(army.player, f.side) else OTHER
		var head := _drawn(f, start, way, share)
		heads[f.id] = head
		_track(f, start, way, share, colour)
		_head(f, start, way, share, head, colour)
	for s: Dictionary in combat.missiles.shots:
		if heads.has(s.at):
			var from: Vector2 = middle + Globe.delta(middle, s.from)
			var to: Vector2 = from.lerp(heads[s.at], clampf((s.time + ahead) / Missiles.SHOT_SECONDS, 0.0, 1.0))
			draw_line(from.lerp(to, 0.35), to, INTERCEPTOR, 1.6 / _zoom, true)
			draw_circle(to, 2.0 / _zoom, INTERCEPTOR)


## The way it has come, fading towards the launcher.
func _track(f: Dictionary, start: Vector2, way: Vector2, share: float, colour: Color) -> void:
	var count := maxi(2, ceili(PIECES * share)) if not f.cruise else 2
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	for i in count:
		var part := float(i) / (count - 1)
		points.append(_drawn(f, start, way, share * part))
		colours.append(Color(colour, 0.12 + 0.75 * part))
	if points[0].distance_to(points[-1]) * _zoom > 1.0:
		draw_polyline_colors(points, colours, 2.0 / _zoom, true)


func _head(f: Dictionary, start: Vector2, way: Vector2, share: float, head: Vector2, colour: Color) -> void:
	var ground := start + way * share
	if not f.cruise and ground.distance_to(head) * _zoom > 6.0:
		# Its shadow, and a thin line down to it: how high it is.
		draw_line(ground, head, Color(colour, 0.25), 1.0 / _zoom)
		draw_circle(ground, 2.0 / _zoom, Color(0, 0, 0, 0.45))
	var next := _drawn(f, start, way, minf(1.0, share + 0.01))
	var last := _drawn(f, start, way, maxf(0.0, share - 0.01))
	draw_set_transform(head, (next - last).angle(), Vector2.ONE / _zoom)
	draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(3, -2.4), Vector2(-7, -2.4), Vector2(-7, 2.4), Vector2(3, 2.4)]), colour)
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -2.4), Vector2(-10, -5), Vector2(-4, -2.4)]), colour.darkened(0.25))
	draw_colored_polygon(PackedVector2Array([Vector2(-7, 2.4), Vector2(-10, 5), Vector2(-4, 2.4)]), colour.darkened(0.25))
	draw_circle(Vector2(-9, 0), 2.6, Color(1.0, 0.85, 0.45, 0.9))
	draw_set_transform(Vector2.ZERO)
	if f.side == army.player:
		var to := start + way
		var arm := 6.0 / _zoom
		draw_arc(to, arm * 0.7, 0.0, TAU, 20, Color(colour, 0.7), 1.2 / _zoom)
		draw_line(to - Vector2(arm, 0), to + Vector2(arm, 0), Color(colour, 0.7), 1.2 / _zoom)
		draw_line(to - Vector2(0, arm), to + Vector2(0, arm), Color(colour, 0.7), 1.2 / _zoom)
	if _zoom >= TEXT_ZOOM and not _texts_at.any(func(at: Vector2) -> bool: return at.distance_to(head) * _zoom < TEXT_APART):
		_texts_at.append(head)
		var text := UnitLayer.format_hours((1.0 - share) * f.lasts / Missiles.HOUR)
		var font := ThemeDB.fallback_font
		draw_set_transform(head, 0.0, Vector2.ONE / _zoom)
		draw_string_outline(font, Vector2(10, -8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, UnitLayer.OUTLINE)
		draw_string(font, Vector2(10, -8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, colour.lightened(0.4))
		draw_set_transform(Vector2.ZERO)
