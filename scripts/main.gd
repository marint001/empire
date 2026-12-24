## Main: the scene Godot opens when you press Play.
##
## It owns the game data (WorldMap: the land; PoliticalMap: countries and
## cities) and connects it to the things that show it: MapView draws the map,
## MapCamera moves around it, and the UI shows the date, the speed, the map
## mode buttons and what is under the mouse.
extends Node

## The continent. Other parts of the game will get it from here for now;
## later it moves into a shared "game state" with the units.
var world := WorldMap.new()
## The countries, who owns each hex, and the cities.
var politics := PoliticalMap.new()
## The country the player controls (1 = Valdoria). A start screen to pick
## it comes in step 6; for now the "Play as" list in the top bar sets it.
var player := 1

# `@onready` means "look this node up once the scene is ready".
# The `$` paths name child nodes in scenes/main.tscn.
@onready var map_view: MapView = $MapView
@onready var camera: MapCamera = $MapCamera
@onready var status_label: Label = $UI/TopBar/Row/StatusLabel
@onready var hover_label: Label = $UI/HoverLabel
@onready var scale_bar: Control = $UI/ScaleBar
@onready var loading_label: Label = $UI/LoadingLabel
@onready var legend: Control = $UI/Legend
@onready var mode_buttons: HBoxContainer = $UI/TopBar/Row/Modes
@onready var fog_button: CheckButton = $UI/TopBar/Row/Fog
@onready var play_as: OptionButton = $UI/TopBar/Row/PlayAs

# Becomes true once the finished map has been handed to MapView.
var _map_shown := false


func _ready() -> void:
	GameClock.speed_changed.connect(func(_s, _p): _update_status())
	camera.zoom_changed.connect(_on_zoom_changed)
	for i in mode_buttons.get_child_count():
		var button: Button = mode_buttons.get_child(i)
		button.pressed.connect(set_map_mode.bind(i))
	fog_button.toggled.connect(func(on: bool): map_view.set_fog(on))
	play_as.item_selected.connect(func(index: int): set_player(play_as.get_item_id(index)))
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
	var started := Time.get_ticks_msec()
	politics.setup(world)
	var countries_seconds := (Time.get_ticks_msec() - started) / 1000.0
	loading_label.visible = false
	map_view.show_world(world, politics)
	for c in politics.country_list():
		play_as.add_item(c.name, c.id)
	set_player(player)
	_on_zoom_changed(camera.zoom_level())
	_apply_view_argument()
	print("Map ready in %.1f s (%s) %s, countries %.2f s" % [world.seconds_taken(),
			"loaded from cache" if world.loaded_from_cache else "built", world.timings, countries_seconds])
	GameClock.set_paused(false)


## Developer options for screenshots. Run Godot with, for example:
##   -- --view=1700,1150,2    start the camera at x, y (km) and zoom 2
##   -- --mode=1              start in map mode 1 (political)
##   -- --player=3            play as country 3
func _apply_view_argument() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split(",")
			if parts.size() == 3:
				camera.position = Vector2(parts[0].to_float(), parts[1].to_float())
				camera.set_zoom_level(parts[2].to_float())
		elif arg.begins_with("--mode="):
			set_map_mode(arg.trim_prefix("--mode=").to_int())
		elif arg.begins_with("--player="):
			set_player(arg.trim_prefix("--player=").to_int())


## Switch the map mode: 0 terrain, 1 political, 2 elevation, 3 resources.
func set_map_mode(mode: int) -> void:
	map_view.set_mode(mode as MapView.Mode)
	legend.set_mode(mode as MapView.Mode)
	(mode_buttons.get_child(mode) as Button).button_pressed = true


## Play as another country: the fog of war follows its cities.
func set_player(country_id: int) -> void:
	player = country_id
	map_view.set_player(country_id)
	play_as.select(play_as.get_item_index(country_id))


func _unhandled_input(event: InputEvent) -> void:
	if not _map_shown:
		return
	var actions := ["map_terrain", "map_political", "map_elevation", "map_resources"]
	for i in actions.size():
		if event.is_action_pressed(actions[i]):
			set_map_mode(i)
	if event.is_action_pressed("toggle_fog"):
		fog_button.button_pressed = not fog_button.button_pressed


func _on_zoom_changed(zoom: float) -> void:
	map_view.set_zoom(zoom)
	scale_bar.set_zoom(zoom)


func _update_status() -> void:
	var speed_text := "PAUSED" if GameClock.paused else "%d×" % GameClock.speed
	status_label.text = "%s     Speed: %s" % [GameClock.date_text(), speed_text]


## Show what is under the mouse: city, country, terrain, height, resources,
## hex and position.
func _update_hover() -> void:
	var p := map_view.get_global_mouse_position()
	if p.x < 0 or p.y < 0 or p.x > WorldMap.WIDTH_KM or p.y > WorldMap.HEIGHT_KM:
		hover_label.text = ""
		return
	var parts := PackedStringArray()
	var hex := HexGrid.hex_at(p.x, p.y)
	var city := politics.city_at(hex)
	if city:
		parts.append("%s%s (%.1f million)" % [city.name, ", capital" if city.is_capital else "", city.population])
	var country := politics.country_at(hex)
	if country:
		parts.append(country.name)
	var terrain: String = WorldMap.TERRAIN_NAMES[world.terrain_at(p.x, p.y)]
	var range_name := world.range_name_at(p.x, p.y)
	if range_name != "":
		terrain += " (%s)" % range_name
	if world.hex_has_river(hex):
		terrain += ", river"
	parts.append(terrain)
	var m := WorldMap.metres(world.height_at(p.x, p.y))
	parts.append("%d m" % m if m >= 0 else "%d m deep" % -m)
	var resources := world.deposit_names(hex)
	if not resources.is_empty():
		parts.append(", ".join(resources))
	parts.append("hex %d, %d" % [HexGrid.col_of(hex), HexGrid.row_of(hex)] if hex >= 0 else "off grid")
	parts.append("%d km E, %d km S" % [p.x, p.y])
	hover_label.text = "   ·   ".join(parts)
