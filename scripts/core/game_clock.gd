## GameClock: the game's sense of time.
##
## This script is an "autoload" (Godot's name for a global singleton): Godot
## creates it once when the game starts, and every other script can reach it
## by name, for example `GameClock.paused` or `GameClock.date_text()`.
##
## How time works (ported from the browser prototype):
## - "Sim seconds" are seconds of simulation at 1x speed.
## - 1 sim second = 5 minutes of in-game time (MINUTES_PER_SIM_SECOND).
## - At 2x, 5x or 10x speed, more sim seconds pass per real second.
## - The simulation advances in small fixed steps (STEP_SECONDS) so that fast
##   speeds do not make missiles or units skip over each other.
extends Node

## Emitted once for every fixed simulation step. Game systems (units,
## missiles, economy) will connect to this and update themselves.
signal sim_step(dt: float)
## Emitted when the speed changes or the game is paused or unpaused,
## so the user interface can update its buttons.
signal speed_changed(speed: int, paused: bool)

## The speeds the player can pick, in order. Keys 1 to 8 select them.
const SPEEDS: Array[int] = [1, 2, 5, 10, 50, 100, 500, 1000]
## Above this speed a computer may not keep up. Then a frame works for so many
## milliseconds at most (GameSettings.frame_budget) and the rest is let go: time
## passes a little slower, but the screen stays smooth. (The results stay the
## same: every step is made.)
const SURE_SPEED := 10
## In-game minutes that pass per sim second (the prototype's TM = 5).
const MINUTES_PER_SIM_SECOND := 5.0
## Size of one fixed simulation step, in sim seconds (the prototype used 0.02).
const STEP_SECONDS := 0.02
## A slow frame never advances more than this much real time, so the game
## does not jump forward after a hiccup (the prototype capped it at 0.05).
const MAX_FRAME_SECONDS := 0.05

## What the clock counts from, and the first date a game can start (see Starts
## for later ones): 1 January 1900, 00:00. (The prototype started in 1965;
## the owner chose 1900 so the game begins at the start of the research tree.)
const START_DATE := {"year": 1900, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0}

const MONTH_NAMES := ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
		"Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

## Total sim seconds since 1 January 1900.
var sim_time := 0.0
## Current speed multiplier (one of SPEEDS).
var speed := 1
## How fast time really passed lately, as a multiplier (see SURE_SPEED).
var real_speed := 1.0
## When true, no simulation steps happen.
var paused := false
## While true (on the start screen), the clock stays paused: the keys do
## nothing and set_speed only remembers the speed.
var locked := false

# Start date as seconds since 1 January 1970 (negative for earlier dates).
var _start_unix := Time.get_unix_time_from_datetime_dict(START_DATE)
# Real time waiting to be turned into fixed steps.
var _leftover := 0.0


## Keys 1 to 6 are in the project settings; the others are added here.
func _init() -> void:
	for i in SPEEDS.size():
		var action := "speed_%d" % (i + 1)
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var key := InputEventKey.new()
			key.physical_keycode = (KEY_1 + i) as Key
			InputMap.action_add_event(action, key)


## Godot calls this every frame. `delta` is the real time since the last frame.
func _process(delta: float) -> void:
	if paused:
		return
	_leftover += minf(delta, MAX_FRAME_SECONDS) * speed
	var before := sim_time
	var began := Time.get_ticks_usec()
	# The tiny 1e-9 allowance stops rounding errors (0.5 / 0.02 = 24.9999...)
	# from losing a step now and then.
	while _leftover >= STEP_SECONDS - 1e-9:
		_leftover -= STEP_SECONDS
		sim_time += STEP_SECONDS
		sim_step.emit(STEP_SECONDS)
		if speed > SURE_SPEED and Time.get_ticks_usec() - began > GameSettings.frame_budget * 1000:
			_leftover = 0.0
			break
	if delta > 0.0:  # an average over about a second
		real_speed = lerpf(real_speed, (sim_time - before) / delta, minf(1.0, delta))


## Work as fast as the computer can until a moment in time, for so many real
## milliseconds. Returns true once it is there. (Sandbox mode jumps ahead with it.)
func run_until(until: float, budget_ms: float) -> bool:
	var began := Time.get_ticks_usec()
	while sim_time < until - 1e-9 and Time.get_ticks_usec() - began < budget_ms * 1000.0:
		sim_time += STEP_SECONDS
		sim_step.emit(STEP_SECONDS)
	return sim_time >= until - 1e-9


## Keyboard shortcuts: Space pauses, 1 to 8 pick a speed.
## `_unhandled_input` only receives keys that the user interface did not use.
func _unhandled_input(event: InputEvent) -> void:
	if locked:
		return
	if event.is_action_pressed("toggle_pause"):
		set_paused(not paused)
	for i in SPEEDS.size():
		if event.is_action_pressed("speed_%d" % (i + 1)):
			set_speed(SPEEDS[i])


func set_speed(new_speed: int) -> void:
	speed = new_speed
	real_speed = new_speed
	paused = locked
	speed_changed.emit(speed, paused)


func set_paused(value: bool) -> void:
	paused = value or locked
	speed_changed.emit(speed, paused)


## Go to a moment in time (a saved game is loaded, or a new one starts).
func start_at(new_time: float) -> void:
	sim_time = new_time
	_leftover = 0.0


## Start a new game on a date, in seconds since 1 January 1970. The clock keeps
## counting from 1900, so that saved games need to know nothing else.
func start_on(unix: int) -> void:
	start_at((unix - _start_unix) / 60.0 / MINUTES_PER_SIM_SECOND)


## In-game minutes since 1 January 1900.
func game_minutes() -> float:
	return sim_time * MINUTES_PER_SIM_SECOND


## The current in-game date as a dictionary with year, month, day, hour, minute.
func date() -> Dictionary:
	return date_at(sim_time)


## The date at another moment, in sim seconds since 1 January 1900.
func date_at(time: float) -> Dictionary:
	var unix := _start_unix + int(time * MINUTES_PER_SIM_SECOND * 60.0)
	return Time.get_datetime_dict_from_unix_time(unix)


## The current date as text, like "1 Jan 1900 · 00:00" (the prototype's format).
func date_text() -> String:
	var d := date()
	return "%d %s %d · %02d:%02d" % [d.day, MONTH_NAMES[d.month - 1], d.year, d.hour, d.minute]
