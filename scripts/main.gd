## Main: the scene Godot opens when you press Play.
##
## It owns the game data (WorldMap: the land; PoliticalMap: countries and
## cities; Army; Economy...) and connects it to the things that show it:
## MapView draws the map, MapCamera moves around it, and the UI shows the
## date, the speed, the treasury, the map mode buttons, the windows and what
## is under the mouse. The game starts on the start screen, with the clock
## locked until the player picks a country.
extends Node

## Which map it is comes first: it sets the size of everything below.
var _map_is_set := MapPlan.use_wanted()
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
@onready var top_bar: TopBar = $UI/TopBar
@onready var loading_label: Label = $UI/LoadingLabel
@onready var message_log: MessageLog = $UI/MessageLog

## Turning finished route searches into marches may take so long at a time.
const ROUTES_MS := 3.0
## Message colours by tone.
const TONES := {"": Color(0.9, 0.93, 0.94), "good": Color(0.55, 0.9, 0.48),
		"bad": Color(1.0, 0.5, 0.42), "warn": Color(1.0, 0.72, 0.26)}

var diplomacy_panel := DiplomacyPanel.new()
var government_panel := GovernmentPanel.new()
var economy_panel := EconomyPanel.new()
var production_panel := ProductionPanel.new()
var research_panel := ResearchPanel.new()
var start_screen := StartScreen.new()
## Save, load, settings and quit (Esc).
var menu := GameMenu.new()
## Buildings on the map, and the green hexes while placing one.
var facilities := FacilityLayer.new()
## Planning a railway or road, and the lines being built.
var planner := WayPlanner.new()
## Along the bottom: the mini map, and a page for each department with what the
## player does there. It can be hidden (Tab).
var command_bar := CommandBar.new()
## The pages, by the name of their tab.
var land_desk := LandDesk.new()
var state_desk := StateDesk.new()
var money_desk := MoneyDesk.new()
var goods_desk := GoodsDesk.new()
var research_desk := ResearchDesk.new()
var build_desk := BuildDesk.new()
var forces_desk := ForcesDesk.new()
## What is selected on the map, as a page of the command bar.
var selection_panel := SelectionPanel.new()
## The round icons under the top bar: news by department.
var notices := Notices.new()
var finder := PlaceFinder.new()
## On the map just above the command bar: the scale and frames per second.
var status_strip := PanelContainer.new()
var scale_bar := ScaleBar.new()
## The theaters and battle zones: the page (Z) and the lines on the map.
var theater_panel := TheaterPanel.new()
var theater_layer := TheaterLayer.new()
## The measuring tape (X), and the outline of land that a click claims.
var tools := MapTools.new()
## Sandbox mode: what it can do, its window (C), and jumping ahead in time.
var sandbox: Sandbox
var sandbox_panel := SandboxPanel.new()
var jump_box := JumpBox.new()
## Colours the land by how well armies are supplied there (V).
var supply_layer := SupplyLayer.new()
var missile_layer := MissileLayer.new()
## Colours the land by how many people live there (P).
var population_layer := PopulationLayer.new()
## Buttons that select units by type, and the orders for selected units.
var forces_bar := ForcesBar.new()
## How ready the ground, air and sea forces are.
var alert_panel := AlertPanel.new()
## The left end of the command bar: the mini map, which map to show, and what on
## top of it.
var map_filter := MapFilter.new()
## The window next to the mouse with details of the units under it.
var unit_tip := UnitTip.new()
## Frames per second.
var fps_label := FpsLabel.new()
# True when the mouse button now down was a double-click.
var _double_click := false
## The box drawn with Shift + drag to select units.
var selection_box := Panel.new()
# Where that drag began on the screen (Vector2.INF: no drag).
var _box_from := Vector2.INF
## True while the start screen is up.
var choosing := false

# Becomes true once the game is set up (or the start screen is there).
var _map_shown := false
# Is the map made, and is the rest being set up?
var _setting_up := false
# Do the countries have armies, roads and an economy? Not while the start screen
# is up: only its "Begin" has everything made.
var _is_set_up := false
# What the start screen asked for (see StartScreen.chosen).
var _wishes := {}
# True while a later start is being prepared: nobody needs to hear of all that.
var _preparing := false
# Real seconds until the fog of war is redrawn again.
var _fog_timer := 0.0
# Real seconds of play since the last automatic save.
var _since_save := 0.0
# An automatic save being written on another thread (-1: none), and what went wrong.
var _save_task := -1
var _save_failed := [""]
# Sim seconds since units were given the routes that are ready.
var _route_timer := 0.0
# Was the clock paused when the menu opened?
var _was_paused := false
# Jumping ahead: how long (sim seconds, 0: not jumping), since when, and was the
# clock paused before?
var _jump := 0.0
var _jump_from := 0.0
var _jump_paused := false
# When (ms) the numbers in the top bar and the warnings are looked at again, and the
# last place under the mouse.
var _next_look := 0
var _place_shown := Vector2.INF
var _next_place := 0
# Questions to the player that are among the warnings: id -> topic.
var _asked := {}
# Painting land: the last place on the map that was painted (INF: not painting).
var _painted := Vector2.INF
# The header of the saved game being loaded ({} for a new game).
var _loading := {}


