## Main: the scene Godot opens when you press Play.
##
## It owns the game data (WorldMap: the land; PoliticalMap: countries and
## cities; Army; Economy...) and connects it to the things that show it:
## MapView draws the map, MapCamera moves around it, and the UI shows the
## date, the speed, the treasury, the map mode buttons, the windows and what
## is under the mouse. The game starts on the start screen, with the clock
## locked until the player picks a country.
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
## Buildings, goods, money and people.
var economy := Economy.new()
## Ammunition and fuel for the armies.
var supply := Supply.new()
## Roads and railways under construction.
var works := RoadWorks.new()
## The units the player has selected (left-click; Shift+click adds more).
var selected: Array[Unit] = []
## The country the player controls, picked on the start screen.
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
@onready var selection_panel: PanelContainer = $UI/SelectionPanel
@onready var message_log: VBoxContainer = $UI/MessageLog

## Message colours by tone.
const TONES := {"": Color(0.9, 0.93, 0.94), "good": Color(0.55, 0.9, 0.48),
		"bad": Color(1.0, 0.5, 0.42), "warn": Color(1.0, 0.77, 0.3)}

var diplomacy_panel := DiplomacyPanel.new()
var economy_panel := EconomyPanel.new()
var production_panel := ProductionPanel.new()
var research_panel := ResearchPanel.new()
var start_screen := StartScreen.new()
## Save, load, settings and quit (Esc), and its button in the top bar.
var menu := GameMenu.new()
var menu_button := Button.new()
## Buildings on the map, and the green hexes while placing one.
var facilities := FacilityLayer.new()
## Planning a railway or road, and the lines being built.
var planner := WayPlanner.new()
## The treasury and approval in the top bar (press it to open the economy).
var treasury_button := Button.new()
## Opens the research window; it turns yellow when nothing is being researched.
var research_button: Button
## Colours the land by how well armies are supplied there (V).
var supply_layer := SupplyLayer.new()
## Colours the land by how many people live there (P).
var population_layer := PopulationLayer.new()
## Buttons at the bottom that select units by type.
var forces_bar := ForcesBar.new()
## Bottom left: how ready the ground, air and sea forces are.
var alert_panel := AlertPanel.new()
## Bottom right: which map to show, and what on top of it.
var map_filter := MapFilter.new()
## The window next to the mouse with details of the units under it.
var unit_tip := UnitTip.new()
## Frames per second, above the map filter.
var fps_label := FpsLabel.new()
# True when the mouse button now down was a double-click.
var _double_click := false
## The box drawn with Shift + drag to select units.
var selection_box := Panel.new()
# Where that drag began on the screen (Vector2.INF: no drag).
var _box_from := Vector2.INF
## True while the start screen is up.
var choosing := false

# Becomes true once the finished map has been handed to MapView.
var _map_shown := false
# True while a later start is being prepared: nobody needs to hear of all that.
var _preparing := false
# Real seconds until the fog of war is redrawn again.
var _fog_timer := 0.0
# Real seconds of play since the last automatic save.
var _since_save := 0.0
# Sim seconds since units were given the routes that are ready.
var _route_timer := 0.0
# Was the clock paused when the menu opened?
var _was_paused := false
# The header of the saved game being loaded ({} for a new game).
var _loading := {}


