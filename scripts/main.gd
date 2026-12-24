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
## All units and installations, roads and railways, and route finding.
var army := Army.new()
## Firing, damage, repair and the capture of land.
var combat := Combat.new()
## Wars, peace and surrender.
var diplomacy := Diplomacy.new()
## The computer countries' generals.
var army_ai := ArmyAI.new()
## The units the player has selected (left-click; Shift+click adds more).
var selected: Array[Unit] = []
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
@onready var selection_panel: PanelContainer = $UI/SelectionPanel
@onready var message_log: VBoxContainer = $UI/MessageLog

## Message colours by tone.
const TONES := {"": Color(0.9, 0.93, 0.94), "good": Color(0.55, 0.9, 0.48),
		"bad": Color(1.0, 0.5, 0.42), "warn": Color(1.0, 0.77, 0.3)}

var diplomacy_panel := DiplomacyPanel.new()

# Becomes true once the finished map has been handed to MapView.
var _map_shown := false
# Real seconds until the fog of war is redrawn again.
var _fog_timer := 0.0


func _ready() -> void:
	GameClock.speed_changed.connect(func(_s, _p): _update_status())
	GameClock.sim_step.connect(func(dt: float) -> void:
			if _map_shown:
				army.step(dt)
				combat.step(dt)
				army_ai.step(dt)
				diplomacy.step(dt))
	for source: Object in [army, combat, diplomacy, army_ai]:
		source.connect("message", func(text: String, tone: String) -> void:
				message_log.add(text, TONES.get(tone, TONES[""])))
	army.unit_removed.connect(_on_unit_removed)
	diplomacy.wars_changed.connect(func() -> void:
			diplomacy_panel.refresh()
			selection_panel.show_units(selected))
	diplomacy.player_defeated.connect(func() -> void: GameClock.set_paused(true))
	# The diplomacy window, and a button for it in the top bar.
	diplomacy_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	diplomacy_panel.position = Vector2(-330, 60)
	diplomacy_panel.custom_minimum_size = Vector2(660, 0)
	$UI.add_child(diplomacy_panel)
	var diplomacy_button := Button.new()
	diplomacy_button.text = "Diplomacy (G)"
	diplomacy_button.pressed.connect(diplomacy_panel.toggle)
	$UI/TopBar/Row.add_child(diplomacy_button)
	$UI/TopBar/Row.move_child(diplomacy_button, play_as.get_index() + 1)
	camera.zoom_changed.connect(_on_zoom_changed)
	for i in mode_buttons.get_child_count():
		var button: Button = mode_buttons.get_child(i)
		button.pressed.connect(set_map_mode.bind(i))
	fog_button.toggled.connect(func(on: bool): map_view.set_fog(on))
	play_as.item_selected.connect(func(index: int): set_player(play_as.get_item_id(index)))
	# Hold the clock while the map is being made.
	GameClock.set_paused(true)
	world.start()


func _process(delta: float) -> void:
	if not _map_shown:
		loading_label.text = world.status_text
		if world.update():
			_map_shown = true
			_on_map_ready()
		return
	_update_status()
	_update_hover()
	army.collect_routes()
	# The fog follows the player's units a few times a second.
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		_fog_timer = 0.1
		map_view.set_sensors(army.sensors(player))


func _on_map_ready() -> void:
	var started := Time.get_ticks_msec()
	politics.setup(world)
	var countries_seconds := (Time.get_ticks_msec() - started) / 1000.0
	started = Time.get_ticks_msec()
	army.setup(world, politics)
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	army_ai.setup(politics, army, combat)
	diplomacy_panel.politics = politics
	diplomacy_panel.army = army
	diplomacy_panel.diplomacy = diplomacy
	var army_seconds := (Time.get_ticks_msec() - started) / 1000.0
	loading_label.visible = false
	map_view.show_world(world, politics, army)
	map_view.units.combat = combat
	selection_panel.army = army
	selection_panel.politics = politics
	for c in politics.country_list():
		play_as.add_item(c.name, c.id)
	set_player(player)
	_on_zoom_changed(camera.zoom_level())
	_apply_view_argument()
	print("Map ready in %.1f s (%s) %s, countries %.2f s, army and roads %.2f s" % [
			world.seconds_taken(), "loaded from cache" if world.loaded_from_cache else "built",
			world.timings, countries_seconds, army_seconds])
	GameClock.set_paused(false)


