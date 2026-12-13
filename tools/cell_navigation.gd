@tool
extends VBoxContainer

var undo:EditorUndoRedoManager
var _root:Node3D
var _bake:Button
var _results:RichTextLabel
var _baking := false


func _ready() -> void:
	name = "Navigation"
	_bake = Button.new()
	_bake.text = "Bake & Check Navigation"
	_bake.pressed.connect(bake_and_check)
	add_child(_bake)
	_results = RichTextLabel.new()
	_results.custom_minimum_size.y = 100
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_results)
	set_cell(null)


func set_cell(root:Node3D) -> void:
	if _root == root and root != null:
		return
	_root = root
	_bake.disabled = not root or _baking
	_results.text = "Bake the cell’s NavigationRegion3D meshes." if root else "Open an editable cell to bake navigation."


func bake_and_check() -> void:
	if not is_instance_valid(_root) or _baking:
		return
	var root := _root
	var regions:Array[NavigationRegion3D] = []
	if root is NavigationRegion3D:
		regions.append(root as NavigationRegion3D)
	for node in root.find_children("*", "NavigationRegion3D", true, true):
		if node.owner == root:
			regions.append(node as NavigationRegion3D)
	if regions.is_empty():
		_results.text = "Add a NavigationRegion3D with a NavigationMesh. Put the walkable geometry under that region or configure its source group."
		return
	_baking = true
	_bake.disabled = true
	var messages := PackedStringArray()
	var baked:Array[Dictionary] = []
	for region in regions:
		if not is_instance_valid(region) or _root != root:
			break
		var path := str(root.get_path_to(region))
		if not region.enabled or region.navigation_layers == 0:
			messages.append("%s · Enable the region and set a navigation layer." % path)
			continue
		if not region.navigation_mesh or region.is_baking():
			messages.append("%s · Set a NavigationMesh and let any existing bake finish." % path)
			continue
		_results.text = "Baking %s…" % path
		var original := region.navigation_mesh
		var mesh := original.duplicate() as NavigationMesh
		var source := NavigationMeshSourceGeometryData3D.new()
		NavigationServer3D.parse_source_geometry_data(mesh, source, region)
		if not source.has_data():
			messages.append("%s · No source geometry. Check the region’s source mode and geometry." % path)
			continue
		var finished := [false]
		NavigationServer3D.bake_from_source_geometry_data_async(mesh, source, func(): finished[0] = true)
		while not finished[0]:
			await get_tree().process_frame
		if not is_instance_valid(root) or _root != root:
			break
		if not is_instance_valid(region) or region.navigation_mesh != original:
			messages.append("%s · Region changed during bake. Run the check again." % path)
			continue
		if mesh.get_polygon_count() == 0:
			messages.append("%s · Bake produced no walkable polygons. Check agent size, slope, and source geometry." % path)
			continue
		var islands := count_islands(mesh)
		messages.append("%s · %d polygons, %d island%s." % [path, mesh.get_polygon_count(), islands, "" if islands == 1 else "s (check disconnected areas)"])
		baked.append({region = region, original = original, mesh = mesh})
	if is_instance_valid(root) and _root == root:
		if not baked.is_empty():
			undo.create_action("Bake Cell Navigation", UndoRedo.MERGE_DISABLE, root)
			for entry in baked:
				if is_instance_valid(entry.region) and entry.region.navigation_mesh == entry.original:
					undo.add_do_property(entry.region, &"navigation_mesh", entry.mesh)
					undo.add_undo_property(entry.region, &"navigation_mesh", entry.original)
			undo.commit_action()
			messages.append("Save the cell scene to keep the baked meshes.")
		_results.text = "\n".join(messages)
	_baking = false
	_bake.disabled = not is_instance_valid(_root)


static func count_islands(mesh:NavigationMesh) -> int:
	var parents := PackedInt32Array()
	var edges:Dictionary[Vector2i, int] = {}
	for index in mesh.get_polygon_count():
		parents.append(index)
		var polygon := mesh.get_polygon(index)
		for vertex in polygon.size():
			var a := polygon[vertex]
			var b := polygon[(vertex + 1) % polygon.size()]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			if edges.has(edge):
				parents[_representative(parents, index)] = _representative(parents, edges[edge])
			else:
				edges[edge] = index
	var islands := 0
	for index in parents.size():
		if parents[index] == index:
			islands += 1
	return islands


static func _representative(parents:PackedInt32Array, index:int) -> int:
	while parents[index] != index:
		index = parents[index]
	return index