func _ready() -> void:
	GameSettings.start()
	GameClock.start_at(0.0)
	GameClock.speed_changed.connect(_on_speed_changed)
	GameClock.sim_step.connect(_on_sim_step)
	for pair: Array in [[army, "forces"], [army.air, "forces"], [combat, "forces"], [combat.missiles, "forces"], [army.navy, "forces"], [army_ai, "forces"], [supply, "forces"],
			[diplomacy, "world"], [diplomacy.governments, "state"], [economy, ""], [works, "build"]]:
		(pair[0] as Object).connect("message", func(text: String, tone: String) -> void: _hear(text, tone, pair[1]))
	army.unit_removed.connect(_on_unit_removed)
	diplomacy.wars_changed.connect(func() -> void:
			diplomacy_panel.refresh()
			government_panel.refresh()
			map_view.political.queue_redraw()  # (enemies have a red edge)
			if not selected.is_empty():
				selection_panel.show_units(selected))
	diplomacy.governments.changed.connect(func(_side: int) -> void: government_panel.refresh())
	for panel: Object in [diplomacy_panel, government_panel]:
		panel.connect("said", func(text: String, tone: String) -> void: message_log.add(text, TONES[tone]))
	diplomacy.new_countries.born.connect(func(id: int) -> void:
			theater_layer.look_again()
			sandbox_panel.country_born(id)
			map_view.political.queue_redraw())
	diplomacy.player_defeated.connect(func() -> void: GameClock.set_paused(true))
	diplomacy.country_surrendered.connect(economy.on_surrender)
	# The diplomacy and economy windows, and buttons for them in the top bar.
	# Both hang from the middle of the top bar.
	for pair: Array in [[diplomacy_panel, 860.0], [economy_panel, 960.0], [production_panel, 860.0],
			[research_panel, 1560.0], [government_panel, 900.0]]:
		var panel: PanelContainer = pair[0]
		var width: float = pair[1]
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
		panel.offset_left = -width / 2.0
		panel.offset_right = width / 2.0
		panel.offset_top = TopBar.HEIGHT + 8.0
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		$UI.add_child(panel)
		# A big window needs the room of the command bar.
		panel.visibility_changed.connect(func() -> void:
				command_bar.tuck(_window_is_open())
				status_strip.visible = not _window_is_open() and not choosing)
	economy_panel.place_requested.connect(start_placing)
	production_panel.place_requested.connect(start_placing)
	research_panel.place_requested.connect(start_placing)
	production_panel.research_requested.connect(_toggle_research)
	production_panel.show_requested.connect(func(at: Vector2) -> void:
			production_panel.visible = false
			show_on_map(at, 1.8))
	economy_panel.population_map_requested.connect(func() -> void:
			economy_panel.visible = false
			toggle_population())
	economy_panel.show_requested.connect(func(at: Vector2) -> void:
			economy_panel.visible = false
			show_on_map(at, 1.8))
	top_bar.page_wanted.connect(open_page)
	top_bar.menu_wanted.connect(menu.open)
	# The start screen covers everything: nothing has been made yet.
	start_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_screen.offset_top = TopBar.HEIGHT
	start_screen.visible = false
	$UI.add_child(start_screen)
	start_screen.chosen.connect(func(what: Dictionary) -> void:
			Starts.wanted = {"start": what.start, "country": str(what.player), "sandbox": what.sandbox, "chances": what.chances}
			GameSettings.set_last_map(what.map)
			play_on(what.map))
	start_screen.map_test_chosen.connect(func(map: String) -> void:
			Starts.wanted = {"country": "1"}
			play_on(map))
	start_screen.test_chosen.connect(begin_situation)
	_make_status_strip()
	_make_command_bar()
	map_filter.mode_picked.connect(set_map_mode)
	map_filter.fog.toggled.connect(func(on: bool) -> void: map_view.set_fog(on))
	map_filter.waters.toggled.connect(func(on: bool) -> void: map_view.set_waters(on))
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
	map_filter.mini.moved.connect(show_on_map)
	map_filter.measure.toggled.connect(func(on: bool) -> void:
			if on:
				stop_placing()
				sandbox_panel.set_tool("")
			tools.set_measuring(on))
	tools.measuring_changed.connect(func(on: bool) -> void:
			map_filter.measure.set_pressed_no_signal(on)
			if on:
				message_log.add("Measuring: click from point to point. Right-click takes the last one back, Esc ends it.", TONES[""]))
	$UI.add_child(unit_tip)
	forces_bar.stance_picked.connect(_set_stance)
	forces_bar.alert_picked.connect(func() -> void:
			army_ai.alerts.hand_back(selected)
			forces_bar.refresh())
	forces_bar.halt_wanted.connect(_halt_selected)
	forces_bar.alike_wanted.connect(func() -> void:
			var own := selected.filter(func(u: Unit) -> bool: return u.side == player and u.mobile)
			if not own.is_empty():
				_select(ForcesBar.same_model(army, own[0])))
	forces_bar.show_wanted.connect(func() -> void:
			if not selected.is_empty():
				show_on_map(selected[0].position, 1.8))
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
	_make_sandbox()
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
	menu.sandbox_requested.connect(func() -> void:
			menu.close()
			start_sandbox())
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
	_wishes = _asked_for()
	if SaveGame.to_load.is_empty() and _wishes.test == "" and _wishes.country == "":
		_show_start_screen()
		_map_shown = true
	else:
		world.start()


## The scale and frames per second, on the map just above the command bar.
func _make_status_strip() -> void:
	status_strip.theme_type_variation = "StatusPanel"
	status_strip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	status_strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	status_strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	status_strip.offset_left = -10.0
	status_strip.offset_right = -10.0
	status_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_strip.add_child(row)
	scale_bar.custom_minimum_size = Vector2(212, 22)
	scale_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part: Control in [fps_label, scale_bar]:
		row.add_child(part)
	$UI.add_child(status_strip)
	$UI.move_child(status_strip, 0)


## The command bar with its pages, and the news icons.
func _make_command_bar() -> void:
	command_bar.visible = false
	$UI.add_child(command_bar)
	$UI.move_child(command_bar, 0)  # under the windows
	command_bar.set_map(map_filter)
	land_desk.filter = map_filter
	forces_desk.alerts = alert_panel
	forces_desk.forces = forces_bar
	for id: String in _desks():
		var desk: DeskPage = _desks()[id]
		command_bar.add_page(id, desk)
		desk.window_wanted.connect(open_window)
	command_bar.add_page("zones", theater_panel)
	command_bar.set_selection(selection_panel)
	selection_panel.set_orders(forces_bar.orders)
	selection_panel.picked.connect(func(u: Unit) -> void: _select([u] as Array[Unit]))
	build_desk.place_requested.connect(start_placing)
	command_bar.moved.connect(_place_things)
	command_bar.tab_opened.connect(_on_tab_opened)
	command_bar.tool_wanted.connect(toggle_window)
	for id: String in command_bar.tabs:
		if id != "sandbox":
			(command_bar.tabs[id] as Button).pressed.connect(_close_windows.bind(null))
	theater_panel.show_requested.connect(func(at: Vector2, km: float) -> void:
			var room := _free_map().size - Vector2(60, 60)
			camera.set_zoom_level(clampf(minf(room.x, room.y) / maxf(km, 1.0), camera.fit_zoom, 1.5))
			show_on_map(at))
	theater_panel.said.connect(func(text: String, tone: String) -> void: message_log.add(text, TONES[tone]))
	theater_panel.changed.connect(func() -> void:
			army_ai.alerts.assign(player)
			forces_bar.refresh())
	var legend := map_filter.legend
	legend.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	legend.custom_minimum_size.x = 302.0
	$UI.add_child(legend)
	$UI.move_child(legend, 0)
	$UI.add_child(notices)
	$UI.move_child(notices, command_bar.get_index() + 1)
	notices.visible = false
	notices.find_place = finder.find
	notices.show_requested.connect(show_on_map.bind(1.2))
	notices.page_wanted.connect(func(topic: String) -> void: open_page("state" if topic == "world" else topic))
	get_viewport().size_changed.connect(_place_things)


