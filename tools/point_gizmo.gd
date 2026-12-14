extends EditorNode3DGizmoPlugin


func _get_gizmo_name() -> String:
	return "SKR Point Gizmos"


func _init() -> void:
	create_material("wm", Color(0,0,1))
	create_material("npc", Color(1,0,1))
	create_material("idle", Color(0,1,1))
	create_handle_material("handles")


func _has_gizmo(for_node_3d) -> bool:
	match for_node_3d.get_script():
		NPCSpawnPoint, IdlePoint:
			return true
		_:
			return false


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var point := gizmo.get_node_3d()
	var material_name := get_mat_for_node(point) if point else ""
	if material_name.is_empty():
		return
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	var material := get_material(material_name, gizmo)
	gizmo.add_mesh(mesh, material)
	if point is NPCSpawnPoint:
		gizmo.add_lines(PackedVector3Array([
			Vector3.ZERO, Vector3(0, 0, -1.5),
			Vector3(0, 0, -1.5), Vector3(-0.3, 0, -1.05),
			Vector3(0, 0, -1.5), Vector3(0.3, 0, -1.05),
		]), material)


func get_mat_for_node(n:Node) -> String:
	match n.get_script():
		NPCSpawnPoint:
			return "npc"
		IdlePoint:
			return "idle"
		_:
			return ""
