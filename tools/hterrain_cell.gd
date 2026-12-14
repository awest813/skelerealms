@tool
extends RefCounted
## Optional editor integration. Core worlds and non-terrain cells can load
## without resolving any HTerrain scripts.

const ADDON := "res://addons/zylann.hterrain/"
const PLUGIN_ID := "zylann.hterrain"
const SAMPLES := 129


static func is_installed() -> bool:
	return FileAccess.file_exists(ADDON + "plugin.cfg")


## Clone the saved maps without editing the resource open in the terrain brushes.
static func copy_data(source:Resource, scene_path:String) -> Dictionary:
	if not source or source.resource_path.get_extension().to_lower() != "hterrain" or not FileAccess.file_exists(source.resource_path):
		return {error = "Save the source terrain before making a private copy."}
	var script := source.get_script() as Script
	if not script or not script.can_instantiate():
		return {error = "The saved terrain data could not be read."}
	var snapshot:Resource = script.new()
	# HTerrain's resource loader reuses cached map images even for a fresh data
	# resource. Load directly with cache bypass so the height image is independent.
	snapshot.call("load_data", source.resource_path.get_base_dir(), ResourceLoader.CACHE_MODE_IGNORE)
	var resolution:int = snapshot.call("get_resolution")
	var channels:int = script.get_script_constant_map().get("CHANNEL_COUNT", 0)
	if resolution <= 0 or channels <= 0:
		return {error = "The saved terrain has no maps to copy."}
	var base := scene_path.get_basename() + "_terrain"
	var folder := base
	var suffix := 2
	while DirAccess.dir_exists_absolute(folder) or FileAccess.file_exists(folder):
		folder = "%s_%d" % [base, suffix]
		suffix += 1
	if DirAccess.make_dir_absolute(folder) != OK:
		return {error = "Could not create a folder for the private terrain maps."}
	var area := Rect2i(0, 0, resolution, resolution)
	for channel in channels:
		for index in int(snapshot.call("get_map_count", channel)):
			snapshot.call("notify_region_change", area, channel, index, false, false)
	var path := folder.path_join("data.hterrain")
	if not snapshot.call("save_data", folder) or not FileAccess.file_exists(path):
		for file in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file))
		DirAccess.remove_absolute(folder)
		return {error = "Could not write the private terrain maps."}
	snapshot.take_over_path(path)
	EditorInterface.get_resource_filesystem().scan()
	return {data = snapshot}


static func create_scene(path:String, cell_size:float) -> String:
	if not is_installed() or not EditorInterface.is_plugin_enabled(PLUGIN_ID):
		return "Enable Heightmap Terrain before creating a terrain scene."
	if not ResourceLoader.get_recognized_extensions_for_type("Resource").has("hterrain"):
		return "Wait for Godot to finish scanning the project before creating terrain."
	if not path.begins_with("res://") or path.get_extension().to_lower() != "tscn":
		return "Choose a new .tscn scene inside this project."
	if not is_finite(cell_size) or cell_size < 0.64:
		return "HTerrain needs a cell size of at least 0.64 metres."
	var folder := path.get_basename() + "_terrain"
	if FileAccess.file_exists(path) or FileAccess.file_exists(folder) or DirAccess.dir_exists_absolute(folder):
		return "Choose a new scene name. The scene or its terrain data already exists."

	var terrain_script := load(ADDON + "hterrain.gd") as GDScript
	var data_script := load(ADDON + "hterrain_data.gd") as GDScript
	if not terrain_script or not data_script or not terrain_script.can_instantiate() or not data_script.can_instantiate():
		return "HTerrain could not be loaded. Check the installed addon version."
	if DirAccess.make_dir_absolute(folder) != OK:
		return "Could not create the terrain data folder."

	var data:Resource = data_script.new()
	var samples := SAMPLES if cell_size >= 1.28 else 65
	data.call("resize", samples)
	if not data.call("save_data", folder):
		return "Could not write the heightmap. Check the new terrain data folder."
	data.take_over_path(folder.path_join("data.hterrain"))
	var root := Node3D.new()
	root.name = "TerrainCell"
	var terrain:Node3D = terrain_script.new()
	terrain.name = "Terrain"
	terrain.set("centered", true)
	var spacing := cell_size / (samples - 1)
	terrain.set("map_scale", Vector3(spacing, 1.0, spacing))
	terrain.call("set_data", data)
	root.add_child(terrain)
	terrain.owner = root
	var scene := PackedScene.new()
	var result := scene.pack(root)
	root.free()
	if result != OK or ResourceSaver.save(scene, path) != OK:
		return "Could not save the terrain scene."
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.update_file(path)
	filesystem.scan()
	return ""