## The pages of the command bar that are only numbers and buttons.
func _desks() -> Dictionary:
	return {"land": land_desk, "state": state_desk, "money": money_desk, "goods": goods_desk,
			"research": research_desk, "build": build_desk, "forces": forces_desk}


## The sandbox window on the left; the map stays free.
func _make_sandbox() -> void:
	sandbox_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	sandbox_panel.offset_left = 10.0
	sandbox_panel.offset_top = TopBar.HEIGHT + 8.0
	$UI.add_child(sandbox_panel)
	sandbox_panel.closed.connect(show_sandbox.bind(false))
	sandbox_panel.selection = func() -> Array: return selected
	sandbox_panel.said.connect(func(text: String, tone: String) -> void: message_log.add(text, TONES[tone]))
	sandbox_panel.see_all_toggled.connect(func(on: bool) -> void: map_filter.fog.button_pressed = not on)
	sandbox_panel.changed.connect(func() -> void:
			for panel: Node in [economy_panel, production_panel, research_panel, government_panel, diplomacy_panel, command_bar]:
				panel.refresh()
			selection_panel.show_units(selected) if not selected.is_empty() else null)
	sandbox_panel.jump_wanted.connect(jump_ahead)
	jump_box.set_anchors_preset(Control.PRESET_CENTER)
	jump_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	jump_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	jump_box.stopped.connect(stop_jump)
	$UI.add_child(jump_box)


## Open or close the sandbox window.
func show_sandbox(on: bool) -> void:
	sandbox_panel.visible = on
	sandbox_panel.set_tool("")
	sandbox_panel.refresh()
	(command_bar.tabs.sandbox as Button).set_pressed_no_signal(on)
	_place_things()


## Open or close the page of the theaters and battle zones, with its lines on the map.
func show_zones(on: bool) -> void:
	if on:
		open_page("zones")
	else:
		command_bar.leave_tab("zones")


## Open a page of the command bar.
func open_page(id: String) -> void:
	command_bar.show_tab(id)
	_close_windows(null)


## A page has opened: the names and lines of the theaters are on the map only with
## their own page.
func _on_tab_opened(id: String) -> void:
	var zones := id == "zones"
	if zones == theater_layer.visible or not _is_set_up:
		return
	theater_layer.visible = zones
	map_view.political.hide_country_names(zones)
	map_view.labels.visible = not zones
	map_filter.mini.show_theaters(zones)
	if zones:
		sandbox_panel.set_tool("")
		theater_panel.open()
		theater_layer.set_zoom(camera.zoom_level())


## What lies on the map keeps clear of the command bar and of the sandbox window.
func _place_things() -> void:
	var under := command_bar.covers() if command_bar.visible else 0.0
	camera.bottom_bar = under
	sandbox_panel.offset_right = sandbox_panel.offset_left + sandbox_panel.custom_minimum_size.x
	sandbox_panel.offset_bottom = -under - 8.0
	var left := (sandbox_panel.offset_right if sandbox_panel.visible else 0.0) + 14.0
	notices.position = Vector2(left, TopBar.HEIGHT + 10.0)
	message_log.position = Vector2(left, TopBar.HEIGHT + 64.0)
	status_strip.offset_top = -under - 6.0
	status_strip.offset_bottom = -under - 6.0
	map_filter.legend.offset_left = left - 4.0
	map_filter.legend.offset_top = -under - 8.0
	map_filter.legend.offset_bottom = -under - 8.0


## The part of the screen where the map is not covered by the bars.
func _free_map() -> Rect2:
	var screen := get_viewport().get_visible_rect().size
	return Rect2(0, TopBar.HEIGHT, screen.x, screen.y - TopBar.HEIGHT - command_bar.covers())


## Move the map so that this place is in the middle of what is free of it, and at
## least this close.
func show_on_map(at: Vector2, zoom := 0.0) -> void:
	if zoom > camera.zoom_level():
		camera.set_zoom_level(zoom)
	camera.go_to(at + Vector2(0, get_viewport().get_visible_rect().size.y * 0.5 - _free_map().get_center().y) / camera.zoom_level())


## A message from a part of the game: on the map for a moment, and what matters also
## to the news of its department. (The economy says who is speaking.)
func _hear(text: String, tone: String, topic: String) -> void:
	if _preparing:
		return
	message_log.add(text, TONES.get(tone, TONES[""]))
	if topic == "":
		topic = {"research": "research", "land": "state", "forces": "forces"}.get(economy.speaker, "build")
	if topic == "research" and tone == "warn":
		return  # that is a standing warning (_warn)
	var taken := " captured by " in text
	if (tone != "" and (topic != "forces" or tone == "bad")) or taken:
		notices.add(topic, text, tone, GameClock.date_text().get_slice(" · ", 0))


## The warnings that stay while they are true.
func _warn() -> void:
	var e := economy.of(player)
	var c := politics.countries[player]
	notices.warn("money", "debt", "" if e.treasury >= 0.0 else "The treasury is empty: nothing new can be built", "bad")
	for id: String in economy.commodities:
		notices.warn("goods", id, "" if e.shortage_of(id) <= 0.05 else "Short of %s" % String(economy.names[id]).to_lower(), "bad")
	notices.warn("research", "idle", "" if not e.research_queue.is_empty() or economy.research.knows_all(player)
			else "Your research centres have nothing to do")
	notices.warn("state", "weak", "" if c.stability >= 35.0 else "The state is weak: strikes and coups can come", "bad")
	for id: int in diplomacy.new_countries.demands:
		_asked["demand:%d" % id] = "state"
		notices.warn("state", "demand:%d" % id, "%s asks for independence: answer in Government (L)" % politics.countries[id].name)
	for id: int in diplomacy.peace_offers:
		_asked["peace:%d" % id] = "world"
		notices.warn("world", "peace:%d" % id, "%s offers peace: answer in Diplomacy (G)" % politics.countries[id].name, "good")
	for key: String in _asked.keys():
		var list: Dictionary = diplomacy.new_countries.demands if key.begins_with("demand") else diplomacy.peace_offers
		if not list.has(key.get_slice(":", 1).to_int()):
			notices.warn(_asked[key], key, "")
			_asked.erase(key)


