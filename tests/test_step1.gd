## Automated check for step 1. Runs without a window:
##   Godot_console.exe --headless --path . --script res://tests/test_step1.gd
## Prints PASS or FAIL lines and exits with code 0 if everything passed.
extends SceneTree

var _failures := 0


func _initialize() -> void:
	# Autoloads are not created for --script runs, so load the clock ourselves.
	var clock: Node = load("res://scripts/core/game_clock.gd").new()
	root.add_child(clock)

	_check(clock.date_text() == "1 Jan 1900 · 00:00", "start date is " + clock.date_text())

	# 12 sim seconds x 5 minutes = 60 minutes later.
	clock.sim_time = 12.0
	_check(clock.date_text() == "1 Jan 1900 · 01:00", "one hour later is " + clock.date_text())

	# Fixed steps: 0.05 s of real time at 10x speed = 0.5 sim seconds = 25 steps.
	clock.sim_time = 0.0
	clock.set_speed(10)
	var steps := [0]
	clock.sim_step.connect(func(_dt): steps[0] += 1)
	clock._process(0.05)
	_check(steps[0] == 25, "10x speed gives %d steps per 0.05 s (want 25)" % steps[0])

	clock.set_paused(true)
	clock._process(0.05)
	_check(steps[0] == 25, "no steps while paused")

	# At the highest speed a frame stops in time when the computer cannot keep up.
	for connection in clock.sim_step.get_connections():
		clock.sim_step.disconnect(connection.callable)
	clock.sim_step.connect(func(_dt): OS.delay_usec(200))
	clock.set_speed(1000)
	var began := Time.get_ticks_msec()
	clock._process(0.05)
	var ms := Time.get_ticks_msec() - began
	_check(ms < 200, "at 1000× a slow frame is cut short (%d ms instead of 500)" % ms)
	_check(clock.real_speed < 1000.0, "and the clock knows that it falls behind")
	clock.set_paused(true)

	for action in ["toggle_pause", "speed_1", "speed_2", "speed_3", "speed_4", "speed_7", "speed_8"]:
		_check(InputMap.has_action(action) and InputMap.action_get_events(action).size() == 1,
				"input action " + action)

	print("ALL PASSED" if _failures == 0 else "%d FAILED" % _failures)
	quit(1 if _failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_failures += 1
