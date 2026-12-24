## MapView: draws the map: the terrain picture, rivers, the grid overlay and
## the names of the mountain ranges (in that order, bottom to top).
##
## It only draws. The map data lives in WorldMap; MapView is handed one with
## show_world() once the map is ready.
class_name MapView
extends Node2D

@onready var terrain: Sprite2D = $Terrain
@onready var rivers: Node2D = $Rivers
@onready var overlay: Node2D = $Overlay
@onready var labels: Node2D = $Labels


## Show a generated map.
func show_world(world: WorldMap) -> void:
	terrain.texture = ImageTexture.create_from_image(world.image_bright)
	# The picture is 0.35 pixels per km, so stretch it to cover 4000 x 2600 km.
	terrain.scale = Vector2.ONE / WorldMap.PIXELS_PER_KM
	var material := overlay.material as ShaderMaterial
	material.set_shader_parameter("hex_land", ImageTexture.create_from_image(world.hex_land_image()))
	rivers.set_rivers(world.rivers)
	labels.set_ranges(world.shaper.ranges)
	visible = true


## Called by the camera whenever the zoom changes.
func set_zoom(zoom: float) -> void:
	var material := overlay.material as ShaderMaterial
	material.set_shader_parameter("zoom", zoom)
	# Like the prototype: hexes appear once 1 km is about 1 screen pixel or more,
	# and the grid widens to 500 km when zoomed far out.
	material.set_shader_parameter("hex_alpha", smoothstep(0.9, 1.4, zoom))
	material.set_shader_parameter("grid_step", 500.0 if zoom < 0.5 else 100.0)
	rivers.set_zoom(zoom)
	labels.set_zoom(zoom)
