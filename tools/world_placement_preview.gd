@tool
extends RefCounted
## Renders saved meshes as temporary instances without instantiating the asset.

const MAX_NODES := 4096
const MAX_MESHES := 48
const COLOR := Color(0.26, 0.89, 1.0)

var visible := false
var transform := Transform3D.IDENTITY
var _parts:Array[Dictionary] = []
var _root_basis := Basis.IDENTITY
var _instances:Array[RID] = []
var _scenario:RID
var _marker:ImmediateMesh
var _line_marker:ImmediateMesh
var _line_instance:RID
var _mesh_material:StandardMaterial3D
var _marker_material:StandardMaterial3D


func prepare(path:String) -> void:
	clear()
	var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
	if not scene:
		return
	var nodes:Dictionary[String, Dictionary] = {}
	_collect(scene.get_state(), ".", nodes, 32)
	var root_transform:Transform3D = nodes.get(".", {}).get("transform", Transform3D.IDENTITY)
	_root_basis = root_transform.basis
	var poses:Dictionary[String, Transform3D] = {}
	var hidden:Dictionary[String, bool] = {}
	for node_path in nodes:
		var row := nodes[node_path]
		var parent := node_path.get_base_dir()
		if parent.is_empty():
			parent = "."
		var local:Transform3D = row.get("transform", Transform3D.IDENTITY)
		if node_path == ".":
			local.origin = Vector3.ZERO
		poses[node_path] = poses.get(parent, Transform3D.IDENTITY) * local
		hidden[node_path] = hidden.get(parent, false) or not row.get("visible", true)
		var mesh := row.get("mesh") as Mesh
		if mesh and not hidden[node_path]:
			_parts.append({mesh = mesh, pose = poses[node_path]})
			if _parts.size() == MAX_MESHES:
				break


func show_at(scenario:RID, pose:Transform3D, marker_scale:float = 1.0) -> void:
	if _scenario != scenario or _instances.is_empty():
		_free_instances()
		_scenario = scenario
		_build_instances()
	transform = pose
	if _line_instance.is_valid():
		RenderingServer.instance_set_visible(_line_instance, false)
	for index in _parts.size():
		RenderingServer.instance_set_transform(_instances[index], pose * _parts[index].pose)
	var marker_pose := pose * Transform3D(_root_basis.orthonormalized().scaled(Vector3.ONE * marker_scale), Vector3.ZERO)
	RenderingServer.instance_set_transform(_instances[-1], marker_pose)
	if not visible:
		visible = true
		for instance in _instances:
			RenderingServer.instance_set_visible(instance, true)


func show_line(scenario:RID, cell:Transform3D, facing:Basis, positions:Array[Vector3]) -> void:
	var step := positions[1] - positions[0]
	step.y = 0.0
	var marker_scale := minf(step.length() * 1.1, 1.0)
	show_at(scenario, cell * Transform3D(facing, positions[-1]), marker_scale)
	if not _line_instance.is_valid():
		_line_marker = ImmediateMesh.new()
		_line_instance = RenderingServer.instance_create2(_line_marker.get_rid(), scenario)
		RenderingServer.instance_geometry_set_material_override(_line_instance, _marker_material.get_rid())
		RenderingServer.instance_geometry_set_cast_shadows_setting(_line_instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	_line_marker.clear_surfaces()
	_line_marker.surface_begin(Mesh.PRIMITIVE_LINES)
	var up := cell.basis.y.normalized() * 0.02
	var right := cell.basis.x * (0.22 * marker_scale)
	var forward := cell.basis.z * (0.22 * marker_scale)
	var previous := cell * positions[0] + up
	for position in positions:
		var center := cell * position + up
		_line_marker.surface_add_vertex(center - right)
		_line_marker.surface_add_vertex(center + right)
		_line_marker.surface_add_vertex(center - forward)
		_line_marker.surface_add_vertex(center + forward)
		if center != previous:
			_line_marker.surface_add_vertex(previous)
			_line_marker.surface_add_vertex(center)
		previous = center
	_line_marker.surface_end()
	RenderingServer.instance_set_visible(_line_instance, true)


func hide() -> void:
	if visible:
		visible = false
		for instance in _instances:
			RenderingServer.instance_set_visible(instance, false)
		if _line_instance.is_valid():
			RenderingServer.instance_set_visible(_line_instance, false)


func clear() -> void:
	_free_instances()
	_parts.clear()
	_root_basis = Basis.IDENTITY


func _free_instances() -> void:
	for instance in _instances:
		RenderingServer.free_rid(instance)
	_instances.clear()
	if _line_instance.is_valid():
		RenderingServer.free_rid(_line_instance)
		_line_instance = RID()
	_line_marker = null
	visible = false


func _build_instances() -> void:
	if not _marker:
		_mesh_material = StandardMaterial3D.new()
		_mesh_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mesh_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mesh_material.albedo_color = Color(COLOR, 0.42)
		_marker_material = StandardMaterial3D.new()
		_marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_marker_material.albedo_color = COLOR
		_marker_material.no_depth_test = true
		_marker = ImmediateMesh.new()
		_marker.surface_begin(Mesh.PRIMITIVE_LINES)
		for index in 32:
			var angle := TAU * index / 32.0
			var next := TAU * (index + 1) / 32.0
			_marker.surface_add_vertex(Vector3(cos(angle), 0.015, sin(angle)) * 0.55)
			_marker.surface_add_vertex(Vector3(cos(next), 0.015, sin(next)) * 0.55)
		for point in [Vector3(0.0, 0.01, 0.12), Vector3(0.0, 0.01, -1.05),
				Vector3(-0.18, 0.01, -0.77), Vector3(0.0, 0.01, -1.05),
				Vector3(0.18, 0.01, -0.77), Vector3(0.0, 0.01, -1.05)]:
			_marker.surface_add_vertex(point)
		_marker.surface_end()
	for part in _parts:
		_add_instance(part.mesh, _mesh_material)
	_add_instance(_marker, _marker_material)


func _add_instance(mesh:Mesh, material:Material) -> void:
	var instance := RenderingServer.instance_create2(mesh.get_rid(), _scenario)
	RenderingServer.instance_geometry_set_material_override(instance, material.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_set_visible(instance, false)
	_instances.append(instance)


static func _collect(state:SceneState, prefix:String, nodes:Dictionary[String, Dictionary], depth:int) -> void:
	if not state or depth == 0:
		return
	_collect(state.get_base_scene_state(), prefix, nodes, depth - 1)
	for index in state.get_node_count():
		if nodes.size() >= MAX_NODES:
			return
		var relative := String(state.get_node_path(index)).trim_prefix("./")
		var path := prefix if index == 0 else prefix.path_join(relative).trim_prefix("./")
		if index != 0:
			var child := state.get_node_instance(index)
			if child:
				_collect(child.get_state(), path, nodes, depth - 1)
		var row:Dictionary = nodes.get_or_add(path, {})
		for prop in state.get_node_property_count(index):
			var name := state.get_node_property_name(index, prop)
			if name in [&"transform", &"mesh", &"visible"]:
				row[name] = state.get_node_property_value(index, prop)
