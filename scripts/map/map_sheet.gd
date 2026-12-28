## MapSheet: the picture with all buildings (BuildingArt) and towns (TownArt) on
## it, for the map. FacilityLayer and PoliticalLayer copy parts of it, each
## through a Pictures node.
class_name MapSheet
extends PictureSheet

const BUILDING := Rect2(-27, -31, 54, 47)
const TOWN := Rect2(-42, -32, 84, 62)


## `kinds`: the kinds of buildings (keys of data/economy.json).
func _init(kinds: Array) -> void:
	for kind: String in kinds:
		_add(kind, BUILDING, func(on: CanvasItem) -> void: BuildingArt.draw(on, kind))
	for size_class in TownArt.CLASSES.size():
		for look in TownArt.LOOKS:
			for capital: bool in [false, true]:
				_add(town_key(size_class, look, capital), TOWN,
						func(on: CanvasItem) -> void: TownArt.draw(on, size_class, look, capital))
	_close()


static func town_key(size_class: int, look: int, capital: bool) -> String:
	return "town %d %d%s" % [size_class, look, " capital" if capital else ""]


## A node that draws parts of the sheet. (A layer of its own, for the sheet's
## colours are mixed with the map in their own way.)
class Pictures extends Node2D:
	var sheet: MapSheet

	func _init() -> void:
		var look := CanvasItemMaterial.new()
		look.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		material = look
		texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	## To be called while drawing. `km`: how many km one picture pixel is wide.
	func put(title: String, at: Vector2, km: float, alpha := 1.0) -> void:
		if sheet == null or sheet.texture == null or not sheet.cells.has(title):
			return
		var part: Rect2 = sheet.cells[title][0]
		var box: Rect2 = sheet.cells[title][1]
		var full := Vector2(sheet.size)
		draw_texture_rect_region(sheet.texture, Rect2(at + box.position * km, box.size * km),
				Rect2(part.position * full, part.size * full), Color(alpha, alpha, alpha, alpha))