## Write something in the middle of the screen before work that takes a moment.
func _say_first(text: String) -> void:
	loading_label.text = text
	loading_label.visible = true
	await get_tree().process_frame
	await get_tree().process_frame


func _process(delta: float) -> void:
	if not _map_shown:
		if _setting_up:
			return
		loading_label.text = world.status_text
		if world.update():
			_setting_up = true
			await _on_map_ready()
			_map_shown = true
		return
	if not _is_set_up:
		return
	if _jump > 0.0:
		_jump_on()
	_update_status()
	_update_hover()
	army.collect_routes(ROUTES_MS)
	if not choosing and not GameClock.paused and GameSettings.autosave_minutes > 0:
		_since_save += delta
		if _since_save >= GameSettings.autosave_minutes * 60.0:
			_autosave(true)
	if _save_task != -1 and WorkerThreadPool.is_task_completed(_save_task):
		_finish_saving()
	# The fog follows the player's units a few times a second.
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		_fog_timer = 0.1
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
		army.collect_routes(ROUTES_MS)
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
	_finish_saving()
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
	if MapPlan.is_earth():
		Nations.date = _wishes.start if SaveGame.to_load.is_empty() else SaveGame.to_load.header.start
	await _say_first("Drawing the borders…")
	var started := Time.get_ticks_msec()
	politics.setup(world)
	army.look_at(world, politics)
	print("Map ready in %.1f s (%s) %s, countries %.2f s" % [world.seconds_taken(),
			"loaded from cache" if world.loaded_from_cache else "built", world.timings, (Time.get_ticks_msec() - started) / 1000.0])
	await _say_first("Raising armies, building roads and towns…")
	_set_up_game()
	if not _loading.is_empty():
		_go_on(_loading)
	elif _wishes.test != "":
		await _say_first("Preparing the test: %s…" % Situations.find(_wishes.test).get("name", _wishes.test))
		begin_situation(_wishes.test)
	else:
		await _say_first("Preparing %s…" % Starts.find(_wishes.start).name)
		var asked: String = _wishes.country
		var number: int = asked.to_int() if asked.is_valid_int() else Situations.country_named(politics, asked)
		begin(number if number > 0 and number < politics.countries.size() else 1, _wishes.start)
		if _wishes.get("sandbox", false):
			start_sandbox()
	loading_label.visible = false


## Is there a game to begin at once, without the start screen? "--player=3" (or
## "--player=France"), "--start=1939" and "--test=border_war" on the command
## line, or what this game asked of the next one.
func _asked_for() -> Dictionary:
	var out := {"start": "1900", "country": "", "test": Situations.wanted}
	Situations.wanted = ""
	if Starts.wanted.is_empty() and out.test == "":
		for arg in OS.get_cmdline_user_args():
			for pair: Array in [["--player=", "country"], ["--start=", "start"], ["--test=", "test"]]:
				if arg.begins_with(pair[0]):
					out[pair[1]] = arg.trim_prefix(pair[0])
	out.merge(Starts.wanted, true)
	Starts.wanted = {}
	if out.test != "":
		out.start = Situations.find(out.test).get("start", out.start)
	if Starts.find(out.start).is_empty() or (MapPlan.is_earth() and not Nations.has_date(out.start)):
		push_error("There is no start \"%s\" in %s" % [out.start, Starts.DATA_PATH])
		out.start = "1900"
	return out


## Everything the countries have: armies, roads, towns, industry.
func _set_up_game() -> void:
	_is_set_up = true
	var started := Time.get_ticks_msec()
	army.setup(world, politics)
	combat.setup(world, politics, army)
	diplomacy.setup(politics, army, combat)
	army_ai.setup(politics, army, combat)
	economy.setup(world, politics, army)
	army_ai.alerts.theaters.name_after_villages(economy.people.places)
	works.setup(politics, army, economy)
	supply.setup(politics, army, economy)
	combat.supply = supply
	combat.economy = economy
	army.air.setup(politics, army, combat, economy)
	diplomacy.affairs.setup(_parts())
	diplomacy.governments.setup(_parts())
	diplomacy.alliances.setup(_parts())
	diplomacy.new_countries.setup(_parts())
	if not SaveGame.to_load.is_empty():
		# A saved game replaces the new one that was just set up, before
		# anything is drawn.
		_loading = SaveGame.to_load.header
		SaveGame.new(_parts()).unpack(SaveGame.to_load.state)
		SaveGame.to_load = {}
	diplomacy_panel.politics = politics
	diplomacy_panel.army = army
	diplomacy_panel.diplomacy = diplomacy
	government_panel.politics = politics
	government_panel.army = army
	government_panel.economy = economy
	government_panel.diplomacy = diplomacy
	government_panel.governments = diplomacy.governments
	diplomacy.chances.merge(_wishes.get("chances", {}), true)
	print("Armies, roads and economy ready in %.2f s" % [(Time.get_ticks_msec() - started) / 1000.0])
	map_view.show_countries(world, politics)
	map_view.show_armies(army)
	map_view.set_fog(true)
	map_view.units.combat = combat
	map_view.units.economy = economy
	var rating := Rating.new(army)
	finder.army = army
	finder.politics = politics
	finder.economy = economy
	for card: UnitCard in [unit_tip.card, selection_panel.card]:
		card.army = army
		card.politics = politics
		card.economy = economy
		card.supply = supply
		card.rating = rating
	map_view.fill_mini_map(map_filter.mini, world, army)
	sandbox = Sandbox.new(_parts())
	theater_layer.setup(army_ai.alerts.theaters, army)
	map_view.add_child(theater_layer)
	map_view.move_child(theater_layer, map_view.political.get_index())
	map_filter.mini.set_areas(theater_layer.areas)
	theater_panel.theaters = army_ai.alerts.theaters
	theater_panel.alerts = army_ai.alerts
	theater_panel.affairs = diplomacy.affairs
	theater_panel.politics = politics
	theater_panel.army = army
	theater_panel.layer = theater_layer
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
	missile_layer.combat = combat
	missile_layer.army = army
	missile_layer.politics = politics
	map_view.add_child(missile_layer)
	map_view.move_child(missile_layer, map_view.units.get_index() + 1)  # above the units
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
	planner.works = works
	planner.politics = politics
	planner.army = army
	map_view.add_child(tools)
	map_view.add_child(planner)
	map_view.move_child(planner, facilities.get_index())
	selection_panel.army = army
	selection_panel.politics = politics
	selection_panel.economy = economy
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
	for id: String in _desks():
		(_desks()[id] as DeskPage).setup(_parts())
	set_player(player)
	_on_zoom_changed(camera.zoom_level())