func _ready() -> void:
	GameSettings.start()
	GameClock.start_at(0.0)
	GameClock.speed_changed.connect(_on_speed_changed)
	GameClock.sim_step.connect(_on_sim_step)
	for source: Object in [army, army.air, combat, diplomacy, army_ai, economy, works, supply]:
		source.connect("message", func(text: String, tone: String) -> void:
				if not _preparing:
					message_log.add(text, TONES.get(tone, TONES[""])))
	army.unit_removed.connect(_on_unit_removed)
	diplomacy.wars_changed.connect(func() -> void:
			diplomacy_panel.refresh()
			selection_panel.show_units(selected))
	diplomacy.player_defeated.connect(func() -> void: GameClock.set_paused(true))
	diplomacy.country_surrendered.connect(economy.on_surrender)
	# The diplomacy and economy windows, and buttons for them in the top bar.
	# Both hang from the middle of the top bar.
	for pair: Array in [[diplomacy_panel, 860.0], [economy_panel, 960.0], [production_panel, 860.0],
			[research_panel, 1560.0]]:
		var panel: PanelContainer = pair[0]
		var width: float = pair[1]
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
		panel.offset_left = -width / 2.0
		panel.offset_right = width / 2.0
		panel.offset_top = 56.0
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		$UI.add_child(panel)
	economy_panel.place_requested.connect(start_placing)
	production_panel.place_requested.connect(start_placing)
	research_panel.place_requested.connect(start_placing)
	production_panel.research_requested.connect(_toggle_research)
	production_panel.show_requested.connect(func(at: Vector2) -> void:
			production_panel.visible = false
			camera.set_zoom_level(maxf(camera.zoom_level(), 1.8))
			camera.go_to(at))
	economy_panel.population_map_requested.connect(func() -> void:
			economy_panel.visible = false
			toggle_population())
	economy_panel.show_requested.connect(func(at: Vector2) -> void:
			economy_panel.visible = false
			camera.set_zoom_level(maxf(camera.zoom_level(), 1.8))
			camera.go_to(at))
	var row := $UI/TopBar/Row
	treasury_button.flat = true
	treasury_button.focus_mode = Control.FOCUS_NONE
	treasury_button.tooltip_text = "Treasury, budget per day, approval and people (E opens the economy)"
	treasury_button.add_theme_font_size_override("font_size", 17)
	treasury_button.pressed.connect(economy_panel.toggle)
	row.add_child(treasury_button)
	row.move_child(treasury_button, status_label.get_index() + 1)
	for pair: Array in [["Economy", economy_panel.toggle, "Budget, taxes, goods and building (E)"],
			["Production", _toggle_production, "Train new units (B)"],
			["Research", _toggle_research, "New technologies and units (R)"],
			["Diplomacy", diplomacy_panel.toggle, "Relations, war and peace (G)"]]:
		var button := Button.new()
		button.text = pair[0]
		button.tooltip_text = pair[2]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(pair[1])
		row.add_child(button)
		row.move_child(button, treasury_button.get_index() + 1)
		if pair[0] == "Research":
			research_button = button
	# The start screen: a column on the left, the map on the right.
	start_screen.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	start_screen.offset_top = 40.0  # below the top bar
	start_screen.custom_minimum_size = Vector2(560, 0)
	start_screen.visible = false
	$UI.add_child(start_screen)
	start_screen.picked.connect(_focus_country)
	start_screen.chosen.connect(func(country_id: int, start_id: String) -> void:
			# A later start takes a second or two: say so first.
			start_screen.visible = false
			loading_label.text = "Preparing %s…" % Starts.find(start_id).name
			loading_label.visible = true
			await get_tree().process_frame
			await get_tree().process_frame
			loading_label.visible = false
			begin(country_id, start_id))
	map_filter.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	map_filter.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	map_filter.grow_vertical = Control.GROW_DIRECTION_BEGIN
	map_filter.offset_left = -12.0
	map_filter.offset_right = -12.0
	map_filter.offset_top = -42.0
	map_filter.offset_bottom = -42.0
	$UI.add_child(map_filter)
	$UI.move_child(map_filter, 0)  # under the windows
	map_filter.mode_picked.connect(set_map_mode)
	map_filter.fog.toggled.connect(func(on: bool) -> void: map_view.set_fog(on))
	map_filter.grid_changed.connect(func(on: bool, strength: float) -> void:
			map_view.set_grid(strength if on else 0.0))
	# Supply and people colour the same land: one at a time.
	map_filter.supply.toggled.connect(func(on: bool) -> void:
			supply_layer.set_shown(on)
			if on:
				map_filter.people.button_pressed = false)
	map_filter.people.toggled.connect(func(on: bool) -> void:
			population_layer.set_shown(on)
			if on:
				map_filter.supply.button_pressed = false
				message_log.add("Where people live: pale yellow is empty land, dark red a town. P hides it.", TONES[""]))
	fps_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	fps_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	fps_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	fps_label.offset_right = -16.0
	fps_label.offset_bottom = -116.0
	$UI.add_child(fps_label)
	$UI.move_child(fps_label, 0)  # under the windows
	$UI.add_child(unit_tip)
	forces_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	forces_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	forces_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	forces_bar.offset_bottom = -42.0
	forces_bar.offset_top = -42.0
	forces_bar.visible = false
	$UI.add_child(forces_bar)
	$UI.move_child(forces_bar, 0)  # under the windows
	forces_bar.stance_picked.connect(_set_stance)
	forces_bar.alert_picked.connect(func() -> void:
			army_ai.alerts.hand_back(selected)
			forces_bar.refresh())
	alert_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	alert_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	alert_panel.offset_left = 12.0
	alert_panel.offset_top = -56.0
	alert_panel.offset_bottom = -56.0
	alert_panel.visible = false
	$UI.add_child(alert_panel)
	$UI.move_child(alert_panel, 0)  # under the windows
	alert_panel.level_picked.connect(_set_alert)
	alert_panel.hand_back_pressed.connect(func() -> void:
			army_ai.alerts.hand_back(army_ai.alerts.by_hand())
			forces_bar.refresh())
	forces_bar.picked.connect(func(units: Array[Unit], adding: bool) -> void:
			stop_placing()
			_select(_joined(selected, units) if adding else units))
	var box_style := StyleBoxFlat.new()
	box_style.bg_color = Color(0.5, 0.85, 1.0, 0.12)
	box_style.border_color = Color(0.5, 0.85, 1.0, 0.9)
	box_style.set_border_width_all(1)
	selection_box.add_theme_stylebox_override("panel", box_style)
	selection_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_box.visible = false
	$UI.add_child(selection_box)
	menu_button.text = "Menu"
	menu_button.tooltip_text = "Save, load, settings and quit (Esc)"
	menu_button.focus_mode = Control.FOCUS_NONE
	menu_button.pressed.connect(menu.open)
	row.add_child(menu_button)
	$UI.add_child(menu)
	menu.why_not = func(header: Dictionary) -> String: return SaveGame.why_not(header, _parts())
	menu.opened.connect(_on_menu_opened)
	menu.closed.connect(_on_menu_closed)
	menu.save_requested.connect(func(title: String) -> void:
			var failed := save_game(title)
			if failed != "":
				menu.say("The game could not be saved: %s." % failed, TONES.bad)
			else:
				menu.close())
	menu.load_requested.connect(load_game)
	menu.leave_requested.connect(func() -> void:
			if _autosave():
				_restart())
	menu.quit_requested.connect(func() -> void:
			if _autosave():
				get_tree().quit())
	start_screen.continue_requested.connect(load_game)
	start_screen.load_requested.connect(func() -> void: menu.open("load", true))
	start_screen.settings_requested.connect(func() -> void: menu.open("settings", true))
	start_screen.quit_requested.connect(func() -> void: get_tree().quit())
	camera.zoom_changed.connect(_on_zoom_changed)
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
	if not choosing and not GameClock.paused and GameSettings.autosave_minutes > 0:
		_since_save += delta
		if _since_save >= GameSettings.autosave_minutes * 60.0:
			_autosave()
	# The fog follows the player's units a few times a second.
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		_fog_timer = 0.1
		var idle: bool = not choosing and economy.of(player).research_queue.is_empty()
		research_button.modulate = Color(1.0, 0.8, 0.35) if idle else Color.WHITE
		map_view.set_sensors(army.sight_circles(player))


