## Makes sure the saved map is up to date, so that tests running side by side
## only have to load it. Used by run_all.sh.
extends SceneTree


func _initialize() -> void:
	var world := WorldMap.new()
	world.generate_now(true)
	PoliticalMap.new().setup(world)
	quit()