## The start screen: the clock is locked, the map shows the countries.
func _show_start_screen() -> void:
	choosing = true
	GameClock.locked = true
	GameClock.set_paused(true)
	loading_label.visible = false
	message_log.visible = false
	command_bar.visible = false
	notices.visible = false
	status_strip.visible = false
	map_filter.legend.visible = false
	top_bar.show_playing(false)  # the start screen has its own buttons
	army.types.load_data()
	economy.load_data()
	for header in SaveGame.list():
		if SaveGame.why_not(header, _parts()) == "":
			start_screen.newest = header
			break
	start_screen.start_id = _wishes.start
	start_screen.setup()
	start_screen.visible = true


## The player picked a country and a date (an id from data/starts.json) on the
## start screen, or with --player=N and --start=1939. The map and the countries
## are there already.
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
	show_on_map(politics.countries[country_id].capital_position, 0.9)
	var c := politics.countries[country_id]
	message_log.add("You lead %s. It is %s. %s" % [c.name, StartScreen.date_text(start), Starts.text_of(start)],
			TONES.warn if start.get("war", false) else TONES.good)
	message_log.add("Your units stand on blue, enemies on red. Right-click: march · Shift+drag: select a group · H: halt", TONES[""])
	message_log.add("Double-click a unit: all of that type · V: supply map · P: population map", TONES[""])
	message_log.add("Your army is on low alert: most units wait in reserve. The page Forces at the bottom sends them to the border, or to attack.", TONES[""])
	message_log.add("Everything you command is in the bar at the bottom; Tab hides it. The round icons are news. Space: pause · 1-8: speed", TONES[""])
	_apply_view_argument()
	GameClock.set_paused(false)


## From the start screen (or a loaded file) to the game.
func _start_playing(country_id: int) -> void:
	choosing = false
	start_screen.visible = false
	message_log.visible = true
	command_bar.visible = true
	notices.visible = true
	status_strip.visible = true
	(command_bar.tabs.sandbox as Button).visible = army.cheats.sandbox
	_place_things()
	top_bar.show_playing(true)
	top_bar.show_country(politics.countries[country_id])
	menu.is_sandbox = army.cheats.sandbox
	GameClock.locked = false
	set_player(country_id)
	if army.cheats.sandbox:
		_ready_sandbox()


# ---------------------------------------------------------------- sandbox mode and quick tests

## Switch sandbox mode on (from the start screen, the menu, or a quick test).
func start_sandbox() -> void:
	army.cheats.sandbox = true
	menu.is_sandbox = true
	(command_bar.tabs.sandbox as Button).visible = true
	_ready_sandbox()
	show_sandbox(true)
	message_log.add("Sandbox mode is on: C opens and closes its window.", TONES.good)


func _ready_sandbox() -> void:
	sandbox.apply_rules()
	if sandbox_panel.sandbox == null:
		sandbox_panel.sandbox = sandbox
		sandbox_panel.politics = politics
		sandbox_panel.economy = economy
		sandbox_panel.army = army
		sandbox_panel.setup()
	if army.cheats.see_all:
		map_filter.fog.button_pressed = false


## Start a ready-made situation (data/situations.json).
func begin_situation(id: String) -> void:
	var situation := Situations.find(id)
	if situation.is_empty():
		push_error("There is no situation \"%s\" in data/situations.json" % id)
		_show_start_screen()
		return
	var map := String(situation.get("map", MapPlan.USUAL if MapPlan.is_earth() else MapPlan.current.id))
	if map != MapPlan.current.id or not _is_set_up:
		Situations.wanted = id
		play_on(map)
		return
	begin(Situations.country_named(politics, situation.country), situation.start)
	GameClock.set_paused(true)
	_preparing = true
	var maker := Situations.new(_parts(), sandbox)
	maker.make(situation)
	_preparing = false
	_start_playing(player)
	camera.set_zoom_level(float(situation.zoom))
	show_on_map(maker.look_at)
	message_log.clear()
	notices.clear()
	message_log.add("%s. %s" % [situation.name, situation.text], TONES.good)
	message_log.add("The game is paused: look around, then press Space. C: sandbox window · Z: battle zones.", TONES[""])
	_apply_view_argument()


## Let so many days pass, as fast as the computer can.
func jump_ahead(days: int) -> void:
	if choosing or _jump > 0.0:
		return
	_jump_paused = GameClock.paused
	_jump = days * 288.0
	_jump_from = GameClock.sim_time
	GameClock.set_paused(true)
	GameClock.locked = true
	jump_box.show_progress(GameClock.date_text(), 0.0)


## One frame of it: mostly work, and now and then a look at the screen.
func _jump_on() -> void:
	var there := GameClock.run_until(_jump_from + _jump, 110.0)
	combat.effects.clear()  # shells and smoke of the hours that went by
	jump_box.show_progress(GameClock.date_text(), (GameClock.sim_time - _jump_from) / _jump)
	if there or politics.countries[player].surrendered:
		stop_jump()


func stop_jump() -> void:
	if _jump <= 0.0:
		return
	_jump = 0.0
	jump_box.visible = false
	GameClock.locked = false
	GameClock.set_paused(_jump_paused)
	message_log.add("It is %s." % GameClock.date_text(), TONES.good)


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
## `behind`: play on while the file is written.
func _autosave(behind := false) -> bool:
	return _tell_if_failed(_write_save(SaveGame.autosave_path(), SaveGame.AUTOSAVE_NAME, true, behind))


