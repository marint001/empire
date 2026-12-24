## Main: the scene Godot opens when you press Play.
##
## It owns the WorldMap (the data) and connects it to the things that show it:
## MapView draws the map, MapCamera moves around it, and the UI labels show
## the date, the speed and what is under the mouse.
extends Node

## The continent. Other parts of the game will get it from here for now;
## later it moves into a shared "game state" with the countries and units.
var world := WorldMap.new()

# `@onready` means "look this node up once the scene is ready".
# The `$` paths name child nodes in scenes/main.tscn.
@onready var map_view: MapView = $MapView
@onready var camera: MapCamera = $MapCamera
@onready var status_label: Label = $UI/TopBar/Row/StatusLabel
@onready var hover_label: Label = $UI/HoverLabel
@onready var scale_bar: Control = $UI/ScaleBar
@onready var loading_label: Label = $UI/LoadingLabel

# Becomes true once the finished map has been handed to MapView.
var _map_shown := false


func _ready() -> void:
	GameClock.speed_changed.connect(func(_s, _p): _update_status())
	camera.zoom_changed.connect(_on_zoom_changed)
	# Hold the clock while the map is being made.
	GameClock.set_paused(true)
	world.start()


func _process(_delta: float) -> void:
	if not _map_shown:
		loading_label.text = world.status_text
		if world.update():
			_map_shown = true
			_on_map_ready()
		return
	_update_status()
	_update_hover()


func _on_map_ready() -> void:
	loading_label.visible = false
	map_view.show_world(world)
	_on_zoom_changed(camera.zoom_level())
	_apply_view_argument()
	print("Map ready in %.1f s (%s) %s" % [world.seconds_taken(),
			"loaded from cache" if world.loaded_from_cache else "built", world.timings])
	GameClock.set_paused(false)


## Developer option: start the camera at a given place, for screenshots.
## Run Godot with:  -- --view=x,y,zoom   (for example  -- --view=1700,1150,2)
func _apply_view_argument() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split(",")
			if parts.size() == 3:
				camera.position = Vector2(parts[0].to_float(), parts[1].to_float())
				camera.set_zoom_level(parts[2].to_float())


func _on_zoom_changed(zoom: float) -> void:
	map_view.set_zoom(zoom)
	scale_bar.set_zoom(zoom)


func _update_status() -> void:
	var speed_text := "PAUSED" if GameClock.paused else "%d×" % GameClock.speed
	status_label.text = "%s     Speed: %s" % [GameClock.date_text(), speed_text]


## Show what is under the mouse: position, hex and terrain.
func _update_hover() -> void:
	var p := map_view.get_global_mouse_position()
	if p.x < 0 or p.y < 0 or p.x > WorldMap.WIDTH_KM or p.y > WorldMap.HEIGHT_KM:
		hover_label.text = ""
		return
	var terrain: String = WorldMap.TERRAIN_NAMES[world.terrain_at(p.x, p.y)]
	var hex := HexGrid.hex_at(p.x, p.y)
	var range_name := world.range_name_at(p.x, p.y)
	if range_name != "":
		terrain += " (%s)" % range_name
	if world.hex_has_river(hex):
		terrain += ", river"
	var hex_text := "hex %d, %d" % [HexGrid.col_of(hex), HexGrid.row_of(hex)] if hex >= 0 else "off grid"
	hover_label.text = "%s   ·   %s   ·   %d km E, %d km S" % [terrain, hex_text, p.x, p.y]