## Developer options for screenshots. Run Godot with, for example:
##   -- --view=1700,1150,2    start the camera at x, y (km) and zoom 2
##   -- --mode=1              start in map mode 1 (political)
##   -- --player=3            play as country 3
##   -- --order=900,1300      select the player's first infantry and send it there
##   -- --war=2               the player declares war on country 2
##   -- --speed=10            start at 10× speed
##   -- --attack              the player's field units march on the nearest enemies
##   -- --diplomacy           open the diplomacy window
func _apply_view_argument() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--war="):
			diplomacy.declare_war(player, arg.trim_prefix("--war=").to_int())
		elif arg == "--attack":
			# Every field unit of the player marches on the nearest enemy unit.
			for u in army.units:
				if u.side != player or not u.mobile:
					continue
				var nearest: Unit = null
				for q in army.units:
					if q.mobile and politics.at_war(player, q.side) and (nearest == null \
							or q.position.distance_to(u.position) < nearest.position.distance_to(u.position)):
						nearest = q
				if nearest != null:
					army.order_move(u, nearest.position)
		elif arg == "--diplomacy":
			diplomacy_panel.toggle()
		elif arg.begins_with("--speed="):
			GameClock.set_speed(arg.trim_prefix("--speed=").to_int())
		elif arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split(",")
			if parts.size() == 3:
				camera.position = Vector2(parts[0].to_float(), parts[1].to_float())
				camera.set_zoom_level(parts[2].to_float())
		elif arg.begins_with("--mode="):
			set_map_mode(arg.trim_prefix("--mode=").to_int())
		elif arg.begins_with("--player="):
			set_player(arg.trim_prefix("--player=").to_int())
		elif arg.begins_with("--order="):
			var xy := arg.trim_prefix("--order=").split(",")
			for u in army.units:
				if u.side == player and u.kind == "infantry":
					_select([u])
					_order_move(Vector2(xy[0].to_float(), xy[1].to_float()))
					break


## Switch the map mode: 0 terrain, 1 political, 2 elevation, 3 resources.
func set_map_mode(mode: int) -> void:
	map_view.set_mode(mode as MapView.Mode)
	legend.set_mode(mode as MapView.Mode)
	(mode_buttons.get_child(mode) as Button).button_pressed = true


## Play as another country: the fog of war follows its cities and units.
func set_player(country_id: int) -> void:
	player = country_id
	army.player = country_id
	army.update_visibility()
	map_view.set_player(country_id)
	map_view.set_sensors(army.sensors(country_id))
	play_as.select(play_as.get_item_index(country_id))
	_select([])
	diplomacy_panel.refresh()


## Change the selection and show it in the panel and on the map.
func _select(units: Array[Unit]) -> void:
	selected = units
	map_view.units.selected = units
	selection_panel.show_units(units)


## Left-click: select the unit under the mouse (Shift adds to the selection),
## or show a city, or clear the selection.
func _click(at: Vector2, adding: bool) -> void:
	var u := map_view.units.unit_near(at)
	if u:
		var list: Array[Unit] = []
		if adding:
			list = selected.duplicate()
		if u in list:
			list.erase(u)
		else:
			list.append(u)
		_select(list)
		return
	var city := politics.city_at(HexGrid.hex_at(at.x, at.y))
	if city == null:
		# Cities are small; also look one hex around.
		for c in politics.cities:
			if c.position.distance_to(at) < 12.0 / camera.zoom_level() + 5.0:
				city = c
	_select([])
	if city:
		selection_panel.show_city(city)


## Right-click: send the player's selected units there. On an enemy unit
## the player can see, attack it; on an enemy city, march on it.
func _order_move(at: Vector2) -> void:
	var mine := selected.filter(func(u: Unit) -> bool: return u.side == player and u.mobile)
	if mine.is_empty():
		if not selected.is_empty():
			message_log.add("Select one of your own field units to give orders.", TONES.warn)
		return
	var enemy := map_view.units.unit_near(at)
	if enemy != null and enemy.side == player:
		enemy = null
	var sent := 0
	for u: Unit in mine:
		var refused := ""
		if enemy != null and u.fights():
			refused = army.order_attack(u, enemy)
		elif enemy != null:
			refused = army.order_move(u, enemy.last_seen)
		else:
			refused = army.order_move(u, at)
		if refused != "":
			message_log.add(refused, TONES.warn)
			return
		sent += 1
	if enemy != null and sent > 0:
		message_log.add("%d unit%s ordered to attack the %s %s." % [sent, "" if sent == 1 else "s",
				politics.countries[enemy.side].name, enemy.name], TONES[""])


func _on_unit_removed(u: Unit) -> void:
	if u in selected:
		var list := selected.duplicate()
		list.erase(u)
		_select(list)


func _unhandled_input(event: InputEvent) -> void:
	if not _map_shown:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var at := map_view.get_global_mouse_position()
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and not camera.last_release_was_drag:
			_click(at, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_order_move(at)
	if event is InputEventKey and event.pressed and not event.is_echo():
		match (event as InputEventKey).keycode:
			KEY_ESCAPE:
				if diplomacy_panel.visible:
					diplomacy_panel.visible = false
				else:
					_select([])
			KEY_G:
				diplomacy_panel.toggle()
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