func _on_speed_changed(_speed: int, _paused: bool) -> void:
	_update_status()


## One fixed step of time: every part of the game takes its turn.
func _on_sim_step(dt: float) -> void:
	if not _map_shown:
		return
	# At high speed one frame can be hours of game time: units should not have
	# to wait for the next one before they get their route.
	_route_timer += dt
	if _route_timer >= 0.5:
		_route_timer = 0.0
		army.collect_routes()
	army.step(dt)
	combat.step(dt)
	army_ai.step(dt)
	diplomacy.step(dt)
	economy.step(dt)
	supply.step(dt)
	works.step(dt)


## Closing the game, or another one takes its place: let the work on other
## threads finish first, or the program can hang instead of closing.
func _exit_tree() -> void:
	GameClock.speed_changed.disconnect(_on_speed_changed)
	GameClock.sim_step.disconnect(_on_sim_step)
	army.pathfinder.wait_all()
	army.take_new_ports(true)
	supply.finish()
	combat.finish()


## The window is being closed: keep the game.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _map_shown and not choosing:
		_autosave()


func _on_map_ready() -> void:
	var started := Time.get_ticks_msec()
	politics.setup(world)
	var countries_seconds := (Time.get_ticks_msec() - started) / 1000.0
	started = Time.get_ticks_msec()
	army.setup(world, politics)
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	army_ai.setup(politics, army, combat)
	economy.setup(world, politics, army)
	works.setup(politics, army, economy)
	supply.setup(politics, army, economy)
	combat.supply = supply
	combat.economy = economy
	army.air.setup(politics, army, combat, economy)
	if not SaveGame.to_load.is_empty():
		# A saved game replaces the new one that was just set up, before
		# anything is drawn.
		_loading = SaveGame.to_load.header
		SaveGame.new(_parts()).unpack(SaveGame.to_load.state)
		SaveGame.to_load = {}
	menu.politics = politics
	diplomacy_panel.politics = politics
	diplomacy_panel.army = army
	diplomacy_panel.diplomacy = diplomacy
	var army_seconds := (Time.get_ticks_msec() - started) / 1000.0
	loading_label.visible = false
	map_view.show_world(world, politics, army)
	map_view.units.combat = combat
	map_view.units.economy = economy
	var rating := Rating.new(army)
	map_view.units.rating = rating
	unit_tip.rating = rating
	selection_panel.rating = rating
	economy.installation_ready.connect(func(f: Facility, u: Unit) -> void:
			if selection_panel.shown_facility() == f:
				_select([u] as Array[Unit]))
	facilities.economy = economy
	facilities.politics = politics
	map_view.add_child(facilities)
	var sheet := MapSheet.new(economy.kinds.keys())
	facilities.set_sheet(sheet)
	map_view.political.set_sheet(sheet)
	map_view.add_child(sheet)
	map_view.move_child(facilities, map_view.units.get_index())  # under the units
	supply_layer.setup(supply, army)
	map_view.add_child(supply_layer)
	map_view.move_child(supply_layer, map_view.labels.get_index())
	population_layer.setup(economy.people, politics)
	map_view.add_child(population_layer)
	map_view.move_child(population_layer, supply_layer.get_index())
	map_view.political.people = economy.people
	forces_bar.army = army
	forces_bar.politics = politics
	alert_panel.army = army
	alert_panel.politics = politics
	alert_panel.alerts = army_ai.alerts
	alert_panel.economy = economy
	unit_tip.army = army
	unit_tip.politics = politics
	unit_tip.panel = selection_panel
	planner.works = works
	planner.politics = politics
	planner.army = army
	map_view.add_child(planner)
	map_view.move_child(planner, facilities.get_index())
	selection_panel.army = army
	selection_panel.politics = politics
	selection_panel.economy = economy
	selection_panel.supply = supply
	economy_panel.economy = economy
	economy_panel.politics = politics
	economy_panel.army = army
	economy_panel.works = works
	economy.research.learned.connect(func(side: int, _id: String) -> void:
			if side == player:
				economy_panel.rebuild())
	production_panel.economy = economy
	production_panel.politics = politics
	production_panel.army = army
	research_panel.economy = economy
	research_panel.politics = politics
	research_panel.army = army
	start_screen.politics = politics
	start_screen.army = army
	start_screen.economy = economy
	start_screen.world = world
	set_player(player)
	_on_zoom_changed(camera.zoom_level())
	print("Map ready in %.1f s (%s) %s, countries %.2f s, army, roads and economy %.2f s" % [
			world.seconds_taken(), "loaded from cache" if world.loaded_from_cache else "built",
			world.timings, countries_seconds, army_seconds])
	# "--player=N" skips the start screen (for tests and screenshots), and
	# "--start=1939" begins at that date.
	var chosen := 0
	var start_id := "1900"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--player="):
			chosen = arg.trim_prefix("--player=").to_int()
		elif arg.begins_with("--start="):
			start_id = arg.trim_prefix("--start=")
	if not _loading.is_empty():
		_go_on(_loading)
	elif chosen > 0:
		begin(chosen, start_id)
	else:
		_show_start_screen()


## The start screen: the clock is locked, the map shows the countries.
func _show_start_screen() -> void:
	choosing = true
	GameClock.locked = true
	GameClock.set_paused(true)
	set_map_mode(1)
	message_log.visible = false
	forces_bar.visible = false
	alert_panel.visible = false
	map_filter.visible = false
	menu_button.visible = false  # the start screen has its own buttons
	for header in SaveGame.list():
		if SaveGame.why_not(header, _parts()) == "":
			start_screen.newest = header
			break
	start_screen.setup()
	start_screen.visible = true


