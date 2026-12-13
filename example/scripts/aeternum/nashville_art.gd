extends Node3D
## Fits imported scenery to a ground-level footprint, independently of its authored origin.

const DIRECTORY := "res://aeternum_art/"
var _models:Dictionary[String, PackedScene] = {}


func place(id:String, parent:Node3D, ground:Vector3, extent:Vector3, yaw:float = 0.0) -> Node3D:
	if not _models.has(id):
		var path := DIRECTORY + id + ".glb"
		_models[id] = load(path) as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
	var model := _models[id]
	if not model:
		return null
	var geometry := model.instantiate() as Node3D
	var bounds := _mesh_bounds(geometry, Transform3D.IDENTITY)
	if not bounds.has_volume():
		geometry.free()
		return null
	var ratio := extent / bounds.size
	var fit := minf(ratio.x, minf(ratio.y, ratio.z))
	var anchor := Node3D.new()
	anchor.name = id
	anchor.position = ground
	anchor.rotation.y = yaw
	var offset := Node3D.new()
	offset.scale = Vector3.ONE * fit
	var base := bounds.get_center()
	base.y = bounds.position.y
	offset.position = -base * fit
	offset.add_child(geometry)
	anchor.add_child(offset)
	parent.add_child(anchor, true)
	anchor.add_to_group(&"aeternum_imported_art")
	return anchor


func _mesh_bounds(node:Node3D, previous:Transform3D) -> AABB:
	var frame := previous * node.transform
	var bounds := AABB()
	if node is MeshInstance3D and node.mesh:
		bounds = frame * node.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var part := _mesh_bounds(child, frame)
			if part.has_surface():
				bounds = bounds.merge(part) if bounds.has_surface() else part
	return bounds
