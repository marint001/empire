## SupplyLayer: colours the player's land by how well the army is supplied
## there: green is good, yellow is thin, red is out of reach of the wagons.
## Turned on and off with the Supply button in the top bar, or V.
class_name SupplyLayer
extends Sprite2D

var supply: Supply
var army: Army


func setup(the_supply: Supply, the_army: Army) -> void:
	supply = the_supply
	army = the_army
	centered = false
	scale = Vector2.ONE * MovementGrid.CELL_KM  # one pixel for each cell
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	visible = false
	supply.updated.connect(func(side: int) -> void:
			if visible and side == army.player:
				refresh())


func set_shown(on: bool) -> void:
	visible = on
	if on:
		refresh()


func refresh() -> void:
	var map := supply.hours_map(army.player)
	var box: Rect2i = map[0]
	var hours: PackedFloat32Array = map[1]
	var image := Image.create(MovementGrid.COLS, MovementGrid.ROWS, false, Image.FORMAT_RGBA8)
	for i in hours.size():
		var c := (box.position.y + i / box.size.x) * MovementGrid.COLS + (box.position.x + i % box.size.x) % MovementGrid.COLS
		if army.grid.owner[c] != army.player:
			continue
		# Red to yellow to green.
		var good := supply.quality_of(hours[i])
		var colour := Color(0.95, 0.2, 0.15).lerp(Color(0.95, 0.85, 0.2), minf(good * 2.0, 1.0)) \
				.lerp(Color(0.25, 0.85, 0.3), maxf(good * 2.0 - 1.0, 0.0))
		colour.a = 0.42
		image.set_pixel(c % MovementGrid.COLS, c / MovementGrid.COLS, colour)
	texture = ImageTexture.create_from_image(image)