## The player picked a country and a date (an id from data/starts.json) on the
## start screen, or with --player=N and --start=1939.
func begin(country_id: int, start_id := "1900") -> void:
	var start := Starts.find(start_id)
	if start.is_empty():
		push_error("There is no start \"%s\" in data/starts.json" % start_id)
		start = Starts.find("1900")
	_preparing = true
	army.player = country_id
	Starts.apply(start, _parts())
	_preparing = false
	GameClock.start_on(Starts.unix_time(start))
	_start_playing(country_id)
	set_map_mode(0)
	army_ai.alerts.assign(country_id)
	_focus_country(country_id)
	camera.set_zoom_level(maxf(camera.zoom_level(), 0.9))
	var c := politics.countries[country_id]
	message_log.add("You lead %s. It is %s. %s" % [c.name, StartScreen.date_text(start), start.text],
			TONES.warn if start.get("war", false) else TONES.good)
	message_log.add("Your units stand on blue, enemies on red. Right-click: march · Shift+drag: select a group · H: halt", TONES[""])
	message_log.add("Double-click a unit: all of that type · V: supply map · P: population map", TONES[""])
	message_log.add("Your army is on low alert: most units wait in reserve. The buttons at the bottom left send them to the border, or to attack.", TONES[""])
	message_log.add("E: economy and building · B: train units · R: research · G: diplomacy · Space: pause · 1-8: speed", TONES[""])
	message_log.add("Your research centres have nothing to do yet: press R and pick a technology, or tick Auto research.", TONES.warn)
	_apply_view_argument()
	GameClock.set_paused(false)


## From the start screen (or a loaded file) to the game.
func _start_playing(country_id: int) -> void:
	choosing = false
	start_screen.visible = false
	message_log.visible = true
	forces_bar.visible = true
	alert_panel.visible = true
	map_filter.visible = true
	menu_button.visible = true
	GameClock.locked = false
	set_player(country_id)


# ---------------------------------------------------------------- saving and loading

## The parts of the game that SaveGame writes down.
func _parts() -> Dictionary:
	return {"world": world, "politics": politics, "army": army, "combat": combat,
			"diplomacy": diplomacy, "army_ai": army_ai, "economy": economy, "supply": supply, "works": works}


## Save the game under a name. Returns "" or what went wrong.
func save_game(title: String) -> String:
	var failed := _write_save(SaveGame.path_for(title), title, false)
	if failed == "":
		message_log.add("Game saved: %s" % title, TONES.good)
	return failed


## Save by itself, over the oldest automatic save. False if that failed.
func _autosave() -> bool:
	var failed := _write_save(SaveGame.autosave_path(), SaveGame.AUTOSAVE_NAME, true)
	if failed != "":
		var text := "The game could not be saved: %s." % failed
		message_log.add(text, TONES.bad)
		menu.say(text, TONES.bad)
	return failed == ""


func _write_save(path: String, title: String, auto: bool) -> String:
	if path == "":
		return "it needs a name"
	_since_save = 0.0
	var header := {"title": title, "auto": auto, "saved_at": Time.get_unix_time_from_system(),
			"country": player, "country_name": politics.countries[player].name, "date": GameClock.date_text(),
			"sim_time": GameClock.sim_time, "speed": GameClock.speed,
			"camera": camera.position, "zoom": camera.zoom_level(), "mode": map_view.mode}
	header.merge(SaveGame.contents(_parts()))
	return SaveGame.write(path, header, SaveGame.new(_parts()).pack())


## Load a saved game: start the whole scene again and fill it in.
func load_game(header: Dictionary) -> void:
	var refused := SaveGame.why_not(header, _parts())
	var state := SaveGame.read_state(header.path) if refused == "" else {}
	if state.is_empty():
		menu.open("load", choosing)
		menu.say(refused if refused != "" else "This file is damaged and cannot be loaded.", TONES.bad)
		return
	SaveGame.to_load = {"header": header, "state": state}
	_restart()


## Go on with the game that was just loaded.
func _go_on(header: Dictionary) -> void:
	GameClock.start_at(header.sim_time)
	_start_playing(header.country)
	set_map_mode(header.mode)
	camera.set_zoom_level(header.zoom)
	camera.go_to(header.camera)
	GameClock.set_speed(header.speed)
	GameClock.set_paused(true)
	message_log.add("%s, %s. The game is paused: press Space to go on." % [header.country_name, header.date], TONES.good)


## Leave this game and set up a new one: for the start screen, or for
## SaveGame.to_load.
func _restart() -> void:
	GameClock.locked = true
	GameClock.set_paused(true)
	loading_label.text = "Loading…"
	loading_label.visible = true
	menu.visible = false
	# Not in the middle of a button's own signal.
	_replace.call_deferred()


func _replace() -> void:
	var tree := get_tree()
	var saver := SaveGame.new(_parts())
	get_parent().remove_child(self)
	saver.let_go()
	var fresh: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(fresh)
	tree.current_scene = fresh
	queue_free()


## The clock stands still behind the menu, and its keys do nothing.
func _on_menu_opened() -> void:
	_was_paused = GameClock.paused
	GameClock.set_paused(true)
	GameClock.locked = true
	camera.frozen = true
	menu.suggested = "%s, %s" % [politics.countries[player].name, GameClock.date_text().get_slice(" · ", 0)]


func _on_menu_closed() -> void:
	GameClock.locked = choosing
	GameClock.set_paused(_was_paused)
	camera.frozen = false


