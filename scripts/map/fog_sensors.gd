## FogSensors: paints what the player can see right now into a small picture
## of the whole map (1 pixel = 4 km): a soft white circle around each of the
## player's "sensors", black everywhere else. The map overlay shader reads that
## picture to decide which parts are bright.
##
## It lives inside a SubViewport (an off-screen picture that Godot redraws
## on the graphics card), so even thousands of circles cost almost nothing.
##
## Sensors for now are the player's cities. Units, forts and radars add
## theirs in later steps (the prototype: radar sees less of low flyers).
extends Node2D

## km per pixel of the fog picture.
const KM_PER_PIXEL := 4.0

## Each sensor is [position in km (Vector2), view range in km (float)].
var _sensors: Array = []
var _soft_circle: GradientTexture2D


func _ready() -> void:
	scale = Vector2.ONE / KM_PER_PIXEL
	# A white disc that fades out at its edge, drawn stretched for each sensor.
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.85, Color.WHITE)
	_soft_circle = GradientTexture2D.new()
	_soft_circle.gradient = gradient
	_soft_circle.fill = GradientTexture2D.FILL_RADIAL
	_soft_circle.fill_from = Vector2(0.5, 0.5)
	_soft_circle.fill_to = Vector2(1.0, 0.5)
	_soft_circle.width = 128
	_soft_circle.height = 128


func set_sensors(sensors: Array) -> void:
	_sensors = sensors
	queue_redraw()


func _draw() -> void:
	for s: Array in _sensors:
		var p: Vector2 = s[0]
		var r: float = s[1]
		draw_texture_rect(_soft_circle, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false)
