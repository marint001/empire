## PictureSheet: one big picture with many small ones on it. It is drawn once,
## when the game starts; from then on the graphics card copies parts of it,
## thousands at a time. UnitSheet holds what units are made of, MapSheet the
## buildings and towns.
##
## Everything is SCALE times as large on the sheet as it is at size 1, so it
## stays sharp on a large screen. Its colours are multiplied by how solid they
## are, so it has to be drawn that way (premultiplied alpha).
class_name PictureSheet
extends SubViewport

## The sheet is ready: `texture` can be used.
signal finished

const SCALE := 4.0
const WIDE := 2048
## Room between two pictures (pixels), so that they do not run into each other
## when they are drawn small.
const ROOM := 10

var texture: ImageTexture
## Name -> [where it is on the sheet (0 to 1), its box in picture pixels], for
## UnitPainter.set_sheet().
var cells := {}

# What to draw: [name, its corner on the sheet, its box, how].
var _entries: Array = []
var _at := Vector2i(ROOM, ROOM)
var _row_height := 0


## Draws all entries.
class Painter extends Node2D:
	var entries: Array = []
	## Where on the sheet the middle of the picture being drawn is.
	var middle := Vector2.ZERO

	func _draw() -> void:
		for entry: Array in entries:
			var box: Rect2 = entry[2]
			middle = Vector2(entry[1] as Vector2i) - box.position * SCALE
			draw_set_transform(middle, 0.0, Vector2.ONE * SCALE)
			(entry[3] as Callable).call(self)


## After the last picture was added.
func _close() -> void:
	size = Vector2i(WIDE, nearest_po2(_at.y + _row_height + ROOM))
	transparent_bg = true
	disable_3d = true
	msaa_2d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_ONCE
	for entry in _entries:
		var box: Rect2 = entry[2]
		var on_sheet := Rect2(Vector2(entry[1] as Vector2i), box.size * SCALE)
		cells[entry[0]] = [Rect2(on_sheet.position / Vector2(size), on_sheet.size / Vector2(size)), entry[4]]


func _ready() -> void:
	var painter := Painter.new()
	painter.entries = _entries
	add_child(painter)
	if DisplayServer.get_name() == "headless":
		return  # nothing is drawn, so there is nothing to wait for
	await RenderingServer.frame_post_draw
	var image := get_texture().get_image()
	image.generate_mipmaps()
	texture = ImageTexture.create_from_image(image)
	painter.queue_free()
	finished.emit()


## The next free place on the sheet, row by row.
func _add(title: String, box: Rect2, how: Callable, listed := Rect2()) -> void:
	var space := Vector2i((box.size * SCALE).ceil())
	if _at.x + space.x + ROOM > WIDE:
		_at = Vector2i(ROOM, _at.y + _row_height + ROOM)
		_row_height = 0
	_entries.append([title, _at, box, how, listed if listed.has_area() else box])
	_at.x += space.x + ROOM
	_row_height = maxi(_row_height, space.y)