## Move the camera to a country's capital (zoomed out a little on the start
## screen, so the whole country shows next to the list).
func _focus_country(country_id: int) -> void:
	var c := politics.countries[country_id]
	if choosing:
		camera.set_zoom_level(0.5)
		# Keep the country clear of the start screen on the left.
		camera.go_to(c.capital_position - Vector2(start_screen.size.x * 0.5 / camera.zoom_level(), 0))
	else:
		camera.go_to(c.capital_position)


## Start placing a building, or planning a line for "rail" and "road" (from
## the Build tab of the economy window).
func start_placing(kind: String) -> void:
	_select([])
	stop_placing()
	if kind == "rail" or kind == "road":
		planner.start(kind == "rail")
		message_log.add("Planning a %s: click where it starts, then where it ends. Right-click or Esc to go back." %
				("railway" if kind == "rail" else "road"), TONES[""])
		return
	facilities.start_placing(kind)
	if camera.zoom_level() < 0.9:
		camera.set_zoom_level(0.9)
	message_log.add("Placing a %s: click a green hex. Right-click or Esc to cancel." %
			String(economy.kinds[kind].name).to_lower(), TONES[""])


func stop_placing() -> void:
	facilities.stop_placing()
	planner.stop()


func _place_at(at: Vector2, keep_placing: bool) -> void:
	if planner.active:
		var why := planner.click(at, keep_placing)
		if why != "":
			message_log.add(why, TONES.warn)
		return
	var kind := facilities.placing
	var refused := economy.build(player, kind, HexGrid.hex_at(at.x, at.y))
	if refused != "":
		message_log.add(refused, TONES.warn)
		return
	if keep_placing and economy.of(player).treasury >= economy.price_of(player, kind):
		facilities.refresh_placing()
	else:
		facilities.stop_placing()


## Developer options for screenshots. Run Godot with, for example:
##   -- --view=1700,1150,2    start the camera at x, y (km) and zoom 2
##   -- --mode=1              start in map mode 1 (political)
##   -- --player=3            play as country 3 (skips the start screen)
##   -- --start=1939          begin at that date (an id from data/starts.json)
##   -- --order=900,1300      select the player's first infantry and send it there
##   -- --war=2               the player declares war on country 2
##   -- --supply              show the supply map
##   -- --people              show the population map
##   -- --grid                show the map grid
##   -- --years=3             let people move for so many years first
##   -- --select              select all the player's infantry
##   -- --speed=10            start at 10× speed
##   -- --attack              the player's field units march on the nearest enemies
##   -- --diplomacy           open the diplomacy window
##   -- --economy=2           open the economy window on tab 2 (0 to 4)
##   -- --production          open the production window
##   -- --research=1          open the research window on tab 1 (0 or 1)
##   -- --alert=2             ground forces on this alert level (-1 to 3)
##   -- --air=3              an airfield near the capital with aircraft of era 3 (1 to 7),
##                            and the same for the country of --war
##   -- --place=farm          start placing a farm (or rail, or road)
##   -- --line=rail,1460,950,1500,700   build a railway between two places (x, y in km)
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
							or Globe.distance(q.position, u.position) < Globe.distance(nearest.position, u.position)):
						nearest = q
				if nearest != null:
					army.order_move(u, nearest.position)
		elif arg == "--supply":
			map_filter.supply.button_pressed = true
		elif arg.begins_with("--grid"):
			map_filter.grid.button_pressed = true
		elif arg == "--people":
			toggle_population()
		elif arg.begins_with("--years="):
			for h in arg.trim_prefix("--years=").to_int() * 365 * 24:
				economy.people.hour_passed()
		elif arg == "--select":
			for u in army.units:
				if u.side == player and u.kind == "infantry":
					_select(ForcesBar.same_model(army, u))
					break
		elif arg == "--diplomacy":
			diplomacy_panel.toggle()
		elif arg.begins_with("--economy"):
			economy_panel.toggle()
			economy_panel.refresh()
			economy_panel._tabs.current_tab = arg.trim_prefix("--economy=").to_int() if "=" in arg else 0
		elif arg == "--production":
			_toggle_production()
		elif arg.begins_with("--research"):
			_toggle_research()
			research_panel._tabs.current_tab = arg.trim_prefix("--research=").to_int() if "=" in arg else 0
		elif arg.begins_with("--alert="):
			_set_alert("land", arg.trim_prefix("--alert=").to_int() as Alerts.Level)
		elif arg.begins_with("--air="):
			for id: int in [player] + diplomacy.enemies_of(player):
				_give_aircraft(id, arg.trim_prefix("--air=").to_int())
		elif arg.begins_with("--place="):
			start_placing(arg.trim_prefix("--place="))
		elif arg.begins_with("--line="):
			var line := arg.trim_prefix("--line=").split(",")
			var why := works.start(player, works.snap(Vector2(line[1].to_float(), line[2].to_float()), player),
					works.snap(Vector2(line[3].to_float(), line[4].to_float()), player), line[0] == "rail")
			if why != "":
				message_log.add(why, TONES.warn)
		elif arg.begins_with("--speed="):
			GameClock.set_speed(arg.trim_prefix("--speed=").to_int())
		elif arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split(",")
			if parts.size() == 3:
				camera.go_to(Vector2(parts[0].to_float(), parts[1].to_float()))
				camera.set_zoom_level(parts[2].to_float())
		elif arg.begins_with("--mode="):
			set_map_mode(arg.trim_prefix("--mode=").to_int())
		elif arg.begins_with("--order="):
			var xy := arg.trim_prefix("--order=").split(",")
			for u in army.units:
				if u.side == player and u.kind == "infantry":
					_select([u])
					_order_move(Vector2(xy[0].to_float(), xy[1].to_float()))
					break


