## Plays the real game scene for a moment, the way a player would: pick a
## country on the start screen, click a unit, Shift+click another, right-click
## orders, open the economy window and place a building, open diplomacy,
## declare war, attack, pause, pan while paused, change speed. Catches errors in the
## user-interface code that the other tests never touch. Run with:
##   godot --headless --path . --script res://tests/test_ui.gd
extends SceneTree

var _failed := 0
var _main: Node
# The GameClock autoload (named lookups of autoloads do not work in --script tests).
var _clock: Node


## Counts every error Godot reports while the game runs (script errors
## included), so the test fails on them.
class ErrorCounter extends Logger:
	var count := 0
	var mutex := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, _code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		mutex.unlock()
		print("      ERROR seen: ", rationale)


var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	SaveGame.folder = "user://saves_test_play"  # not the player's own saved games
	GameSettings.path = "user://settings_test.cfg"
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	current_scene = _main
	_run.call_deferred()


func _run() -> void:
	_clock = root.get_node_or_null("GameClock")
	_check(_clock != null, "the GameClock autoload is running")
	await _test_start_screen()
	var army: Army = _main.army
	var politics: PoliticalMap = _main.politics
	_check(_clock.date().year == 1900, "the clock starts in 1900")
	_check(not _main.choosing and _main.player == 2 and not _clock.paused, "Begin starts the game as the picked country")
	_clock.set_speed(1)
	var player: int = _main.player
	var mine: Array = army.units.filter(func(u: Unit) -> bool: return u.side == player and u.mobile and u.domain == "land")

	await _test_new_windows(army, politics, player)

	# Look at the first unit closely, so clicks land on it.
	_main.camera.position = mine[0].position
	_main.camera.set_zoom_level(3.0)
	await _frames(2)

	# Left-click a unit, Shift+click a second one.
	_main._click(mine[0].position, false)
	await _frames(2)
	_check(_main.selected.size() == 1 and _main.selected[0] == mine[0], "clicking a unit selects it")
	# (Only units on the screen have a picture to click on.)
	_main.camera.position = mine[1].position
	await _frames(2)
	_main._click(_main.map_view.units.drawn_at(mine[1]), true)
	await _frames(2)
	_check(_main.selected.size() == 2, "Shift+click adds a second unit")
	_main._click(_main.map_view.units.drawn_at(mine[1]), true)
	_check(_main.selected.size() == 1, "Shift+click again removes it")
	_main.camera.position = mine[0].position
	await _frames(2)

	# Right-click a spot at home: the unit gets a route.
	_main._click(mine[0].position, false)
	_main._order_move(politics.countries[player].capital_position)
	await _frames(10)
	_check(mine[0].is_moving(), "right-click sends the unit")

	# Shift + drag selects a group, Shift + right-click adds a stop, H halts.
	var screen_at: Vector2 = root.get_canvas_transform() * (_main.map_view.units.drawn_at(mine[0]) as Vector2)
	_drag(screen_at - Vector2(60, 60), screen_at + Vector2(60, 60))
	await _frames(1)
	_check(mine[0] in _main.selected and not _main.selection_box.visible, "Shift+drag selects the units in the box")
	_main._select([mine[0]] as Array[Unit])
	_main._order_move(mine[0].position, true)
	_check(mine[0].orders.size() == 1, "Shift+right-click adds a further stop")
	await _frames(2)
	_key(KEY_H)
	_check(not mine[0].is_moving() and mine[0].orders.is_empty(), "H halts the unit")

	# Units in one hex are one picture: clicks pick all of them, then one by one.
	# (The clock stands still, or they could march off in between.)
	_clock.set_paused(true)
	army.halt(mine[1])
	var was: Vector2 = mine[1].position
	mine[1].position = mine[0].position
	mine[0].previous_position = mine[0].position
	mine[1].previous_position = mine[1].position
	await _frames(2)
	var layer: Node = _main.map_view.units
	var stack: Array[Unit] = layer.stack_near(layer.drawn_at(mine[0]))
	_check(stack.size() == 2 and layer.drawn_at(mine[0]) == layer.drawn_at(mine[1]), "two units in one hex are one picture")
	_main._select([] as Array[Unit])
	var sizes := []
	for i in 4:
		_main._click(layer.drawn_at(mine[0]), false)
		sizes.append(_main.selected.size())
	_check(sizes == [2, 1, 1, 2], "clicking a stack picks both, then each one, then both again %s" % [sizes])
	_main.unit_tip.show_units(stack, Vector2(100, 100))
	var card: Node = _main.unit_tip.card
	var tip: String = card.data.get_parsed_text()
	_check(mine[0].name in tip and mine[1].name in tip and "Soldiers" in tip, "pointing at it tells about both units")
	_main.unit_tip.show_units([mine[0]] as Array[Unit], Vector2(100, 100))
	tip = card.data.get_parsed_text()
	_check(["Fighting power", "Strength", "Soldiers", "Ammunition", "Against troops", "Against armour", "Range", "Defence", "Cover here", "Speed", "Sees",
			"Supply", "Upkeep"].all(func(word: String) -> bool: return word in tip) and mine[0].name in card.title.get_parsed_text(),
			"pointing at one unit shows all its numbers")
	mine[1].position = was
	mine[1].previous_position = was
	await _frames(2)
	_check(layer.stack_near(layer.drawn_at(mine[0])).size() == 1, "apart again, they are two pictures")
	_clock.set_paused(false)
	_main.camera.set_zoom_level(0.5)
	await _frames(2)
	_check(mine[0] in layer.stack_near(layer.drawn_at(mine[0]) + Vector2(15, 0)), "zoomed far out, a click beside the small plate still finds the unit")
	_main.camera.set_zoom_level(3.0)
	await _frames(2)

	# The mini map: a click moves the camera there.
	var mini: Control = _main.map_filter.mini
	_mouse_click(mini.get_global_rect().position + mini.size * Vector2(0.25, 0.5))
	await _frames(1)
	var middle: Vector2 = _main._on_map(_main._free_map().get_center())
	_check(absf(middle.x - WorldMap.WIDTH_KM * 0.25) < 20.0 and absf(middle.y - WorldMap.HEIGHT_KM * 0.5) < 20.0,
			"a click on the mini map goes there")
	mini.refresh()
	_check(mini._picture != null, "with dots for the units")
	# Nothing of the frame around the map lies over something else.
	var blocks: Array[Control] = [_main.top_bar, _main.command_bar._strip, _main.command_bar._body, _main.command_bar._map_box, _main.status_strip, _main.notices._buttons.world, _main.notices._buttons.forces]
	var over := false
	for a in blocks:
		for b in blocks:
			over = over or (a != b and a.get_global_rect().intersects(b.get_global_rect()))
	_check(not over, "the blocks around the map do not lie over each other")
	_main.camera.position = mine[0].position
	await _frames(2)

	await _test_command_bar(politics)

	# The fps counter.
	var fps: FpsLabel = _main.fps_label
	_key(KEY_F10)
	await _frames(1)
	var hidden := not fps.visible
	_key(KEY_F10)
	await _frames(1)
	fps.show_numbers(143.6, 8.7)
	_check(hidden and fps.visible and fps.text == "144 fps · slowest frame 9 ms", "F10 hides and shows the frames per second")

	# The map panel: the grid is off until it is switched on.
	var overlay: ShaderMaterial = _main.map_view._overlay()
	_check(not _main.map_filter.grid.button_pressed, "the grid starts switched off")
	_key(KEY_M)
	_check(float(overlay.get_shader_parameter("grid_alpha")) > 0.0, "M shows it")
	_main.map_filter.grid_strength.value = 0.5
	_check(is_equal_approx(overlay.get_shader_parameter("grid_alpha"), 0.5), "the slider makes it stronger")
	_key(KEY_M)
	_check(is_zero_approx(overlay.get_shader_parameter("grid_alpha")), "M hides it again")
	# Drag the slider with the mouse while the grid is off.
	var slider: HSlider = _main.map_filter.grid_strength
	var from := slider.get_global_rect().position + slider.size * Vector2(0.1, 0.5)
	_drag_ui(from, from + Vector2(slider.size.x * 0.8, 0.0))
	await _frames(2)
	_check(slider.value > 0.7 and _main.map_filter.grid.button_pressed, "dragging the slider switches the grid on (%.2f)" % slider.value)
	_check(is_equal_approx(overlay.get_shader_parameter("grid_alpha"), slider.value), "at that strength")
	_key(KEY_M)
	_main.map_filter._mode_buttons[1].pressed.emit()
	_check(_main.map_view.mode == 1, "the map buttons change the map")
	_main.set_map_mode(0)

	# Selecting by type: a double-click, the bar at the bottom, the supply map.
	_main._click(_main.map_view.units.drawn_at(mine[0]), false, true)
	var alike: Array = mine.filter(func(u: Unit) -> bool: return u.kind == mine[0].kind)
	_check(_main.selected.size() == alike.size(), "a double-click selects all %d of that type" % alike.size())
	await _frames(2)
	_main.open_page("forces")
	var bar: HBoxContainer = _main.forces_bar._domains
	var ground: Button = bar.get_child(0)
	_check(ground.text == "Ground %d" % mine.size() and bar.get_child(1).disabled, "the bar counts the ground units")
	ground.pressed.emit()
	_check(_main.selected.size() == mine.size(), "Ground selects them all")
	(_main.forces_bar._row.get_child(1) as Button).pressed.emit()
	_check(_main.selected.size() < mine.size() and _main.selected.all(func(u: Unit) -> bool:
			return u.kind == _main.selected[0].kind), "a type button selects only that type")
	_key(KEY_V)
	await _frames(2)
	_check(_main.supply_layer.visible and _main.supply_layer.texture != null, "V shows the supply map")
	_key(KEY_V)

	# Click a city, then empty sea.
	_main._click(politics.countries[player].capital_position, false)
	await _frames(2)
	_check(_main.selected.is_empty(), "clicking a city shows it instead of units")
	_main._click(Vector2(5, 5), false)
	await _frames(2)

	# The economy window: E opens it, every tab draws, a slider and Buy work.
	var economy: Economy = _main.economy
	var e := economy.of(player)
	_key(KEY_E)
	await _frames(2)
	_check(_main.economy_panel.visible, "E opens the Economy window")
	for tab in 5:
		_main.economy_panel._tabs.current_tab = tab
		await _frames(2)
	(_main.economy_panel._sliders["inc"] as HSlider).value = 20.0
	await _frames(1)
	_check(is_equal_approx(e.taxes.inc, 0.2), "the income tax slider sets the tax")
	# The same with the mouse and the game paused, as a player would do it.
	_clock.set_paused(true)
	_main.economy_panel._tabs.current_tab = 1
	await _frames(3)
	var health: HSlider = _main.economy_panel._sliders["health"]
	var cost_before: float = e.costs.health
	var aim_before := economy.approval_target(player)
	_mouse_click(health.get_global_rect().position + health.size * Vector2(0.5, 0.5))
	await _frames(2)
	_check(e.spending.health > 0.04, "clicking the health slider sets the spending (%.1f%%)" % (e.spending.health * 100.0))
	_check(e.costs.health > cost_before * 2.0, "the cost changes at once, even while paused")
	_check(economy.approval_target(player) > aim_before, "more health care will raise approval")
	economy.set_rate(player, "inc", 5.0)
	_check(is_equal_approx(e.taxes.inc, 0.5), "a tax cannot go above its highest rate")
	economy.set_rate(player, "inc", 0.14)
	_clock.set_paused(false)
	var coal_before: float = e.stock.coal
	(_main.economy_panel._goods_buttons["coal"][0] as Button).pressed.emit()
	_check(e.stock.coal >= coal_before + 9.9, "Buy 10 coal adds it to the store")
	# Place a farm from the Build tab, on a hex where farms may go.
	var spots := economy.buildable_hexes("farm", player)
	_check(spots.size() > 0, "there is somewhere to build a farm")
	var count := economy.facilities.size()
	_main.economy_panel._build_buttons["farm"].pressed.emit()
	await _frames(2)
	_check(_main.facilities.placing == "farm" and not _main.economy_panel.visible, "Place on map starts placing")
	_main.camera.position = HexGrid.center(spots[0])
	await _frames(2)
	_main._click(HexGrid.center(spots[0]), false)
	await _frames(2)
	_check(economy.facilities.size() == count + 1 and _main.facilities.placing == "", "clicking a green hex builds there")
	var farm: Facility = economy.facilities[-1]
	_main._click(farm.position, false)
	await _frames(2)
	_check(_main.selection_panel.visible and _main.selection_panel._facility == farm, "clicking a building shows it")
	_main.start_placing("farm")
	_key(KEY_ESCAPE)
	_check(_main.facilities.placing == "", "Esc cancels placing")
	# Plan a railway from the Build tab: two clicks, with a preview in between.
	_main.economy_panel._build_buttons["rail"].pressed.emit()
	_check(_main.planner.active, "Plan on map starts planning a railway")
	var capital: Vector2 = politics.countries[player].capital_position
	_main._click(capital, false)
	_main.planner.set_hover(mine[2].position)  # mine[0] has a railway already
	await _frames(3)
	_check(_main.planner._line.get("error", "?") == "", "the best line to the mouse is shown")
	_main._click(mine[2].position, false)
	await _frames(3)
	_check(_main.works.projects.any(func(p: RoadWorks.Project) -> bool: return p.side == player)
			and not _main.planner.active, "the second click starts the work")
	_main.start_placing("road")
	_key(KEY_ESCAPE)
	_check(not _main.planner.active, "Esc leaves planning")
	_main.camera.position = mine[0].position

	# Keys: G opens and closes diplomacy, Esc clears the selection.
	_key(KEY_G)
	await _frames(2)
	_check(_main.diplomacy_panel.visible, "G opens the Diplomacy window")
	var enemy: int = politics.neighbours[player][0]
	_main.diplomacy.declare_war(player, enemy)
	_main.diplomacy_panel.refresh()
	await _frames(2)
	_check(politics.at_war(player, enemy), "declaring war works")
	_key(KEY_G)
	await _frames(2)
	_check(not _main.diplomacy_panel.visible, "G closes it again")
	_key(KEY_L)
	await _frames(2)
	_check(_main.government_panel.visible and politics.countries[player].leader.name in _main.government_panel._ruler.text, "L opens the Government window with the leader")
	_key(KEY_G)
	await _frames(2)
	_check(_main.diplomacy_panel.visible and not _main.government_panel.visible, "only one window in the middle is open")
	_main.diplomacy_panel._search.text = politics.countries[3].name
	_main.diplomacy_panel.refresh()
	_check(_main.diplomacy_panel._chosen().size() == 2, "a country can be searched")
	_key(KEY_ESCAPE)
	await _frames(2)
	_check(not _main.diplomacy_panel.visible, "Esc closes it")

	# Attack: right-click an enemy unit.
	var foe: Unit = null
	for u in army.units:
		if u.side == enemy and u.mobile and u.domain == "land":
			foe = u
	foe.visible = true
	foe.seen = true
	await _frames(2)
	_main._click(mine[0].position, false)
	var looked_at: Vector2 = _main.camera.position
	_main.camera.position = foe.position
	await _frames(2)
	_main._order_move(_main.map_view.units.drawn_at(foe))
	_main.camera.position = looked_at
	await _frames(5)
	_check(mine[0].target == foe, "right-clicking an enemy unit attacks it")

	# Pause, then pan the map while paused.
	_clock.set_paused(true)
	var before: Vector2 = _main.camera.position
	Input.action_press("pan_right")
	await _frames(20)
	Input.action_release("pan_right")
	_check(_main.camera.position.x > before.x + 1.0, "the map pans while the game is paused")
	var t: float = _clock.sim_time
	await _frames(10)
	_check(_clock.sim_time == t, "paused: time stands still")

	# Speeds, up to 1000×.
	for i in (_clock.SPEEDS as Array).size():
		_main._unhandled_input(_action("speed_%d" % (i + 1)))
		_clock._unhandled_input(_action("speed_%d" % (i + 1)))
		await _frames(5)
	_check(_clock.speed == 1000 and not _clock.paused, "key 8 gives 1000× speed")
	_clock.set_speed(100)
	var started := Time.get_ticks_msec()
	await _frames(120)
	var ms := Time.get_ticks_msec() - started
	print("      120 frames at 100× with a war on took %d ms" % ms)

	# People: the population map, a village, and a town from the People tab.
	_key(KEY_P)
	await _frames(2)
	_check(_main.population_layer.visible and _main.population_layer.texture != null, "P shows where people live")
	_key(KEY_P)
	_check(not _main.population_layer.visible, "and hides it again")
	var village: Population.Place = null
	for place: Population.Place in _main.economy.people.places:
		if place.city == null and _main.politics.owner[place.hex] == _main.player:
			village = place
	village.villagers = 8000.0
	_main.economy_panel.show_requested.emit(village.position)
	await _frames(3)
	# (The view stops at the map's north and south edge, so it may not be in the middle.)
	var off: Vector2 = Globe.delta(_main.camera.position, village.position) * _main.camera.zoom_level()
	print("      %s is %d, %d pixels from the middle; it lies %d km from the south edge" % [village.name, off.x, off.y,
			WorldMap.HEIGHT_KM - village.position.y])
	_check(absf(off.x) < 5.0 and absf(off.y) < root.get_visible_rect().size.y / 2.0, "a place in the People tab can be shown on the map")
	_main._click(village.position, false)
	await _frames(1)
	_check(village.name in _main.selection_panel._text.text, "a click on a village shows it")
	village.city = null
	village.villagers = 30000.0
	_main.economy.people._check_size(village, 19000.0, 30000.0)
	await _frames(2)
	_check("Town" in _main.selection_panel._text.text, "and it becomes a town while you watch")

	# What units do by themselves.
	var field: Array[Unit] = []
	for u: Unit in _main.army.units:
		if u.side == _main.player and u.mobile:
			field.append(u)
	_main._select(field)
	_main.army_ai.set_stance(field, Unit.Stance.DEFEND)
	await _frames(2)
	_check(_main.forces_bar._stance_row.visible and _main.forces_bar.shared_stance() == Unit.Stance.DEFEND,
			"the stance buttons show, and show what the units do")
	_key(KEY_T)
	_check(field.all(func(u: Unit) -> bool: return u.stance == Unit.Stance.ATTACK), "T sets them to Attack")
	_main.forces_bar._stance_buttons[Unit.Stance.RESERVE].pressed.emit()
	_check(field.all(func(u: Unit) -> bool: return u.stance == Unit.Stance.RESERVE), "the button sets them to Reserve")
	_key(KEY_H)
	_check(field.all(func(u: Unit) -> bool: return u.stance == Unit.Stance.HOLD), "halting makes them hold")
	_main._select([] as Array[Unit])
	await _frames(1)
	_check(not _main.forces_bar._stance_row.visible, "with nothing selected the stance buttons hide")

	# Map modes and fog.
	for i in 4:
		_main.set_map_mode(i)
		await _frames(1)
	if _main.selection_panel.visible:
		_key(KEY_ESCAPE)
	_check(not _main.menu.visible, "Esc with something selected does not open the menu")
	await _frames(2)

	# The Production window: B opens it, Build fills the queue, Cancel empties it.
	var window: Node = _main.production_panel
	var me: int = army.player
	economy.of(me).treasury = 5000.0
	economy.of(me).stock.mil = 500.0
	_key(KEY_B)
	await _frames(2)
	_check(window.visible, "B opens the Production window")
	var base: Facility = window.picked()
	_check(base != null and base.kind == "armybase" and base.owner == me, "it shows the player's own army base")
	window._make("infantry")
	window._make("artillery")
	await _frames(2)
	_check(base.queue.size() == 2 and base.paid, "Build puts units in the queue, and the first starts")
	_check(window._bars[base][0] != null and window._bars[base][1].text.contains("days left"), "the window shows how long it takes: %s" % window._bars[base][1].text)
	var buttons: Array = window.find_children("*", "Button", true, false).filter(
			func(b: Button) -> bool: return b.text == "Cancel")
	_check(buttons.size() == 2, "each unit in the queue has a Cancel button")
	var ticks: Array = window.find_children("*", "CheckBox", true, false)
	_check(ticks.size() == 2, "and its own Repeat box")
	ticks[1].button_pressed = true
	await _frames(2)
	_check(base.repeats == ([false, true] as Array[bool]), "which repeats that unit only")
	buttons = window.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Cancel")
	buttons[1].pressed.emit()
	await _frames(2)
	_check(base.queue.size() == 1, "and it takes the unit out")
	for tab in [1, 2, 0]:
		window._tabs.current_tab = tab
		await _frames(2)
	_key(KEY_ESCAPE)
	await _frames(2)
	_check(not window.visible, "Escape closes it")
	# A unit on top of a building: both can be clicked.
	var guard: Unit = army.units.filter(func(u: Unit) -> bool: return u.side == me and u.mobile and u.domain == "land")[0]
	army.halt(guard)
	var was_at := guard.position
	guard.position = base.position
	guard.previous_position = base.position
	_main.camera.go_to(base.position)
	_main.camera.set_zoom_level(2.0)
	await _frames(40)
	var layer2: Node = _main.map_view.units
	var beside: Vector2 = Globe.delta(base.position, layer2.drawn_at(guard))
	_check(beside.y > 1.0 and beside.length() < 5.0, "a unit on a building stands on the lower half of its hex (%.1f km down)" % beside.y)
	_main._click(base.position, false)
	_check(_main.selection_panel.shown_facility() == base and _main.selected.is_empty(), "a click on the building shows the building")
	_main._click(layer2.drawn_at(guard), false)
	_check(guard in _main.selected, "a click on the unit selects the unit")
	_main._select([guard] as Array[Unit])
	_check(_main._means_building(layer2.drawn_at(guard), base, [guard] as Array[Unit]),
			"where they are too close together, a second click goes on to the building")
	guard.position = was_at
	guard.previous_position = was_at
	_main.map_view.units.visible = false  # so that no unit stands in front of the base
	_main._click(base.position, false)
	await _frames(2)
	if _main.selection_panel.shown_facility() == base:
		_main._click(base.position, false)
		await _frames(2)
		_check(window.visible and window.picked() == base, "clicking the base twice opens it again")
	_key(KEY_ESCAPE)

	# The research window: R opens it, a double-click puts a technology on the list.
	_key(KEY_R)
	await _frames(3)
	var lab: Node = _main.research_panel
	var research: Research = economy.research
	_check(lab.visible and not window.visible, "R opens the Research window")
	lab._tabs.current_tab = 2
	await _frames(3)
	_check(lab._nations.columns()[0] == me and lab._nations.columns().size() >= 7, "the Nations tab compares the countries, the player first: %s" % lab._nations.summary())
	lab._nations.picked.emit("radar")
	_check(lab.chosen == "radar" and "Milestone" in lab._details.text, "a click on a milestone tells about it")
	lab._tabs.current_tab = 0
	lab._auto.units.button_pressed = true
	await _frames(2)
	_check(economy.of(me).auto_research.units and research.active(me).size() == 2, "Auto research for arms gives both centres work")
	_check(not economy.of(me).auto_research.technology and not lab._auto.technology.button_pressed, "technology is a switch of its own")
	lab._auto.units.button_pressed = false
	economy.of(me).research_queue.clear()
	lab.want("motor_infantry")
	await _frames(3)
	_check("motor_infantry" in economy.of(me).research_queue and lab._bars.size() == 2, "a technology goes on the list, and two centres work")
	lab._tabs.current_tab = 1
	await _frames(2)
	var tree: Control = lab._trees[1]
	tree.picked.emit(tree._at((tree._cards["tank_main"] as Rect2).get_center()))
	await _frames(2)
	_check(lab.chosen == "tank_main" and ("Centurion" in lab._details.text or "T-55" in lab._details.text), "a click shows the model: Centurion or T-55 tanks")
	lab._start.pressed.emit()
	_check("tank_main" in economy.of(me).research_queue, "the button puts it on the list")
	lab.want("tank_main")
	_check("tank_main" not in economy.of(me).research_queue, "and takes it off")
	lab.choose("sea_2")
	await _frames(2)
	_check(lab._start.visible and "Torpedoes" in lab._details.text, "warships can be chosen, with their guns and torpedoes")
	lab.choose("air_3")
	await _frames(2)
	_check(lab._start.visible and "Against aircraft" in lab._details.text, "aircraft can, with their own numbers")
	lab._slider.value = 5.0
	_check(is_equal_approx(economy.of(me).spending.rnd, 0.05), "the slider sets the spending")
	_key(KEY_ESCAPE)
	await _frames(1)
	_check(not lab.visible, "Escape closes it")
	# A new model: it can be built, and old units can get it.
	for id: String in research.missing(me, "machine_guns") + (["machine_guns", "diesel_rail"] as Array[String]):
		research.learn(me, id)
	_key(KEY_E)
	await _frames(3)
	_check(_main.economy_panel.find_children("*", "RichTextLabel", true, false).any(func(t: RichTextLabel) -> bool:
			return "Diesel railway" in t.text), "the Build tab offers diesel railways")
	_key(KEY_B)
	await _frames(3)
	var old := army.units.filter(func(u: Unit) -> bool: return u.side == me and u.kind == "infantry").size()
	window._refit("infantry", 1000)
	await _frames(3)
	var busy := army.units.filter(func(u: Unit) -> bool: return u.side == me and u.refit_to == "infantry_mg").size()
	_check(old > 0 and busy == old, "All gives every infantry division machine guns (%d)" % busy)
	# Several bases share the work.
	economy._add(me, "armybase", economy.buildable_hexes("armybase", me)[0], true)
	await _frames(3)
	window.refresh()
	_check(window.picked() == null, "with two bases neither is picked: they share")
	window._make("infantry_mg")
	window._make("infantry_mg")
	await _frames(2)
	_check(economy.production.places(me, "land").all(func(f: Facility) -> bool: return not f.queue.is_empty()), "both get work")
	_key(KEY_ESCAPE)
	await _frames(1)

	# The Soldiers tab: the slider sets military service.
	_key(KEY_B)
	window._tabs.current_tab = window._tabs.get_tab_count() - 1
	await _frames(2)
	_check("Reserve" in window._soldiers.text and window.picked() == null, "the Soldiers tab shows the reserve")
	window._service.value = 6.0
	await _frames(2)
	_check(is_equal_approx(economy.of(me).service, 0.06), "its slider changes military service")
	_key(KEY_ESCAPE)

	# The alert buttons.
	var alert: Node = _main.alert_panel
	_check(alert.visible and alert._buttons.air[1].disabled and not alert._buttons.land[3].disabled,
			"alert buttons for the ground forces; air and sea are grey")
	var own_orders: int = _main.army_ai.alerts.by_hand().size()
	_check(own_orders > 0 and alert._hand_back.visible, "%d units are on the player's own orders" % own_orders)
	alert._hand_back.pressed.emit()
	alert._buttons.land[0].pressed.emit()
	_check(politics.countries[me].alert.land == Alerts.Level.NONE, "the None button")
	alert._buttons.land[3].pressed.emit()
	await _frames(2)
	_check(politics.countries[me].alert.land == 2 and alert._buttons.land[3].button_pressed, "the Full button sets full alert")
	_check(_main.army_ai.alerts.by_hand().is_empty() and not alert._hand_back.visible, "and the units are handed back")
	_main._select(army.units.filter(func(u: Unit) -> bool: return u.side == me and u.mobile))
	_check(_main.forces_bar._follow.button_pressed, "the bar shows that they follow the alert level")
	_key(KEY_T)
	_check(not _main.forces_bar._follow.button_pressed, "a stance takes them out of it")
	_main.forces_bar._follow.pressed.emit()
	await _frames(2)
	_check(_main.army_ai.alerts.by_hand().is_empty(), "the Follow alert button puts them back")

	# Aircraft: a right-click patrols, bombs or moves them.
	_clock.set_paused(true)
	_main._give_aircraft(me, 3)
	await _frames(3)
	var wings: Array[Unit] = _main.selected
	_check(wings.size() == 3 and wings.all(func(u: Unit) -> bool: return u.domain == "air" and u.base != null),
			"an airfield with three aircraft units is selected")
	alert.refresh()
	_check(not alert._buttons.air[1].disabled, "the Air alert buttons work now")
	_check("ready to take off" in _main.selection_panel.status(wings[0]), "they are ready: %s" % _main.selection_panel.status(wings[0]))
	var home: Facility = wings[0].base
	_main._order_move(army._towards(home.position, politics.countries[me].cities[1].position, 60.0))
	_check(wings.all(func(u: Unit) -> bool: return u.mission == "patrol"), "a right-click on the map: they patrol there")
	_main._halt_selected()
	_check(wings.all(func(u: Unit) -> bool: return u.mission == "" and u.stance == Unit.Stance.HOLD), "H calls them home")
	var foes: Array[int] = _main.diplomacy.enemies_of(me)
	if foes.is_empty():
		foes = [politics.neighbours[me][0]]
		_main.diplomacy.declare_war(me, foes[0])
	var goal: Facility = null
	for f in economy.facilities:
		if f.owner == foes[0] and _main.map_view.units.unit_near(f.position) == null and _main.facilities.facility_near(f.position) == f:
			goal = f
			break
	for u in wings:
		u.fuel_km = 100000.0
	_main._order_move(goal.position)
	_check(wings.filter(func(u: Unit) -> bool: return u.mission == "strike" and u.target_building == goal).size() == 2 \
			and wings.any(func(u: Unit) -> bool: return u.mission == "patrol"),
			"on an enemy building: fighters and bombers bomb it, the scout watches")
	_main.selection_panel.show_facility(home)
	_check("Home of 3 of at most 5" in _main.selection_panel._text.text, "the airfield says who lives there")

	_check(_errors.count == 0, "no errors while playing (%d)" % _errors.count)
	print("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _mouse_click(at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = pressed
		root.push_input(e, true)


## Drag with the left button through the whole user interface.
func _drag_ui(from: Vector2, to: Vector2) -> void:
	for step in 4:
		var e: InputEventMouse = InputEventMouseMotion.new() if step in [1, 2] else InputEventMouseButton.new()
		e.position = from.lerp(to, [0.0, 0.5, 1.0, 1.0][step])
		e.global_position = e.position
		if e is InputEventMouseButton:
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = step == 0
		else:
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(e, true)


## Drag with the left button and Shift held.
func _drag(from: Vector2, to: Vector2) -> void:
	for step in 3:
		var e: InputEventMouse = InputEventMouseMotion.new() if step == 1 else InputEventMouseButton.new()
		e.position = from if step == 0 else to
		e.shift_pressed = true
		if e is InputEventMouseButton:
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = step == 0
		_main.camera._unhandled_input(e)
		_main._unhandled_input(e)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	_main._unhandled_input(e)


func _action(name: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	return e


## Everything is chosen first; only Begin makes the map.
func _test_start_screen() -> void:
	await _frames(3)
	var screen: Node = _main.start_screen
	_check(_main.choosing and screen.visible and not _main._is_set_up and _main.politics.countries.is_empty(),
			"the start screen shows first, and nothing has been made for it")
	var t0: float = _clock.sim_time
	_clock._unhandled_input(_action("toggle_pause"))
	_clock.set_speed(10)
	await _frames(10)
	_check(_clock.paused and _clock.sim_time == t0, "time does not run on the start screen")
	screen.choose(2)
	screen._dates["1939"].pressed.emit()
	_check("1 September 1939" in screen._intro.text and screen.pick == 2 and "Technology" in screen._nations._about.text,
			"the start screen shows the countries of the date that is picked")
	screen._maps["earth"].pressed.emit()
	var in_1939: int = screen.atlas.country_list().size()
	screen.choose(screen.atlas.country_list().filter(func(c: Country) -> bool: return c.name == "Poland")[0].id)
	_check("At war with" in screen._nations._about.text and "Warsaw" in screen._nations._about.text, "on the Earth, too: " + screen._nations._about.get_parsed_text().get_slice("\n", 1))
	screen._dates["2020"].pressed.emit()
	_check(screen.atlas.country_list().size() > in_1939 + 50 and screen.atlas.countries[screen.pick].name == "Poland",
			"another date has other countries, and the same one stays picked")
	_check(screen.took < 500.0, "and shows them at once: %d ms" % screen.took)
	var middle: Vector2 = screen._view.size / 2.0
	_check(screen._view.country_at(middle) == screen.pick, "the map of the start screen shows the country in its middle")
	screen._view.picked.emit(3)
	_check(screen.pick == 3, "clicking a country on the map picks it")
	_check(not _main._is_set_up and _main.politics.countries.is_empty(), "and still nothing has been made")
	screen._maps["continent"].pressed.emit()
	screen._dates["1900"].pressed.emit()
	screen.choose(2)
	var often: Button = screen.find_child("coups_None", true, false)
	often.pressed.emit()
	var old := _main
	screen._begin.pressed.emit()
	while current_scene == null or current_scene == old:
		await process_frame
	_main = current_scene
	while not _main._map_shown:
		await process_frame
	await _frames(6)
	_check(_main._is_set_up and _main.diplomacy.chances.coups == 0.0 and _main.diplomacy.chances.strikes == 1.0,
			"Begin makes the game, with the chances that were picked")
	_check(StartScreen.last.player == 2, "the start screen remembers the choice")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print(("PASS  " if ok else "FAIL  ") + what)


## The tabs of the command bar, hiding it, the news icons and the plates.
func _test_command_bar(politics: PoliticalMap) -> void:
	var bar: Control = _main.command_bar
	_main._select([] as Array[Unit])
	_main.open_page("money")
	for id: String in bar.pages:
		(bar.tabs[id] as Button).pressed.emit()
		await _frames(1)
		_check(bar.open == id and (bar.pages[id] as Control).is_visible_in_tree(), "the tab %s opens its page" % id)
		_check(bar._body.get_combined_minimum_size().y <= bar.PAGE_HIGH, "%s fits in the bar (%d high)" % [id, bar._body.get_combined_minimum_size().y])
	_main.open_page("money")
	var free: float = _main._free_map().size.y
	_key(KEY_TAB)
	_check(bar.is_down() and not bar._body.visible and _main._free_map().size.y > free + 150.0, "Tab hides the bar: more of the map")
	bar.fold_button.pressed.emit()
	_check(not bar.is_down() and bar.open == "money" and bar._body.visible, "the button brings it back")
	(bar.tabs.money as Button).pressed.emit()
	_check(bar.is_down(), "a click on the open tab hides it too")
	_main.open_window("economy", 1)
	(bar.tabs.state as Button).pressed.emit()
	_check(not bar.is_down() and bar.open == "state" and not _main.economy_panel.visible, "another tab brings it up, and closes the big window")
	_main.open_window("economy", 2)
	_check(bar.is_down() and _main.economy_panel._tabs.current_tab == 2, "a big window opens on the right tab, and the bar makes room")
	_key(KEY_ESCAPE)
	_check(not bar.is_down() and not _main.economy_panel.visible, "and comes back after it")
	_main.open_page("land")

	# The news.
	var news: Control = _main.notices
	var town := politics.capital_of(_main.player)
	news.clear()
	_main._hear("%s captured by Nobody." % town.name, "bad", "forces")
	_main._hear("1st Infantry Div reached its position.", "", "forces")
	_check(news.unread("forces") == 1, "bad news about the army is counted, an arrival is not")
	_check(_main.finder.find("%s captured by Nobody." % town.name) == town.position, "the news knows the place it is about")
	news.show_list("forces")
	await _frames(2)
	_check(news.unread("forces") == 0 and news._list.visible, "opening the list reads it")
	news.warn("goods", "coal", "Short of coal")
	_check(news.unread("goods") == 1, "a warning stays")
	news.warn("goods", "coal", "")
	_check(news.unread("goods") == 0, "until it is over")
	var kept: Dictionary = news.pack()
	news.clear()
	_check(news._news.forces.is_empty() and news.open == "", "the list can be cleared")
	news.unpack(kept)
	_check(news._news.forces.size() == 1, "a saved game keeps the news")
	news.clear()

	# The plates at the capitals.
	var names: Node = _main.map_view.political
	var was: float = _main.camera.zoom_level()
	for far: bool in [true, false]:
		_main.camera.set_zoom_level(0.5 if far else 1.5)
		_main.show_on_map(town.position)
		await _frames(3)
		var mine: Array = names._shown_plates.filter(func(plate: Array) -> bool: return plate[0].id == _main.player)
		_check(mine.size() == 1 and (politics.countries[_main.player].name if far else town.name) in mine[0][1],
				"the plate at the capital has the name of the %s" % ("country" if far else "capital"))
	_main.camera.set_zoom_level(was)


## Theaters (Z), and sandbox mode with its window (C).
func _test_new_windows(army: Army, politics: PoliticalMap, player: int) -> void:
	_key(KEY_Z)
	await _frames(2)
	var window: Node = _main.theater_panel
	_check(window.visible and _main.theater_layer.visible, "Z opens the Theaters window and draws them on the map")
	_check(window.whole and window.theater >= 0 and politics.countries[player].name in window._text.get_parsed_text(), "it begins with the theater of the capital")
	window._pages[1].pressed.emit()
	_main._click(politics.countries[player].capital_position, false)
	_check(not window.whole and window.zone >= 0 and politics.capital_of(player).name in window._text.get_parsed_text(), "a click on the map picks a battle zone")
	_check(window._buttons.size() == _main.army_ai.alerts.theaters.theaters[window.theater].zones.size(), "the list has the %d battle zones of the theater" % window._buttons.size())
	window._choices.priority[3].pressed.emit()
	window._choices.focus[Theaters.Focus.OFFENSIVE].pressed.emit()
	var theaters: Theaters = _main.army_ai.alerts.theaters
	_check(theaters.priority_of_zone(player, window.zone) == 3 and theaters.focus_of(player, window.zone) == Theaters.Focus.OFFENSIVE
			and window._choices.priority[3].button_pressed and not window._only_theaters.visible, "its buttons set the priority and the focus")
	window._pages[0].pressed.emit()
	window._choices.priority[0].pressed.emit()
	window._choices.envoys[2].pressed.emit()
	window._choices.spies[1].pressed.emit()
	window._choices.garrison[Theaters.Garrison.MOST].pressed.emit()
	window._choices.repair[0].pressed.emit()
	_check(theaters.theater_priority[player].values() == [0] and window._only_theaters.visible, "a theater has a priority too")
	_check(theaters.envoys_of(player, window.theater) == 2 and theaters.spies_of(player, window.theater) == 1,
			"and a diplomatic focus and an espionage priority")
	_check(theaters.zone_garrison[player].size() == theaters.theaters[window.theater].zones.size()
			and not theaters.repairs(player, theaters.theaters[window.theater].zones[0]), "its garrisons and repairs are those of all its zones")
	_check(window._release.disabled, "there is no disloyal land to release at the start")
	window._buttons.values()[-1].pressed.emit()
	_check(window.theater == window._buttons.keys()[-1], "the list picks a theater")
	theaters.clear(player)
	_main.army_ai.alerts.assign(player)
	_key(KEY_Z)
	_check(not window.visible and not _main.theater_layer.visible, "Z closes it")

	# The measuring tape.
	var tape: Node = _main.tools
	var from := politics.countries[player].capital_position
	_key(KEY_X)
	_main._click(from, false)
	_main._click(from + Vector2(30, 0), false)
	_main._click(from + Vector2(30, 40), false)
	_check(tape.measuring and is_equal_approx(tape.length(), 70.0) and is_equal_approx(tape.area(), 600.0),
			"X measures: 30 km and 40 km are %.0f km" % tape.length())
	_main._order_move(from)
	_check(is_equal_approx(tape.length(), 30.0), "a right-click takes the last point back")
	_main._click(Vector2(5110, 1000), false)
	tape.points.clear()
	_main._click(Vector2(5110, 1000), false)
	_main._click(Vector2(10, 1000), false)
	_check(is_equal_approx(tape.length(), 20.0), "it measures the short way around the world")
	_key(KEY_X)
	_check(not tape.measuring and not _main.map_filter.measure.button_pressed, "X puts the tape away")

	var panel: Node = _main.sandbox_panel
	_key(KEY_C)
	_check(not panel.visible and not _main.command_bar.tabs.sandbox.visible, "no sandbox window in a normal game")
	_main.menu.open("sandbox")
	await _frames(1)
	var switch: Button = _main.menu._content.get_child(0)
	switch.pressed.emit()
	await _frames(2)
	_check(panel.visible and army.cheats.sandbox and _main.command_bar.tabs.sandbox.visible, "the menu switches sandbox mode on")
	for i in 8:
		panel._page_buttons[i].pressed.emit()
		await _frames(1)
	_check(panel.get_global_rect().size.x < 460.0 and not panel.get_global_rect().intersects(_main.command_bar._body.get_global_rect()) and not panel.get_global_rect().intersects(_main.notices._buttons.world.get_global_rect()), "its pages fit in the window")
	panel.show_page(0)
	var enemy: int = politics.neighbours[player][0]
	panel.pick_side(enemy)
	var count := army.of_side(enemy).size()
	panel._count = 10
	panel._tool_buttons.units.pressed.emit()
	var at: Vector2 = politics.countries[player].capital_position + Vector2(60, 0)
	_main._click(at, false)
	_check(army.of_side(enemy).size() == count + 10, "a click puts ten enemy units on the map")
	_key(KEY_ESCAPE)
	_check(panel.tool == "" and panel.visible, "Esc ends the tool, not the window")
	var made: Array[Unit] = army.of_side(enemy).slice(count)
	_main._select(made)
	panel._tool_buttons.move.pressed.emit()
	_main._click(politics.countries[enemy].capital_position, false)
	_check(Globe.distance(made[0].position, politics.countries[enemy].capital_position) < 30.0 and panel.tool == "", "Move puts them somewhere else")
	_main.sandbox.remove(made)
	_main._select([] as Array[Unit])
	# Painting: with the mouse, by dragging.
	_main.camera.go_to(politics.countries[enemy].capital_position)
	_main.camera.set_zoom_level(1.0)
	panel.pick_side(player)
	panel.show_page(3)
	panel._brush_buttons[1].pressed.emit()
	await _frames(2)
	var land := politics.countries[player].land
	var before: Vector2 = _main.camera.position
	var middle: Vector2 = root.get_canvas_transform() * politics.countries[enemy].capital_position
	_drag_ui(middle + Vector2(-60, 40), middle + Vector2(80, 60))
	await _frames(1)
	_check(politics.countries[player].land > land + 20 and _main.camera.position == before, "dragging paints land and leaves the camera alone (%d hexes)" % (politics.countries[player].land - land))
	panel.pick_side(enemy)
	_drag_ui(middle + Vector2(-60, 40), middle + Vector2(80, 60))
	_main._order_move(Vector2(1000, 1000))
	_check(panel.tool == "", "a right-click ends the tool")
	# One hex, and a whole country.
	panel.pick_side(player)
	panel._brush_buttons[0].pressed.emit()
	var one := HexGrid.hex_at(politics.countries[enemy].capital_position.x, politics.countries[enemy].capital_position.y)
	while politics.owner_of(one) == player:
		one += 1
	land = politics.countries[player].land
	panel.use(HexGrid.center(one))
	_check(politics.countries[player].land == land + 1 and politics.owner_of(one) == player, "One hex claims just that hex")
	panel.pick_side(enemy)
	panel.use(HexGrid.center(one))
	var last := 8
	while last in [player, enemy] or politics.countries[last].surrendered:
		last -= 1
	panel.pick_side(player)
	panel._brush_buttons[4].pressed.emit()
	_check(not panel.paints(), "claiming a country is a click, not a drag")
	_main._click(politics.countries[last].capital_position, false)
	_check(politics.countries[last].surrendered and politics.countries[last].land == 0, "Country claims all of %s" % politics.countries[last].name)
	panel.set_tool("")
	var release: Node = _main.theater_panel
	_main.show_zones(true)
	for t in _main.army_ai.alerts.theaters.theaters.size():
		if _main.army_ai.alerts.theaters.theaters[t].country == last:
			release.theater = t
			release.show_page(true)
			if not release._release.disabled:
				release._release.pressed.emit()
	_check(not politics.countries[last].surrendered and politics.countries[last].land == politics.countries[last].start_land,
			"Release gives all of it back")
	_main.show_zones(false)
	# Money, rules and what is held.
	panel.pick_side(player)
	panel._rule_boxes.unhurt.button_pressed = true
	_check(army.cheats.has("unhurt", player) and not army.cheats.has("unhurt", enemy), "a tick sets a rule for the country at the top")
	panel._rule_boxes.unhurt.button_pressed = false
	_main.camera.set_zoom_level(0.5)
	panel._see_all.button_pressed = true
	_check(army.cheats.see_all and not _main.map_filter.fog.button_pressed, "See everything takes the fog away")
	panel._see_all.button_pressed = false
	panel._held_sliders.approval.value = 88.0
	_check(_main.economy.of(player).approval == 88.0 and army.cheats.is_held(player, "approval"), "the slider holds approval")
	panel._held_boxes.approval.button_pressed = false
	_check(not army.cheats.is_held(player, "approval"), "and the tick lets it go")
	# Time.
	var then: float = _clock.sim_time
	panel.jump_wanted.emit(1)
	_check(_main.jump_box.visible and _clock.locked, "jumping ahead")
	var frames := 0
	while _main._jump > 0.0 and frames < 2000:
		await process_frame
		frames += 1
	_check(absf(_clock.sim_time - then - 288.0) < 1.0 and not _clock.locked and not _main.jump_box.visible, "one day later, in %d frames" % frames)
	_main.jump_ahead(3650)
	_key(KEY_ESCAPE)
	_check(_main._jump <= 0.0 and not _clock.locked, "Esc stops it")
	_key(KEY_C)
	_check(not panel.visible, "C closes the window")
	army.cheats.sandbox = false
	_main.menu.is_sandbox = false
	_main.top_bar.show_playing(true)
	_main.message_log.clear()
	_clock.set_paused(false)
