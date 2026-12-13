extends Node3D
## Shared geometry for visible ground, collision and the navigable road.

const SIZE := 64
const HALF := SIZE / 2.0
const STEP := 8

static func height_at(world_x:float) -> float:
	return 2.0 * sin(world_x / 28.0)

func _point(x:float, z:float) -> Vector3:
	return Vector3(x, height_at(position.x + x), z)

func _ready() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var navigation := NavigationMesh.new()
	var road_vertices := PackedVector3Array()
	for x in range(-32, 33, STEP):
		road_vertices.append(_point(x, -6))
		road_vertices.append(_point(x, 6))
	navigation.vertices = road_vertices
	for strip in range(SIZE / STEP):
		var x := -HALF + strip * STEP
		var edge := strip * 2
		navigation.add_polygon(PackedInt32Array([edge, edge + 2, edge + 3, edge + 1]))
		_quad(surface, x, -HALF, -6, Color("#465b35"))
		_quad(surface, x, -6, 6, Color("#8d8066"))
		_quad(surface, x, 6, HALF, Color("#465b35"))
	surface.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	ground.material_override = material
	add_child(ground)
	ground.create_trimesh_collision()
	var region := NavigationRegion3D.new()
	region.navigation_mesh = navigation
	add_child(region)
	_add_foliage()

func _quad(surface:SurfaceTool, x:float, near_z:float, far_z:float, color:Color) -> void:
	var a := _point(x, near_z)
	var b := _point(x + STEP, near_z)
	var c := _point(x + STEP, far_z)
	var d := _point(x, far_z)
	surface.set_color(color)
	for vertex:Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(vertex)

func _add_foliage() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 733 + int(position.x) + int(position.z) * 257
	var trees:Array[Vector3] = []
	for index in 36:
		var x := random.randf_range(-30, 30)
		var z := random.randf_range(10, 30) * (-1 if index % 2 else 1)
		# Interpolate the same height samples used by the ground triangles.
		var left := floorf(x / STEP) * STEP
		var y := lerpf(_point(left, z).y, _point(left + STEP, z).y, (x - left) / STEP)
		trees.append(Vector3(x, y, z))
	_batch(trees, Vector3(0.4, 2, 0.4), 1, Color("#665044"), 0, 80)
	_batch(trees, Vector3(2.2, 2.8, 2.2), 2.6, Color("#344e37"), 0, 80)
	_batch(trees, Vector3(1.7, 3.8, 1.7), 1.9, Color("#3a5037"), 80, 0)

func _batch(points:Array[Vector3], size:Vector3, height:float, color:Color, near:float, far:float) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = points.size()
	for index in points.size():
		instances.set_instance_transform(index, Transform3D(Basis.IDENTITY, points[index] + Vector3.UP * height))
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = instances
	batch.visibility_range_begin = near
	batch.visibility_range_end = far
	add_child(batch)
