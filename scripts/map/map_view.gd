## MapView: draws the map. From bottom to top:
##   Terrain   the land and sea, in the chosen map mode (shaders/map_base.gdshader)
##   Rivers
##   Roads     roads and railways
##   Overlay   territory tint, borders, fog of war, grid and hex outlines
##             (shaders/map_overlay.gdshader)
##   Labels    names of the mountain ranges
##   Political cities and country names
##   Units     units, installations, routes and the selection
## The world wraps around east to west, so everything here is drawn three
## times side by side; the camera only ever shows about one world's width.
## FogMask is an off-screen picture of what the player can see; the overlay reads it.
##
## It only draws. The data lives in WorldMap (the land), PoliticalMap
## (countries and cities) and Army (units, roads); MapView is handed them
## once they are ready.
class_name MapView
extends Node2D

## The map modes. Pick one with set_mode().
enum Mode { TERRAIN, POLITICAL, ELEVATION, RESOURCES }
const MODE_NAMES := ["Terrain", "Political", "Elevation", "Resources"]

@onready var terrain: Sprite2D = $Terrain
@onready var rivers: Node2D = $Rivers
@onready var overlay: Node2D = $Overlay
@onready var labels: Node2D = $Labels
@onready var political: Node2D = $Political
@onready var roads: Node2D = $Roads
@onready var units: UnitLayer = $Units
@onready var fog_viewport: SubViewport = $FogMask
@onready var fog_sensors: MultiMeshInstance2D = $FogMask/Sensors

var mode := Mode.TERRAIN
var _politics: PoliticalMap
var _owner_image: Image
var _owner_texture: ImageTexture
var _owner_dirty := false
var _waters_image: Image
var _waters_texture: ImageTexture
var _waters_dirty := false
# The towns and countries as last drawn: see _process.
var _names_for := PackedInt32Array()
var _palette: ImageTexture
# On the Earth: the names of the countries follow their land (see _move_names).
var _names_task := -1
var _names_found: Array = []
var _names_old := false
var _names_timer := 0.0


func _ready() -> void:
	# Godot draws this node and everything under it again one world's width to
	# the left and to the right, which is what makes the map look round.
	RenderingServer.canvas_set_item_repeat(get_canvas_item(), Vector2(WorldMap.WIDTH_KM, 0), 2)


## Show a generated map and its countries.
func show_countries(world: WorldMap, politics: PoliticalMap) -> void:
	if _politics != null:
		return
	_politics = politics
	terrain.texture = ImageTexture.create_from_image(world.image_bright)
	# The picture is 0.35 pixels per km, so stretch it to cover the whole world.
	terrain.scale = Vector2.ONE / WorldMap.PIXELS_PER_KM

	# Small pictures the shaders read: heights, owners, resources and colours.
	var heights := ImageTexture.create_from_image(Image.create_from_data(WorldMap.IMAGE_WIDTH,
			WorldMap.IMAGE_HEIGHT, false, Image.FORMAT_RF, world.heights.to_byte_array()))
	_owner_image = politics.owner_image()
	_owner_texture = ImageTexture.create_from_image(_owner_image)
	_waters_image = politics.waters.image()
	_waters_texture = ImageTexture.create_from_image(_waters_image)
	var deposits := ImageTexture.create_from_image(Image.create_from_data(HexGrid.COLS,
			HexGrid.ROWS, false, Image.FORMAT_R8, world.hex_deposits))
	var palette := Image.create(politics.countries.size(), 1, false, Image.FORMAT_RGBA8)
	for c: Country in politics.countries.slice(1):  # also those that may still be born
		palette.set_pixel(c.id, 0, c.colour)
	var palette_texture := ImageTexture.create_from_image(palette)

	_set_both("heights", heights)
	_set_both("owners", _owner_texture)
	_set_both("palette", palette_texture)
	_palette = palette_texture
	_base().set_shader_parameter("deposits", deposits)
	_overlay().set_shader_parameter("hex_land", ImageTexture.create_from_image(world.hex_land_image()))
	_overlay().set_shader_parameter("waters", _waters_texture)
	fog_viewport.size = fog_sensors.picture_size()
	_overlay().set_shader_parameter("fog_mask", fog_viewport.get_texture())

	rivers.set_rivers(world.rivers)
	labels.set_ranges(world.shaper.ranges)
	political.set_politics(politics)
	politics.hex_changed.connect(_on_hex_changed)
	politics.territory_changed.connect(_on_territory_changed)
	politics.waters.changed.connect(_on_waters_changed)
	set_mode(mode)
	visible = true


## Then the armies and their roads.
func show_armies(army: Army) -> void:
	units.politics = _politics
	units.army = army
	roads.set_network(army.roads)


