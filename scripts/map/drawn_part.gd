## DrawnPart: the part of the map that a layer has drawn, so that it only draws
## what is on the screen (and a bit around it).
##
## On the Earth there are thousands of towns and buildings, and drawing them all
## in every frame would be slow. A layer calls take() at the start of _draw(),
## skips everything outside, and draws again as soon as is_outside() says that the
## screen shows something else.
class_name DrawnPart
extends RefCounted

static var _disc: ImageTexture

# What was drawn, in km. (It can stick out over the edge: the world goes round.)
var _rect := Rect2()


## What the screen shows, in km.
static func on_screen(layer: CanvasItem) -> Rect2:
	if not layer.is_inside_tree():
		return Rect2()
	return layer.get_viewport().get_canvas_transform().affine_inverse() * layer.get_viewport_rect()


## Does the screen show land that was not drawn?
func is_outside(layer: CanvasItem) -> bool:
	var shown := on_screen(layer)
	# (Going around the world, the same place can be a world's width away.)
	var off := Globe.delta(_rect.get_center(), shown.get_center()).abs() + shown.size / 2.0
	return off.x > _rect.size.x / 2.0 or off.y > _rect.size.y / 2.0


## Everything on the screen and around it is being drawn now.
func take(layer: CanvasItem) -> void:
	var shown := on_screen(layer)
	_rect = shown.grow(maxf(shown.size.x, shown.size.y) * 0.3 + 40.0)


func middle() -> Vector2:
	return _rect.get_center()


func has(p: Vector2) -> bool:
	return p.y >= _rect.position.y and p.y <= _rect.end.y and fposmod(p.x - _rect.position.x, WorldMap.WIDTH_KM) <= _rect.size.x


## The numbers of the points in it.
func inside(points: PackedVector2Array) -> PackedInt32Array:
	return MapTables.inside(points, _rect, WorldMap.WIDTH_KM)


## A round dot. Much faster than draw_circle() for thousands of them, because
## they are all copies of one picture.
static func dot(on: CanvasItem, at: Vector2, radius: float, colour: Color) -> void:
	if _disc == null:
		var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				image.set_pixel(x, y, Color(1, 1, 1, clampf(15.5 - Vector2(x - 15.5, y - 15.5).length(), 0.0, 1.0)))
		image.generate_mipmaps()
		_disc = ImageTexture.create_from_image(image)
	var half := radius * 16.0 / 15.0
	on.draw_texture_rect(_disc, Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0), false, colour)