func _tell_if_failed(failed: String) -> bool:
	if failed != "":
		var text := "The game could not be saved: %s." % failed
		message_log.add(text, TONES.bad)
		menu.say(text, TONES.bad)
	return failed == ""


## Wait for the automatic save that is still being written.
func _finish_saving() -> void:
	if _save_task == -1:
		return
	WorkerThreadPool.wait_for_task_completion(_save_task)
	_save_task = -1
	_tell_if_failed(_save_failed[0])


func _write_save(path: String, title: String, auto: bool, behind := false) -> String:
	_finish_saving()
	if path == "":
		return "it needs a name"
	_since_save = 0.0
	var header := {"title": title, "auto": auto, "saved_at": Time.get_unix_time_from_system(),
			"country": player, "country_name": politics.countries[player].name, "date": GameClock.date_text(),
			"sim_time": GameClock.sim_time, "speed": GameClock.speed,
			"camera": camera.position, "zoom": camera.zoom_level(), "mode": map_view.mode, "sandbox": army.cheats.sandbox,
			"notices": notices.pack()}
	header.merge(SaveGame.contents(_parts()))
	var state := SaveGame.new(_parts()).pack()
	if not behind:
		return SaveGame.write(path, header, state)
	_save_failed = [""]
	var result := _save_failed
	_save_task = WorkerThreadPool.add_task(func() -> void:
			result[0] = SaveGame.write(path, header, state), false, "Saving")
	return ""


## Load a saved game: start the whole scene again and fill it in.
func load_game(header: Dictionary) -> void:
	var refused := SaveGame.why_not(header, _parts())
	var state := SaveGame.read_state(header.path) if refused == "" else {}
	if state.is_empty():
		menu.open("load", choosing)
		menu.say(refused if refused != "" else "This file is damaged and cannot be loaded.", TONES.bad)
		return
	SaveGame.to_load = {"header": header, "state": state}
	MapPlan.wanted = header.get("map_id", MapPlan.USUAL)
	_restart()


## Go on with the game that was just loaded.
func _go_on(header: Dictionary) -> void:
	GameClock.start_at(header.sim_time)
	_start_playing(header.country)
	set_map_mode(header.mode)
	camera.set_zoom_level(header.zoom)
	camera.go_to(header.camera)
	notices.unpack(header.get("notices", {}))
	GameClock.set_speed(header.speed)
	GameClock.set_paused(true)
	message_log.add("%s, %s. The game is paused: press Space to go on." % [header.country_name, header.date], TONES.good)


## Set up the game on a map (an id from data/maps.json).
func play_on(map: String) -> void:
	MapPlan.wanted = map
	_restart()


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
	if _is_set_up:
		menu.suggested = "%s, %s" % [politics.countries[player].name, GameClock.date_text().get_slice(" · ", 0)]


func _on_menu_closed() -> void:
	GameClock.locked = choosing
	GameClock.set_paused(_was_paused)
	camera.frozen = false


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
	tools.set_measuring(false)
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
##   -- --map=three           play on another map (an id from data/maps.json)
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
##   -- --test=border_war     start a quick test (an id from data/situations.json)
##   -- --sandbox=0           open the sandbox window on a page (0 to 7)
##   -- --theaters            open the page Battle zones
##   -- --page=money          open a page of the command bar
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
		elif arg == "--government":
			government_panel.toggle()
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
		elif arg.begins_with("--sandbox"):
			start_sandbox()
			sandbox_panel.show_page(arg.trim_prefix("--sandbox=").to_int() if "=" in arg else 0)
		elif arg == "--theaters":
			show_zones(true)
		elif arg.begins_with("--page="):
			open_page(arg.trim_prefix("--page="))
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
	government_panel.refresh()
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
		return
	if tools.measuring:
		tools.click(at)
		return
	if sandbox_panel.visible and sandbox_panel.tool != "":
		sandbox_panel.use(at)
		return
	if facilities.placing != "" or planner.active:
		_place_at(at, adding)
		return
	if theater_layer.visible:
		theater_panel.pick(at)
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


## Show a building; a second click on one of the player's that builds units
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
	if tools.measuring:
		tools.back()
		return
	if sandbox_panel.visible and sandbox_panel.tool != "":
		sandbox_panel.set_tool("")
		return
	if planner.active:
		planner.back()
		return
	if facilities.placing != "":
		facilities.stop_placing()  # right-click cancels placing
		return
	var mine := selected.filter(func(u: Unit) -> bool: return u.side == player and u.mobile)
	var launchers := selected.filter(func(u: Unit) -> bool: return u.side == player and u.alive and u.strike_km > 0.0)
	if not launchers.is_empty() and _order_missiles(launchers, at):
		mine = mine.filter(func(u: Unit) -> bool: return u.strike_km <= 0.0)
		if mine.is_empty():
			return
	if mine.is_empty():
		if not launchers.is_empty():
			message_log.add("A missile site cannot move. Right-click an enemy building or unit inside its ring to fire at it.", TONES.warn)
		elif not selected.is_empty():
			message_log.add("Select one of your own field units to give orders.", TONES.warn)
		return
	var fleet := mine.filter(func(u: Unit) -> bool: return u.domain == "sea")
	if not fleet.is_empty() and _order_shelling(fleet, at):
		mine = mine.filter(func(u: Unit) -> bool: return u.domain != "sea")
		if mine.is_empty():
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
		var refused := army.order_attack(u, enemy) if u.fights() or u.domain != "land" else army.order_move(u, enemy.last_seen)
		if refused != "":
			message_log.add(refused, TONES.warn)
			return
		sent += 1
	if sent > 0:
		message_log.add("%d unit%s ordered to attack the %s %s." % [sent, "" if sent == 1 else "s",
				politics.countries[enemy.side].name, enemy.name], TONES[""])


