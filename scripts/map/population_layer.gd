## PopulationLayer: colours the land by how many people live there, from pale
## yellow (few) to dark red (many). Turned on and off with P, or with the
## button in the Economy window's People tab.
class_name PopulationLayer
extends Sprite2D

## Colours by people per hex (a hex is about 87 km²).
const STEPS := [[300.0, Color(0.98, 0.93, 0.6, 0.12)], [1000.0, Color(0.98, 0.82, 0.4, 0.38)],
		[2000.0, Color(0.95, 0.55, 0.22, 0.6)], [5000.0, Color(0.85, 0.25, 0.15, 0.75)],
		[20000.0, Color(0.55, 0.05, 0.15, 0.85)]]
## It is drawn again this often while it is shown, in real seconds.
const EVERY := 15.0

var people: Population
var politics: PoliticalMap
var _timer := 0.0


func setup(the_people: Population, the_politics: PoliticalMap) -> void:
	people = the_people
	politics = the_politics
	centered = false
	scale = Vector2(HexGrid.WIDTH, HexGrid.ROW_SPACING)  # one pixel for each hex
	position = HexGrid.center(0) - scale / 2.0
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	visible = false


func set_shown(on: bool) -> void:
	visible = on
	if on:
		refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_timer -= delta
	if _timer <= 0.0:
		refresh()


func refresh() -> void:
	_timer = EVERY
	var steps := PackedFloat32Array()
	var colours := PackedColorArray()
	for step: Array in STEPS:
		steps.append(step[0])
		colours.append(step[1])
	var pixels := MapTables.shades(politics.owner, people.countryside, steps, colours)
	for p in people.places:
		_paint(pixels, p.hex, p.people())
	texture = ImageTexture.create_from_image(
			Image.create_from_data(HexGrid.COLS, HexGrid.ROWS, false, Image.FORMAT_RGBA8, pixels))


func _paint(pixels: PackedByteArray, h: int, n: float) -> void:
	var colour: Color = STEPS[0][1]
	for i in range(1, STEPS.size()):
		if n < STEPS[i][0]:
			colour = colour.lerp(STEPS[i][1], clampf(inverse_lerp(STEPS[i - 1][0], STEPS[i][0], n), 0.0, 1.0))
			break
		colour = STEPS[i][1]
	pixels[h * 4] = colour.r8
	pixels[h * 4 + 1] = colour.g8
	pixels[h * 4 + 2] = colour.b8
	pixels[h * 4 + 3] = colour.a8