## Hand the mini map the pictures it is made of.
func fill_mini_map(mini: MiniMap, world: WorldMap, army: Army) -> void:
	var small := world.image_bright.duplicate() as Image
	small.generate_mipmaps()
	mini.setup(army, ImageTexture.create_from_image(small), _owner_texture, _palette)


## Switch the map mode (Mode.TERRAIN, Mode.POLITICAL and so on).
func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	_set_both("mode", int(mode))
	political.set_always_name_countries(mode == Mode.POLITICAL)
	# Rivers are part of the terrain and elevation maps; elsewhere they are clutter.
	rivers.visible = mode == Mode.TERRAIN or mode == Mode.ELEVATION
	labels.visible = mode != Mode.POLITICAL


## Which country the player is, for the fog of war.
func set_player(country_id: int) -> void:
	_overlay().set_shader_parameter("player", country_id)
	political.set_player(country_id)


func set_waters(on: bool) -> void:
	_overlay().set_shader_parameter("waters_on", on)


func set_fog(on: bool) -> void:
	_overlay().set_shader_parameter("fog_on", on)


## How strong the grid and the hex outlines are: 0 hides them, 1 is solid white.
func set_grid(strength: float) -> void:
	_overlay().set_shader_parameter("grid_alpha", strength)


## What the player can see: Army.sight_circles().
## Main calls this a few times a second, as units move.
func set_sensors(circles: PackedFloat32Array) -> void:
	if fog_sensors.set_circles(circles):
		fog_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Called by the camera whenever the zoom changes.
func set_zoom(zoom: float) -> void:
	_set_both("zoom", zoom)
	# Like the prototype: hexes appear once 1 km is about 1 screen pixel or more,
	# and the grid widens to 500 km when zoomed far out.
	_overlay().set_shader_parameter("hex_alpha", smoothstep(0.9, 1.4, zoom))
	_overlay().set_shader_parameter("grid_step", 500.0 if zoom < 0.5 else 100.0)
	rivers.set_zoom(zoom)
	labels.set_zoom(zoom)
	political.set_zoom(zoom)
	roads.set_zoom(zoom)
	units.set_zoom(zoom)


## A hex changed owner: update that one pixel of the owner picture.
func _on_hex_changed(hex: int) -> void:
	_owner_image.set_pixel(HexGrid.col_of(hex), HexGrid.row_of(hex),
			Color8(_politics.owner_of(hex), 0, 0))
	# Many hexes can change in one frame: send the picture once, in _process.
	_owner_dirty = true
	var sea := _politics.waters.before(hex)
	if not sea.is_empty():
		_on_waters_changed(sea)


func _on_waters_changed(hexes: PackedInt32Array) -> void:
	for h in hexes:
		_waters_image.set_pixel(HexGrid.col_of(h), HexGrid.row_of(h), _politics.waters.colour_of(h))
	_waters_dirty = true


func _on_territory_changed() -> void:
	_owner_image = _politics.owner_image()
	_owner_dirty = true
	_waters_image = _politics.waters.image()
	_waters_dirty = true


## A country that won or lost much land gets its name somewhere else, a few
## seconds later. Another thread looks for the place.
func _move_names(delta: float) -> void:
	_names_timer -= delta
	if _names_task >= 0:
		if WorkerThreadPool.is_task_completed(_names_task):
			finish_names()
			_politics.use_labels(_names_found)
			political.queue_redraw()
	elif _names_old and _names_timer <= 0.0:
		_names_old = false
		_names_timer = 5.0
		_names_found = []
		_names_task = _politics.labels_task(_names_found)


func finish_names() -> void:
	if _names_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_names_task)
		_names_task = -1


func _exit_tree() -> void:
	finish_names()


func _process(delta: float) -> void:
	if MapPlan.is_earth() and _politics != null:
		_names_old = _names_old or _owner_dirty
		_move_names(delta)
	if _waters_dirty:
		_waters_dirty = false
		_waters_texture.update(_waters_image)
	if _owner_dirty:
		_owner_dirty = false
		_owner_texture.update(_owner_image)
		# In a big war hexes change hands in every frame, and drawing all towns
		# and names again is slow. It is only needed when a town changes hands,
		# or when a country has lost all its land or got some back.
		var now := PackedInt32Array([_politics.cities_version])
		for c in _politics.country_list():
			if c.land > 0:
				now.append(c.id)
		if now != _names_for:
			_names_for = now
			political.queue_redraw()


func _base() -> ShaderMaterial:
	return terrain.material as ShaderMaterial


func _overlay() -> ShaderMaterial:
	return overlay.material as ShaderMaterial


func _set_both(parameter: String, value: Variant) -> void:
	_base().set_shader_parameter(parameter, value)
	_overlay().set_shader_parameter(parameter, value)