## Right-click with missile launchers on an enemy building or unit: each fires a
## salvo at it. False if there is no enemy there: then they march.
func _order_missiles(launchers: Array, at: Vector2) -> bool:
	var enemy := map_view.units.unit_near(at)
	if enemy != null and (enemy.side == player or enemy.flying):
		enemy = null
	var building: Facility = facilities.facility_near(at) if enemy == null else null
	if building != null and building.owner == player:
		building = null
	if enemy != null and Navy.afloat(enemy):
		return false  # those missiles do not hit what moves at sea
	if enemy == null and building == null:
		return false
	var fired := 0
	var refused := {}
	var before := combat.missiles.flights.size()
	for u: Unit in launchers:
		var why := combat.missiles.order_fire(u, enemy, building)
		if why == "":
			fired += 1
		else:
			refused[why] = true
	for why: String in refused.keys().slice(0, 3):
		message_log.add(why, TONES.warn)
	if fired > 0:
		var soonest := INF
		for f: Dictionary in combat.missiles.flights.slice(before):
			soonest = minf(soonest, f.lasts)
		message_log.add("%d missiles fired at %s: impact in about %s." % [combat.missiles.flights.size() - before,
				enemy.name if enemy != null else building.name, UnitLayer.format_hours(soonest / Missiles.HOUR)], TONES[""])
	return true


## Right-click with ships on an enemy building: shell it. False if there is none.
func _order_shelling(fleet: Array, at: Vector2) -> bool:
	var f := facilities.facility_near(at)
	if f == null or f.owner == player or not politics.at_war(player, f.owner) or map_view.units.unit_near(at) != null:
		return false
	var sent := 0
	var refused := {}
	for u: Unit in fleet:
		var why := army.navy.order_shell(u, f)
		sent += int(why == "")
		refused[why] = true
	for why: String in refused.keys().slice(0, 3):
		if why != "":
			message_log.add(why, TONES.warn)
	if sent > 0:
		message_log.add("%d ship%s ordered to shell %s." % [sent, "" if sent == 1 else "s", f.name], TONES[""])
	return true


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


## A big window, or its key.
func toggle_window(which: String) -> void:
	if choosing:
		return
	match which:
		"economy":
			_close_windows(economy_panel)
			economy_panel.toggle()
		"government":
			_close_windows(government_panel)
			government_panel.toggle()
		"production":
			_toggle_production()
		"research":
			_toggle_research()
		"diplomacy":
			_close_windows(diplomacy_panel)
			diplomacy_panel.toggle()
		"theaters":
			show_zones(not theater_layer.visible)
		"sandbox":
			if army.cheats.sandbox:
				show_sandbox(not sandbox_panel.visible)
			else:
				message_log.add("Sandbox mode is off in this game. You can switch it on in the menu (Esc).", TONES.warn)


## Open a big window, on one of its tabs (-1: as it was).
func open_window(which: String, tab := -1) -> void:
	var panel: Control = {"economy": economy_panel, "production": production_panel, "research": research_panel,
			"government": government_panel, "diplomacy": diplomacy_panel}[which]
	if not panel.visible:
		toggle_window(which)
	if tab >= 0 and panel.visible:
		(panel.get("_tabs") as TabContainer).current_tab = tab


func _windows() -> Array[Control]:
	return [economy_panel, production_panel, research_panel, government_panel, diplomacy_panel]


func _window_is_open() -> bool:
	return _windows().any(func(panel: Control) -> bool: return panel.visible)


## The windows in the middle lie over each other: only one is open.
func _close_windows(but: Control) -> void:
	for panel in _windows():
		if panel != but:
			panel.visible = false


## B: the window to build new units.
func _toggle_production() -> void:
	if choosing:
		return
	_close_windows(production_panel)
	production_panel.toggle()


## R: the research window.
func _toggle_research() -> void:
	if choosing:
		return
	_close_windows(research_panel)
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
	if stance == Unit.Stance.RESERVE:
		message_log.add(_reserve_text(), TONES[""])
		return
	var text: String = ForcesBar.STANCES[stance][2]
	if selected.all(func(u: Unit) -> bool: return u.domain == "air"):
		text = ForcesBar.AIR_STANCES[stance]
	elif selected.all(func(u: Unit) -> bool: return u.domain == "sea"):
		text = ForcesBar.SEA_STANCES[stance]
	message_log.add("%s: %s" % [ForcesBar.STANCES[stance][1], text], TONES[""])


## What the selected units do now that they are in reserve. (On alert level None
## all are in reserve already, and then nothing would seem to happen.)
func _reserve_text() -> String:
	var own := selected.filter(func(u: Unit) -> bool: return u.side == player and u.mobile)
	if own.all(func(u: Unit) -> bool: return u.domain == "air"):
		return "Reserve: " + ForcesBar.AIR_STANCES[Unit.Stance.RESERVE]
	if own.all(func(u: Unit) -> bool: return u.domain == "sea"):
		return "Reserve: " + ForcesBar.SEA_STANCES[Unit.Stance.RESERVE]
	var away := own.filter(func(u: Unit) -> bool:
			return u.domain != "air" and Globe.distance(u.position, u.home) > ArmyAI.AT_POST_KM).size()
	if away == 0:
		return "Reserve: they are at their garrisons already. They wait there, and are the first to go when a unit calls for backup."
	return "Reserve: %d unit%s back to the garrison. There they wait, and are the first to go when a unit calls for backup." % [
			away, " goes" if away == 1 else "s go"]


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
	if u.side == player:
		finder.lost(u)
	if u in selected:
		var list := selected.duplicate()
		list.erase(u)
		_select(list)


