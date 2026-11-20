extends Node3D
## Finite local sector scenery; collision is removed with its streamed cell.
func _ready() -> void:
	var sector:int=clampi(roundi((position.x-1000)/6000),0,2)
	var rng:=RandomNumberGenerator.new()
	rng.seed=620813+sector
	var stars:=MultiMeshInstance3D.new()
	var batch:=MultiMesh.new();batch.transform_format=MultiMesh.TRANSFORM_3D
	var star_mesh:=SphereMesh.new();star_mesh.radius=1.4;star_mesh.height=2.8;star_mesh.radial_segments=8;star_mesh.rings=4
	batch.mesh=star_mesh;batch.instance_count=130
	var star_material:=StandardMaterial3D.new();star_material.albedo_color=Color("a6cce7");star_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	stars.multimesh=batch;stars.material_override=star_material;add_child(stars)
	for i in 130:
		batch.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(rng.randf_range(-1400,1400),rng.randf_range(-800,800),rng.randf_range(-1800,600))))
	_sphere(Vector3(700,200,-1200),240,Color("344c82"),false)
	if sector==0:
		_sphere(Vector3.ZERO,20,Color("4a657b"),true)
		_box(Vector3.ZERO,Vector3(100,5,12),Color("54768b"))
		_box(Vector3(0,0,-10),Vector3(12,45,10),Color("709aab"))
	else:
		# Keep the initial approach lane clear; rocks provide real occlusion.
		for i in 12:
			_sphere(Vector3((-1 if i%2==0 else 1)*(100+i*15),rng.randf_range(-60,60),-70-i*40),rng.randf_range(9,19),Color("756e69"),true)
		_box(Vector3(0,0,-240 if sector==1 else -200),Vector3(16,8,28),Color("a98756") if sector==1 else Color("658dbd"))
	var sign:=Label3D.new()
	sign.text=["ASTRA ANCHORAGE / E TO DOCK","DERELICT / E TO SALVAGE","JUMP RELAY / E TO ACTIVATE"][sector]
	sign.font_size=72;sign.pixel_size=0.04;sign.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	sign.position=Vector3(0,-20,0 if sector==0 else (-240 if sector==1 else -200))
	add_child(sign)
func _sphere(pos:Vector3,radius:float,color:Color,solid:bool) -> void:
	var mesh:=MeshInstance3D.new();mesh.position=pos;mesh.mesh=SphereMesh.new();mesh.mesh.radius=radius;mesh.mesh.height=radius*2
	var mat:=StandardMaterial3D.new();mat.albedo_color=color;mesh.material_override=mat;add_child(mesh)
	if solid:
		var body:=StaticBody3D.new();body.position=pos
		var shape:=CollisionShape3D.new();shape.shape=SphereShape3D.new();shape.shape.radius=radius;body.add_child(shape);add_child(body)
func _box(pos:Vector3,size:Vector3,color:Color) -> void:
	var mesh:=MeshInstance3D.new();mesh.position=pos;mesh.mesh=BoxMesh.new();mesh.mesh.size=size
	var mat:=StandardMaterial3D.new();mat.albedo_color=color;mesh.material_override=mat;add_child(mesh)
	var body:=StaticBody3D.new();body.position=pos
	var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();shape.shape.size=size;body.add_child(shape);add_child(body)
