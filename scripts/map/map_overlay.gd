## MapOverlay: one white rectangle the size of the map. Its shader
## (shaders/map_overlay.gdshader) turns it into grid lines and hex outlines.
extends Node2D


func _draw() -> void:
	draw_rect(Rect2(0, 0, WorldMap.WIDTH_KM, WorldMap.HEIGHT_KM), Color.WHITE)
