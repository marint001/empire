## RoadLayer: draws the roads and railways.
##
## Every stretch is a thin ribbon, and shaders/roads.gdshader gives it its
## width and pattern on the graphics card. So zooming costs nothing, and the
## lines are as sharp up close as from afar. The map is cut into squares with
## one picture (mesh) each: when a line is built, only its square is remade.
## Lines under construction are drawn by WayPlanner.
extends Node2D

## Size of a square, in movement cells (16 cells = 320 km).
const TILE := 16

var _network: RoadNetwork
var _material := ShaderMaterial.new()
# Square number -> the MeshInstance2D that draws it.
var _tiles := {}
# Squares to draw again.
var _dirty := {}


func _ready() -> void:
	_material.shader = load("res://shaders/roads.gdshader")


func set_network(network: RoadNetwork) -> void:
	_network = network
	network.links_changed.connect(_on_links_changed)
	_on_links_changed(network.links.values())


func set_zoom(zoom: float) -> void:
	_material.set_shader_parameter("zoom", zoom)


func _on_links_changed(changed: Array) -> void:
	for link: RoadNetwork.Link in changed:
		_dirty[_tile_of(link)] = true


static func _tile_of(link: RoadNetwork.Link) -> int:
	return link.a / MovementGrid.COLS / TILE * 1000 + link.a % MovementGrid.COLS / TILE


func _process(_delta: float) -> void:
	if _dirty.is_empty():
		return
	var lists := {}
	for tile: int in _dirty:
		lists[tile] = []
	for link: RoadNetwork.Link in _network.links.values():
		var tile := _tile_of(link)
		if lists.has(tile):
			lists[tile].append(link)
	_dirty.clear()
	for tile: int in lists:
		if not _tiles.has(tile):
			_tiles[tile] = MeshInstance2D.new()
			_tiles[tile].material = _material
			add_child(_tiles[tile])
		_tiles[tile].mesh = _make_mesh(lists[tile])


func _make_mesh(list: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var sides := PackedFloat32Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	# Railways last, so they cross over roads.
	for rail: bool in [false, true]:
		for link: RoadNetwork.Link in list:
			var tier := link.rail if rail else link.road
			if tier == 0:
				continue
			var points := link.points(rail)
			var bridges := link.rail_bridges if rail else link.road_bridges
			var along := 0.0
			for i in points.size():
				if i > 0:
					along += points[i].distance_to(points[i - 1])
				var direction := points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
				var normal := direction.orthogonal().normalized()
				if i > 0:
					var v := vertices.size()
					indices.append_array([v - 2, v - 1, v, v - 1, v + 1, v])
				for s: float in [-1.0, 1.0]:
					vertices.append(points[i])
					uvs.append(Vector2(along, s))
					sides.append_array([normal.x, normal.y, 1.0 if rail else 0.0, tier])
					colours.append(Color(bridges[i], 0, 0))
	if vertices.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_CUSTOM0] = sides
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh
