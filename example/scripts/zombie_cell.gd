extends Node3D
## Collision and navigation share the same authored obstacle footprints.
var _obstacles:Array[Rect2] = []
static var _navigation_cache:Dictionary = {}

func _ready() -> void:
	var annex:bool = position.x > 64
	_box(Vector3(0, -0.5, 0), Vector3(32, 1, 32), Color("707b82"))
	_box(Vector3(0, 0.02, 0), Vector3(10, 0.03, 30), Color("303b45"), false)
	for z in range(-12, 14, 4): _box(Vector3(0, 0.05, z), Vector3(0.13, 0.02, 1.7), Color("e8ddaa"), false)
	for x in [-15.5, 15.5]: _box(Vector3(x, 2.5, 0), Vector3(1, 5, 32), Color("9caab1"))
	for z in [-15.5, 15.5]: _box(Vector3(0, 2, z), Vector3(32, 4, 1), Color("85979f"))
	for x in [-10, 10]:
		for z in [-10, 7]:
			_box(Vector3(x, 3, z), Vector3(6, 6, 6), Color("737f6e"))
			for y in [1.5, 3.5, 5.0]: _box(Vector3(x, y, z + 3.02), Vector3(4.8, 0.9, 0.05), Color("273d39"), false)
	_box(Vector3(-4, 0.8, 0), Vector3(3, 1.6, 2), Color("665b41"))
	_box(Vector3(4, 0.7, 4), Vector3(3, 1.4, 2), Color("6c7e87"))
	if annex:
		for x in [-7, 7]: _box(Vector3(x, 1, -12), Vector3(2.5, 2, 2), Color("77828a"))
		_box(Vector3(0, 0.6, -12), Vector3(2, 1.2, 1), Color("394e5b"))
	else:
		_box(Vector3(-7, 0.4, 1), Vector3(3, 0.8, 5), Color("d1dae0"))
		_box(Vector3(-7, 1.2, 1), Vector3(2.7, 0.8, 2.5), Color("314c61"))
	var sign := Label3D.new()
	sign.text = "FIELD CLINIC / 02" if annex else "QUARANTINE / 01"
	sign.position = Vector3(0, 4, -14.8)
	sign.font_size = 80
	sign.modulate = Color("d8edfa")
	add_child(sign)
	_make_navigation()

func _make_navigation() -> void:
	# Reuse immutable meshes for the two fixed sector layouts. Include all
	# footprints in the key so modified geometry cannot reuse a stale mesh.
	var key:String = var_to_str(_obstacles)
	if not _navigation_cache.has(key):
		if _navigation_cache.size() >= 2: _navigation_cache.erase(_navigation_cache.keys()[0])
		_navigation_cache[key] = _build_navigation_mesh()
	var region := NavigationRegion3D.new()
	region.name = "WalkableRegion"
	region.navigation_mesh = _navigation_cache[key]
	add_child(region)

func _build_navigation_mesh() -> NavigationMesh:
	# Preserve the original half-metre walkability exactly, but cut polygons
	# only at occupancy transitions. Every row uses the same cuts, avoiding
	# T-junctions while removing thousands of redundant interior tile edges.
	const COUNT:int = 56
	const STEP:float = 0.5
	var expanded:Array[Rect2] = []
	for obstacle in _obstacles: expanded.append(obstacle.grow(0.8))
	var blocked := PackedByteArray()
	blocked.resize(COUNT * COUNT)
	for z in COUNT:
		for x in COUNT:
			var centre := Vector2(-14 + (x + 0.5) * STEP, -14 + (z + 0.5) * STEP)
			for obstacle in expanded:
				if obstacle.has_point(centre): blocked[z * COUNT + x] = 1; break
	var x_set:Dictionary = {0:true, COUNT:true}
	var z_set:Dictionary = {0:true, COUNT:true}
	for z in COUNT:
		for x in COUNT:
			var value:int = blocked[z * COUNT + x]
			if x > 0 and value != blocked[z * COUNT + x - 1]: x_set[x] = true
			if z > 0 and value != blocked[(z - 1) * COUNT + x]: z_set[z] = true
	var xs:Array = x_set.keys()
	var zs:Array = z_set.keys()
	xs.sort()
	zs.sort()
	var vertices := PackedVector3Array()
	for z:int in zs:
		for x:int in xs: vertices.append(Vector3(-14 + x * STEP, 0.04, -14 + z * STEP))
	var mesh := NavigationMesh.new()
	mesh.set_vertices(vertices)
	for z in zs.size() - 1:
		for x in xs.size() - 1:
			if blocked[int(zs[z]) * COUNT + int(xs[x])] != 0: continue
			var first:int = z * xs.size() + x
			mesh.add_polygon(PackedInt32Array([first, first + 1, first + xs.size() + 1, first + xs.size()]))
	return mesh

func _box(pos:Vector3, size:Vector3, color:Color, solid:bool = true) -> void:
	var mesh := MeshInstance3D.new()
	mesh.position = pos
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	mesh.material_override = material
	add_child(mesh)
	if solid:
		if pos.y + size.y * 0.5 > 0.2:
			_obstacles.append(Rect2(Vector2(pos.x - size.x * 0.5, pos.z - size.z * 0.5), Vector2(size.x, size.z)))
		var body := StaticBody3D.new()
		body.position = pos
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = size
		body.add_child(shape)
		add_child(body)