## For the developer option --air: an airfield, and one unit of each line.
func _give_aircraft(side: int, era: int) -> void:
	if not economy.build_somewhere(side, "airfield"):
		return
	var f: Facility = economy.production.places(side, "air")[-1]
	f.done = true
	for kind in economy.production.unit_kinds("air"):
		if economy.production.era_of(kind) == era:
			army.add_unit(kind, side, f.position).base = f
	army_ai.alerts.assign(side)
	if side == player:
		_select(army.units.filter(func(u: Unit) -> bool: return u.base == f))
		camera.go_to(f.position)


## Switch the map mode: 0 terrain, 1 political, 2 elevation, 3 resources.
func set_map_mode(mode: int) -> void:
	map_view.set_mode(mode as MapView.Mode)
	legend.set_mode(mode as MapView.Mode)
	map_filter.show_mode(mode)


## Play as a country: the fog of war follows its cities and units.
func set_player(country_id: int) -> void:
	player = country_id
	army.player = country_id
	army.update_visibility()
	map_view.set_player(country_id)
	map_view.set_sensors(army.sight_circles(country_id))
	facilities.player = country_id
	if supply_layer.visible:
		supply_layer.refresh()
	stop_placing()
	_select([])
	diplomacy_panel.refresh()
	economy_panel.refresh()
	production_panel.refresh()
	research_panel.refresh()


## Change the selection and show it in the panel and on the map.
func _select(units: Array[Unit]) -> void:
	selected = units
	map_view.units.selected = units
	selection_panel.show_units(units)
	if forces_bar.army != null:
		forces_bar.show_selection(units)


## Left-click: select the unit under the mouse (Shift adds to the selection),
## or show a city or a building, or clear the selection. With `all_of_type`
## (a double-click, or Ctrl+click), select every unit of the same type.
func _click(at: Vector2, adding: bool, all_of_type := false) -> void:
	if choosing:
		# On the start screen, clicking a country picks it.
		var country := politics.country_at(HexGrid.hex_at(at.x, at.y))
		if country:
			start_screen.choose(country.id)
		return
	if facilities.placing != "" or planner.active:
		_place_at(at, adding)
		return
	var stack := map_view.units.stack_near(at)
	var again: Facility = selection_panel.shown_facility()  # clicking it a second time opens it
	if not stack.is_empty():
		var under := facilities.facility_near(at)
		if under == null or adding or all_of_type or not _means_building(at, under, stack):
			_click_stack(stack, adding, all_of_type)
			return
		_select([])
		_show_building(under, again)
		return
	var city := politics.city_at(HexGrid.hex_at(at.x, at.y))
	if city == null:
		# Cities are small; also look one hex around.
		for c in politics.cities:
			if Globe.distance(c.position, at) < 12.0 / camera.zoom_level() + 5.0:
				city = c
	_select([])
	if city:
		selection_panel.show_city(city)
		return
	var f := facilities.facility_near(at)
	if f:
		_show_building(f, again)
		return
	for p in economy.people.places:
		if p.city == null and camera.zoom_level() >= 1.4 and p.people() >= economy.people.data.village \
				and Globe.distance(p.position, at) < 10.0 / camera.zoom_level():
			selection_panel.show_village(p)
			return


## Show a building; a second click on one of the player's that trains units
## opens its window (`again`: the building shown before this click).
func _show_building(f: Facility, again: Facility) -> void:
	if f == again and f.owner == player and economy.production.domain_of(f) != "":
		production_panel.open_at(f)
	selection_panel.show_facility(f)


## Units stand on or beside a building. Is the click meant for the building? Yes
## if it is the nearest to the mouse, or if the units have had their turn: a
## click on them selects them, and further
## clicks go through them and then on to the building.
func _means_building(at: Vector2, f: Facility, stack: Array[Unit]) -> bool:
	if Globe.distance(f.position, at) < Globe.distance(map_view.units.drawn_at(stack[0]), at):
		return true
	return selected.size() == 1 and selected[0] == stack[-1]


## A click on a picture of one or more units. The first click selects them
## all; further clicks go through the units of a stack one by one, and then
## back to all of them.
func _click_stack(stack: Array[Unit], adding: bool, all_of_type: bool) -> void:
	var u := stack[0]
	if all_of_type and u.side == player and u.mobile:
		if selected.size() == 1 and selected[0] in stack:
			u = selected[0]
		_select(_joined(selected if adding else ([] as Array[Unit]), ForcesBar.same_model(army, u)))
	elif adding:
		var list := _joined(selected, stack)
		if list.size() == selected.size():  # they were all in it: take them out
			var out := {}
			for q in stack:
				out[q] = true
			list = selected.filter(func(q: Unit) -> bool: return not out.has(q))
		_select(list)
	else:
		var one := stack.find(selected[0]) if selected.size() == 1 else -1
		var all := selected.size() == stack.size() and _joined(selected, stack).size() == stack.size()
		if stack.size() > 1 and all:
			_select([u] as Array[Unit])
		elif one >= 0 and one + 1 < stack.size():
			_select([stack[one + 1]] as Array[Unit])
		else:
			_select(stack.duplicate())


## Two lists of units as one, each unit once.
func _joined(a: Array[Unit], b: Array[Unit]) -> Array[Unit]:
	var out := a.duplicate()
	var there := {}
	for u in a:
		there[u] = true
	for u in b:
		if not there.has(u):
			out.append(u)
	return out