## Painting land in sandbox mode: click, or drag with the left button. True if
## the event was used for it.
func _paint(event: InputEvent) -> bool:
	if not camera.left_is_busy:
		_painted = Vector2.INF
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_painted = Vector2.INF
		if event.pressed:
			_painted = _on_map(event.position)
			sandbox_panel.use(_painted)
		return true
	if event is InputEventMouseMotion and _painted != Vector2.INF:
		var at := _on_map(event.position)
		# Every place along the way, also when the mouse moves fast.
		var step := maxf(4.0, sandbox_panel.brush * 0.5)
		var way := Globe.delta(_painted, at)
		if way.length() >= step:
			var last := HexGrid.hex_at(_painted.x, _painted.y)
			for i in range(1, floori(way.length() / step) + 1):
				var p := Globe.wrap(_painted + way.limit_length(step * i))
				if HexGrid.hex_at(p.x, p.y) != last:
					last = HexGrid.hex_at(p.x, p.y)
					sandbox_panel.use(p)
			_painted = at
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not _map_shown:
		return
	if menu.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			menu.back()
		return
	if not _is_set_up:
		return
	if _jump > 0.0:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			stop_jump()
		return
	if event is InputEventMouseButton and event.pressed:
		get_viewport().gui_release_focus()  # typing in a window ends with a click on the map
	if _paint(event):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var at := _mouse_on_map()
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# Shift + drag draws a box around units to select them.
			_double_click = mb.double_click
			_box_from = mb.position if mb.shift_pressed and not choosing and not tools.measuring and facilities.placing == "" and not planner.active else Vector2.INF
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
				if tools.measuring:
					tools.set_measuring(false)
				elif sandbox_panel.visible and sandbox_panel.tool != "":
					sandbox_panel.set_tool("")
				elif planner.active:
					planner.back()
				elif facilities.placing != "":
					facilities.stop_placing()
				elif research_panel.visible:
					research_panel.visible = false
				elif production_panel.visible:
					production_panel.visible = false
				elif economy_panel.visible:
					economy_panel.visible = false
				elif government_panel.visible:
					government_panel.visible = false
				elif diplomacy_panel.visible:
					diplomacy_panel.visible = false
				elif not selected.is_empty() or selection_panel.has_place():
					_select([])
				elif notices.open != "":
					notices.show_list("")
				elif theater_layer.visible:
					show_zones(false)
				elif sandbox_panel.visible:
					show_sandbox(false)
				else:
					menu.open()
			KEY_S:
				if (event as InputEventKey).ctrl_pressed:
					var failed := save_game("Quick save")
					if failed != "":
						message_log.add("The game could not be saved: %s." % failed, TONES.bad)
			KEY_TAB:
				_close_windows(null) if _window_is_open() else command_bar.fold(not command_bar.folded)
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
				toggle_window("diplomacy")
			KEY_L:
				toggle_window("government")
			KEY_E:
				toggle_window("economy")
			KEY_B:
				_toggle_production()
			KEY_R:
				_toggle_research()
			KEY_Z:
				toggle_window("theaters")
			KEY_N:
				map_filter.waters.button_pressed = not map_filter.waters.button_pressed
			KEY_X:
				map_filter.measure.button_pressed = not map_filter.measure.button_pressed
			KEY_C:
				toggle_window("sandbox")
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
	missile_layer.set_zoom(zoom)
	planner.set_zoom(zoom)
	tools.set_zoom(zoom)
	if theater_layer.visible:
		theater_layer.set_zoom(zoom)


func _update_status() -> void:
	top_bar.refresh()
	if tools.measuring and sandbox_panel.tool != "":
		tools.set_measuring(false)
	camera.left_is_busy = sandbox_panel.paints()
	var free := _free_map()
	map_filter.mini.set_view(camera.position + (free.get_center() - get_viewport().get_visible_rect().size * 0.5) / camera.zoom_level(),
			free.size / camera.zoom_level())
	if not _map_shown or choosing or not _is_set_up:
		return
	message_log.visible = notices.open == ""
	var now := Time.get_ticks_msec()
	if now < _next_look:
		return
	_next_look = now + 250
	top_bar.show_numbers(economy.of(player), politics.countries[player].stability)
	_warn()


## The map point under the mouse, in km (x between 0 and 5,120, also when the
## view has gone around the world).
func _mouse_on_map() -> Vector2:
	return Globe.wrap(map_view.get_global_mouse_position())


## The map point under a point of the screen.
func _on_map(on_screen: Vector2) -> Vector2:
	return Globe.wrap(get_viewport().get_canvas_transform().affine_inverse() * on_screen)


## Show what is under the mouse: in a few words in the command bar, and everything
## on its page Land.
func _update_hover() -> void:
	var p := _mouse_on_map()
	# Details of the units under the mouse (not through a window or a button).
	var over_map := get_viewport().gui_get_hovered_control() == null and not choosing \
			and not camera.is_dragging() and not tools.measuring and facilities.placing == "" and not planner.active \
			and sandbox_panel.tool == ""
	tools.hover(p, sandbox_panel.brush if sandbox_panel.paints() else 0.0)
	unit_tip.selected = map_view.units.selected
	unit_tip.show_units(map_view.units.stack_near(p) if over_map else ([] as Array[Unit]),
			get_viewport().get_mouse_position())
	if p.y < 0 or p.y > WorldMap.HEIGHT_KM:
		command_bar.hover.text = ""
		return
	# (Over a button or a window the last place on the map stays.)
	if get_viewport().gui_get_hovered_control() != null or (_place_shown == p and Time.get_ticks_msec() < _next_place):
		return
	_place_shown = p
	_next_place = Time.get_ticks_msec() + 250
	var parts := PackedStringArray()
	var hex := HexGrid.hex_at(p.x, p.y)
	var city := politics.city_at(hex)
	if city:
		parts.append("%s%s (%s people)" % [city.name, ", capital" if city.is_capital else "",
				Population.text(city.population * 1.0e6)])
	elif hex >= 0 and politics.owner[hex] > 0 and _is_set_up:
		var place := economy.people.place_at(hex)
		parts.append("%s: %s people" % [place.name, Population.text(place.people())] if place != null
				else "%s people" % Population.text(economy.people.countryside[hex]))
	var country := politics.country_at(hex)
	if country:
		parts.append(country.name)
	var sea := politics.waters.describe(hex)
	if sea != "" and not world.is_land_at(p.x, p.y):
		parts.append(sea)
	var terrain: String = WorldMap.TERRAIN_NAMES[world.terrain_at(p.x, p.y)]
	var range_name := world.range_name_at(p.x, p.y)
	if range_name != "":
		terrain += " (%s)" % range_name
	if world.hex_has_river(hex):
		terrain += ", river"
	parts.append(terrain)
	command_bar.hover.text = "   ·   ".join(parts)
	var way := army.roads.describe_at(p, maxf(1.5, 5.0 / camera.zoom_level()))
	if way != "":
		parts.append(way)
	var m := WorldMap.metres(world.height_at(p.x, p.y))
	parts.append("%d m high" % m if m >= 0 else "%d m deep" % -m)
	var resources := world.deposit_names(hex)
	if not resources.is_empty():
		parts.append("In the ground: " + ", ".join(resources).to_lower())
	parts.append("[color=#a9ad93]%s, %d km east, %d km south[/color]" % [
			"Hex %d, %d" % [HexGrid.col_of(hex), HexGrid.row_of(hex)] if hex >= 0 else "Off the grid", p.x, p.y])
	land_desk.show_place(parts)
