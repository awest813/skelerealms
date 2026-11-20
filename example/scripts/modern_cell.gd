extends Node3D
## Two authored-in-code urban spaces with working collision/cover.

func _ready() -> void:
	var annex:bool = position.x > 64
	_box(Vector3(0, -0.5, 0), Vector3(32, 1, 32), Color("707b82"))
	_box(Vector3(0, 0.02, 0), Vector3(10, 0.03, 30), Color("303b45"), false)
	for z in range(-12, 14, 4): _box(Vector3(0, 0.05, z), Vector3(0.13, 0.02, 1.7), Color("e8ddaa"), false)
	for x in [-15.5, 15.5]: _box(Vector3(x, 2.5, 0), Vector3(1, 5, 32), Color("9caab1"))
	for z in [-15.5, 15.5]: _box(Vector3(0, 2, z), Vector3(32, 4, 1), Color("85979f"))
	for x in [-10, 10]:
		for z in [-10, 7]:
			_box(Vector3(x, 3, z), Vector3(6, 6, 6), Color("c5cdd0"))
			for y in [1.5, 3.5, 5.0]: _box(Vector3(x, y, z + 3.02), Vector3(4.8, 0.9, 0.05), Color("385b70"), false)
	_box(Vector3(-4, 0.8, 0), Vector3(3, 1.6, 2), Color("496b83"))
	_box(Vector3(4, 0.7, 4), Vector3(3, 1.4, 2), Color("6c7e87"))
	if annex:
		for x in [-7, 7]: _box(Vector3(x, 1, -12), Vector3(2.5, 2, 2), Color("77828a"))
		_box(Vector3(0, 0.6, -12), Vector3(2, 1.2, 1), Color("394e5b"))
	else:
		_box(Vector3(-7, 0.4, 1), Vector3(3, 0.8, 5), Color("d1dae0"))
		_box(Vector3(-7, 1.2, 1), Vector3(2.7, 0.8, 2.5), Color("314c61"))
	var sign := Label3D.new()
	sign.text = "RECORDS ANNEX / 02" if annex else "SERVICE STREET / 01"
	sign.position = Vector3(0, 4, -14.8)
	sign.font_size = 80
	sign.modulate = Color("d8edfa")
	add_child(sign)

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
		var body := StaticBody3D.new()
		body.position = pos
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = size
		body.add_child(shape)
		add_child(body)