## Right-click: send the player's selected units there. On an enemy unit
## the player can see, attack it; on an enemy city, march on it. With Shift,
## the units go there after the march they are on. On another unit of the
## player: go and stand with it.
func _order_move(at: Vector2, later := false) -> void:
	if choosing:
		return
	if planner.active:
		planner.back()
		return
	if facilities.placing != "":
		facilities.stop_placing()  # right-click cancels placing
		return
	var mine := selected.filter(func(u: Unit) -> bool: return u.side == player and u.mobile)
	if mine.is_empty():
		if not selected.is_empty():
			message_log.add("Select one of your own field units to give orders.", TONES.warn)
		return
	var wings := mine.filter(func(u: Unit) -> bool: return u.domain == "air")
	if not wings.is_empty() and _order_at_building(wings, at):
		mine = mine.filter(func(u: Unit) -> bool: return u.domain != "air")
		if mine.is_empty():
			return
	var enemy := map_view.units.unit_near(at)
	if enemy != null and enemy.side == player:
		if enemy not in mine:
			# Its picture is drawn on its hex, not just where it really is.
			at = enemy.destination if enemy.is_moving() and enemy.target == null else enemy.position
		enemy = null
	if enemy == null:
		var why := army.order_group(mine, at, later)
		if why != "":
			message_log.add(why, TONES.warn)
		return
	var sent := 0
	for u: Unit in mine:
		var refused := army.order_attack(u, enemy) if u.fights() or u.domain == "air" else army.order_move(u, enemy.last_seen)
		if refused != "":
			message_log.add(refused, TONES.warn)
			return
		sent += 1
	if sent > 0:
		message_log.add("%d unit%s ordered to attack the %s %s." % [sent, "" if sent == 1 else "s",
				politics.countries[enemy.side].name, enemy.name], TONES[""])


## Right-click with aircraft on a building: bomb an enemy one, or move to an
## airfield of the player's. False if there is no such building there, or an
## enemy unit is nearer.
func _order_at_building(wings: Array, at: Vector2) -> bool:
	var f := facilities.facility_near(at)
	if f == null or (f.owner == player and economy.production.domain_of(f) != "air") \
			or (f.owner != player and not politics.at_war(player, f.owner)):
		return false
	var other := map_view.units.unit_near(at)
	if other != null and other.side != player:
		return false
	var sent := 0
	for u: Unit in wings:
		var refused := army.air.order_ferry(u, f) if f.owner == player else army.air.order_bomb(u, f)
		if refused == "":
			sent += 1
		else:
			message_log.add(refused, TONES.warn)
	if sent > 0:
		message_log.add(("%d aircraft unit%s to %s." if f.owner == player else "%d aircraft unit%s ordered to bomb %s.") % [
				sent, "" if sent == 1 else "s", f.name], TONES[""])
	return true


## H: the selected units stop where they are, and stay there (the Hold
## stance), or they would march off again by themselves.
func _halt_selected() -> void:
	var halted := false
	for u in selected:
		if u.side == player and u.mobile:
			u.target = null
			army.halt(u)
			u.player_order = false
			halted = true
	if halted:
		army_ai.set_stance(selected, Unit.Stance.HOLD)
		message_log.add("Called home. They stay at their airfield until you order them, or set them to Defend or Attack." \
				if selected.all(func(u: Unit) -> bool: return u.domain == "air") else "Halted. They now hold until you order them, or set them to Defend, Attack or Reserve.", TONES[""])


## B: the window to train new units.
func _toggle_production() -> void:
	if choosing:
		return
	economy_panel.visible = false
	diplomacy_panel.visible = false
	research_panel.visible = false
	production_panel.toggle()


## R: the research window.
func _toggle_research() -> void:
	if choosing:
		return
	economy_panel.visible = false
	diplomacy_panel.visible = false
	production_panel.visible = false
	research_panel.toggle()


## P: show or hide where the people live.
func toggle_population() -> void:
	map_filter.people.button_pressed = not map_filter.people.button_pressed


## T: the next stance for the selected units (Hold, Defend, Attack, Reserve).
func _next_stance() -> void:
	if selected.any(func(u: Unit) -> bool: return u.side == player and u.mobile):
		_set_stance(((forces_bar.shared_stance() + 1) % ForcesBar.STANCES.size()) as Unit.Stance)


func _set_stance(stance: Unit.Stance) -> void:
	army_ai.set_stance(selected, stance)
	forces_bar.refresh()
	var flyers: bool = selected.all(func(u: Unit) -> bool: return u.domain == "air")
	message_log.add("%s: %s" % [ForcesBar.STANCES[stance][1],
			ForcesBar.AIR_STANCES[stance] if flyers else ForcesBar.STANCES[stance][2]], TONES[""])


## A button of the alert panel.
func _set_alert(domain: String, level: Alerts.Level) -> void:
	army_ai.alerts.set_level(player, domain, level)
	economy.work_out_budget(player)
	forces_bar.refresh()
	message_log.add("%s alert: %s" % [AlertPanel.level_name(level), AlertPanel.meaning(domain, level)], TONES[""])


## Select the player's field units inside a box on the screen (in pixels).
func _select_box(box: Rect2) -> void:
	var to_map := get_viewport().get_canvas_transform().affine_inverse()
	_select(map_view.units.own_units_in(to_map * box))


func _on_unit_removed(u: Unit) -> void:
	if u in selected:
		var list := selected.duplicate()
		list.erase(u)
		_select(list)


