## Main: the scene Godot opens when you press Play.
##
## For now it only shows a status line, to prove that the project, the clock
## and the keyboard shortcuts work. In step 2 the map is added here.
extends Node

# `@onready` means "look this node up once the scene is ready".
# The `$` path names a child node in main.tscn.
@onready var status_label: Label = $UI/StatusLabel


func _ready() -> void:
	# Ask the clock to tell us when the speed changes, so the text updates
	# straight away rather than waiting for the next frame.
	GameClock.speed_changed.connect(_on_speed_changed)
	_update_status()


func _process(_delta: float) -> void:
	_update_status()


func _on_speed_changed(_speed: int, _paused: bool) -> void:
	_update_status()


func _update_status() -> void:
	var speed_text := "PAUSED" if GameClock.paused else "%d×" % GameClock.speed
	status_label.text = "%s     Speed: %s" % [GameClock.date_text(), speed_text]
