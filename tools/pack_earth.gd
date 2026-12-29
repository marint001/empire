## Turns data/earth/picture.png (from tools/import_earth.py) into picture.bin, a
## WebP picture that is ten times smaller, and deletes the .png:
##   godot --headless --path . --script res://tools/pack_earth.gd
extends SceneTree


func _initialize() -> void:
	var folder := ProjectSettings.globalize_path("res://data/earth/")
	var image := Image.load_from_file(folder + "picture.png")
	var bytes := image.save_webp_to_buffer(true, 0.9)
	var f := FileAccess.open(folder + "picture.bin", FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	DirAccess.remove_absolute(folder + "picture.png")
	print("%d x %d, %.1f MB" % [image.get_width(), image.get_height(), bytes.size() / 1.0e6])
	quit()
