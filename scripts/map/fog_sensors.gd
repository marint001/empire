## FogSensors: paints what the player can see right now into a small picture
## of the whole map (1 pixel = 2 km, or more on a very big map): a soft white circle around each of the
## player's "sensors", black everywhere else. The map overlay shader reads that
## picture to decide which parts are bright.
##
## It lives inside a SubViewport: an off-screen picture that the graphics card
## draws again whenever the circles change, all of them with one command. So
## even thousands of circles cost almost nothing.
##
## Sensors are the player's cities, units and installations (Army.sight_circles).
extends MultiMeshInstance2D

## km per pixel of the fog picture, as long as it gets no wider than this.
const KM_PER_PIXEL := 2.0
const WIDEST := 8192.0

var _shown := PackedFloat32Array()


func _ready() -> void:
	scale = Vector2.ONE / _km_per_pixel()
	# A white disc that fades out at its edge, drawn stretched for each sensor.
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.85, Color.WHITE)
	var soft_circle := GradientTexture2D.new()
	soft_circle.gradient = gradient
	soft_circle.fill = GradientTexture2D.FILL_RADIAL
	soft_circle.fill_from = Vector2(0.5, 0.5)
	soft_circle.fill_to = Vector2(1.0, 0.5)
	soft_circle.width = 128
	soft_circle.height = 128
	texture = soft_circle
	var square := QuadMesh.new()
	square.size = Vector2(2, 2)  # a radius of 1
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.mesh = square
	multimesh.custom_aabb = AABB(Vector3.ZERO, Vector3(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM, 1.0))


func _km_per_pixel() -> float:
	return maxf(KM_PER_PIXEL, WorldMap.WIDTH_KM / WIDEST)


func picture_size() -> Vector2i:
	return Vector2i((Vector2(WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM) / _km_per_pixel()).round())


## 8 numbers for each circle. False if nothing changed.
func set_circles(circles: PackedFloat32Array) -> bool:
	if circles == _shown:
		return false
	_shown = circles
	if multimesh.instance_count != circles.size() / 8:
		multimesh.instance_count = circles.size() / 8
	if not circles.is_empty():
		multimesh.buffer = circles
	return true
