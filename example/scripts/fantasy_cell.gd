extends Node3D
## Disposable scenery. Gameplay entities stay owned by SKEntityManager.

func _ready() -> void:
	_box(Vector3(0, -0.4, 0), Vector3(32, 0.8, 32), Color("303b42"))
	for x in [-15.5, 15.5]:
		_box(Vector3(x, 1.5, 0), Vector3(1, 3, 32), Color("444c52"))
	for z in [-15.5, 15.5]:
		_box(Vector3(0, 1.5, z), Vector3(32, 3, 1), Color("444c52"))
	for x in [-10.0, 10.0]:
		for z in [-10.0, 0.0, 10.0]:
			_box(Vector3(x, 2, z), Vector3(1.5, 4, 1.5), Color("667076"))
			_box(Vector3(x, 4.1, z), Vector3(2.2, 0.3, 2.2), Color("a99b7c"))
	_box(Vector3(0, 0.2, -12), Vector3(7, 0.4, 3), Color("74664e"))
	for x in [-3, 3]:
		var torch := OmniLight3D.new()
		torch.position = Vector3(x, 2, -11)
		torch.light_color = Color("ffc582")
		torch.light_energy = 3
		torch.omni_range = 9
		add_child(torch)

func _box(pos:Vector3, size:Vector3, color:Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	mesh.material_override = material
	body.add_child(mesh)
	add_child(body)