func _unhandled_input(event: InputEvent) -> void:
	if not _map_shown:
		return
	if menu.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			menu.back()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var at := _mouse_on_map()
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# Shift + drag draws a box around units to select them.
			_double_click = mb.double_click
			_box_from = mb.position if mb.shift_pressed and not choosing and facilities.placing == "" and not planner.active else Vector2.INF
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if selection_box.visible:
				selection_box.visible = false
				_select_box(Rect2(_box_from, mb.position - _box_from).abs())
			elif not camera.last_release_was_drag:
				_click(at, mb.shift_pressed, _double_click or mb.ctrl_pressed)
			_box_from = Vector2.INF
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_order_move(at, mb.shift_pressed)
	if event is InputEventMouseMotion:
		if facilities.placing != "":
			facilities.set_hover(_mouse_on_map())
		if planner.active:
			planner.set_hover(_mouse_on_map())
		var to := (event as InputEventMouseMotion).position
		if _box_from != Vector2.INF and (selection_box.visible or to.distance_to(_box_from) > 6.0):
			var box := Rect2(_box_from, to - _box_from).abs()
			selection_box.position = box.position
			selection_box.size = box.size
			selection_box.visible = true
	if event is InputEventKey and event.pressed and not event.is_echo() and not choosing:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE:
				if planner.active:
					planner.back()
				elif facilities.placing != "":
					facilities.stop_placing()
				elif research_panel.visible:
					research_panel.visible = false
				elif production_panel.visible:
					production_panel.visible = false
				elif economy_panel.visible:
					economy_panel.visible = false
				elif diplomacy_panel.visible:
					diplomacy_panel.visible = false
				elif not selected.is_empty() or selection_panel.visible:
					_select([])
				else:
					menu.open()
			KEY_S:
				if (event as InputEventKey).ctrl_pressed:
					var failed := save_game("Quick save")
					if failed != "":
						message_log.add("The game could not be saved: %s." % failed, TONES.bad)
			KEY_H:
				_halt_selected()
			KEY_T:
				_next_stance()
			KEY_V:
				map_filter.supply.button_pressed = not map_filter.supply.button_pressed
			KEY_M:
				map_filter.grid.button_pressed = not map_filter.grid.button_pressed
			KEY_A:
				if (event as InputEventKey).ctrl_pressed:
					var all: Array[Unit] = army.of_side(player).filter(func(u: Unit) -> bool: return u.mobile)
					_select(all)
			KEY_P:
				toggle_population()
			KEY_G:
				diplomacy_panel.toggle()
			KEY_E:
				production_panel.visible = false
				research_panel.visible = false
				economy_panel.toggle()
			KEY_B:
				_toggle_production()
			KEY_R:
				_toggle_research()
	var actions := ["map_terrain", "map_political", "map_elevation", "map_resources"]
	for i in actions.size():
		if event.is_action_pressed(actions[i]):
			set_map_mode(i)
	if event is InputEventKey and event.pressed and not event.is_echo() and event.keycode == KEY_F10:
		GameSettings.set_show_fps(not GameSettings.show_fps)
	if event.is_action_pressed("toggle_fog"):
		map_filter.fog.button_pressed = not map_filter.fog.button_pressed


func _on_zoom_changed(zoom: float) -> void:
	map_view.set_zoom(zoom)
	scale_bar.set_zoom(zoom)
	facilities.set_zoom(zoom)
	planner.set_zoom(zoom)


func _update_status() -> void:
	var speed_text := "PAUSED" if GameClock.paused else "%d×" % GameClock.speed
	if not GameClock.paused and GameClock.speed > GameClock.SURE_SPEED and GameClock.real_speed < GameClock.speed * 0.9:
		# The computer cannot keep up: say how fast it really goes.
		speed_text = "%d× of %d×" % [roundi(GameClock.real_speed / 10.0) * 10, GameClock.speed]
	status_label.text = "%s     Speed: %s" % [GameClock.date_text(), speed_text]
	if _map_shown and not choosing:
		var e := economy.of(player)
		var births := economy.people.growth_rate(player) * e.population * 1.0e6 / 365.0
		treasury_button.text = "%s  (%s%s/day)  ·  Approval %d%%  ·  %s people (%s%s/day)" % [
				CountryEconomy.money(e.treasury), "+" if e.net > 0.05 else "", CountryEconomy.money(e.net), roundi(e.approval),
				Population.text(e.population * 1.0e6), "+" if births >= 0.0 else "−", Population.text(absf(births))]
	else:
		treasury_button.text = ""


## The map point under the mouse, in km (x between 0 and 5,120, also when the
## view has gone around the world).
func _mouse_on_map() -> Vector2:
	return Globe.wrap(map_view.get_global_mouse_position())


## Show what is under the mouse: city, country, terrain, height, resources,
## hex and position.
func _update_hover() -> void:
	var p := _mouse_on_map()
	# Details of the units under the mouse (not through a window or a button).
	var over_map := get_viewport().gui_get_hovered_control() == null and not choosing \
			and not camera.is_dragging() and facilities.placing == "" and not planner.active
	unit_tip.selected = map_view.units.selected
	unit_tip.show_units(map_view.units.stack_near(p) if over_map else ([] as Array[Unit]),
			get_viewport().get_mouse_position())
	if p.y < 0 or p.y > WorldMap.HEIGHT_KM:
		hover_label.text = ""
		return
	var parts := PackedStringArray()
	var hex := HexGrid.hex_at(p.x, p.y)
	var city := politics.city_at(hex)
	if city:
		parts.append("%s%s (%s people)" % [city.name, ", capital" if city.is_capital else "",
				Population.text(city.population * 1.0e6)])
	elif hex >= 0 and politics.owner[hex] > 0:
		var place := economy.people.place_at(hex)
		parts.append("%s: %s people" % [place.name, Population.text(place.people())] if place != null
				else "%s people" % Population.text(economy.people.countryside[hex]))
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
	var way := army.roads.describe_at(p, maxf(1.5, 5.0 / camera.zoom_level()))
	if way != "":
		parts.append(way)
	var m := WorldMap.metres(world.height_at(p.x, p.y))
	parts.append("%d m" % m if m >= 0 else "%d m deep" % -m)
	var resources := world.deposit_names(hex)
	if not resources.is_empty():
		parts.append(", ".join(resources))
	parts.append("hex %d, %d" % [HexGrid.col_of(hex), HexGrid.row_of(hex)] if hex >= 0 else "off grid")
	parts.append("%d km E, %d km S" % [p.x, p.y])
	hover_label.text = "   ·   ".join(parts)
