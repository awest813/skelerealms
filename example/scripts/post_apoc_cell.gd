extends Node3D
## Disposable industrial scenery; persistent mission state lives in the encounter.

func _ready() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(32, 1, 32), Color("564e3f"))
	_box(Vector3(0, 0.01, 0), Vector3(9, 0.04, 30), Color("303434"), false)
	for z in range(-12, 14, 4):
		_box(Vector3(0, 0.04, z), Vector3(0.14, 0.02, 1.8), Color("bba56c"), false)
	for x in [-15.5, 15.5]:
		_box(Vector3(x, 2.5, 0), Vector3(1, 5, 32), Color("575b56"))
	for z in [-15.5, 15.5]:
		_box(Vector3(0, 1.4, z), Vector3(32, 2.8, 1), Color("4b504b"))
	for x in [-10, 10]:
		for z in [-10, 6]:
			_box(Vector3(x, 2.5, z), Vector3(6, 5, 6), Color("595e55"))
			_box(Vector3(x, 5.1, z), Vector3(6.5, 0.25, 6.5), Color("777666"))
			for floor_y in [1.5, 3.5]:
				_box(Vector3(x, floor_y, z + 3.02), Vector3(3.5, 0.8, 0.06), Color("202c2b"), false)
	# Central lanes remain open; side barricades provide actual bullet cover.
	_box(Vector3(-4, 0.7, -1), Vector3(2.5, 1.4, 2), Color("80674b"))
	_box(Vector3(4, 0.65, 3), Vector3(2.5, 1.3, 2), Color("735540"))
	for offset in [-1.0, 0.0, 1.0]:
		_box(Vector3(8 + offset, 0.6, -2), Vector3(0.7, 1.2, 0.7), Color("638054"))
	var sign := Label3D.new()
	var substation:bool = position.x > 64
	sign.text = "SUBSTATION 07\nHIGH VOLTAGE" if substation else "DUSTWAY CHECKPOINT\nSALVAGE / SURVIVE"
	sign.position = Vector3(0, 4, -14.8)
	sign.font_size = 64
	sign.modulate = Color("e4c484")
	add_child(sign)
	if substation:
		for x in [-7, 7]:
			_box(Vector3(x, 2.2, -12), Vector3(2, 4.4, 2), Color("4d625c"))
			for y in [3.0, 3.5, 4.0]:
				_box(Vector3(x, y, -12), Vector3(2.4, 0.15, 2.4), Color("a4a28b"))
	var hazard := OmniLight3D.new()
	hazard.position = Vector3(8, 1.8, -2)
	hazard.light_color = Color("91d457")
	hazard.light_energy = 2
	hazard.omni_range = 5
	add_child(hazard)

func _box(pos:Vector3, size:Vector3, color:Color, solid:bool = true) -> void:
	var mesh := MeshInstance3D.new()
	mesh.position = pos
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	mesh.material_override = material
	add_child(mesh)
	if solid:
		var body := StaticBody3D.new()
		body.position = pos
		var collision := CollisionShape3D.new()
		collision.shape = BoxShape3D.new()
		collision.shape.size = size
		body.add_child(collision)
		add_child(body)
