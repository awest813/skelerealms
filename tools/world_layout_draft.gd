@tool
extends RefCounted
## Stores applied layout edits outside project content for recovery after reopening Godot.

const DIRECTORY := "res://.godot/skelerealms/world_drafts"
const VERSION := 2


static func path_for(world_path:String) -> String:
	return DIRECTORY.path_join(world_path.sha256_text() + ".cfg")


static func write(world:WorldspaceDefinition, base_hash:String, selection:Vector2i) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if error != OK:
		return error
	var cells:Array = []
	for cell in world.cells:
		cells.append([cell.id, cell.grid_position, cell.scene_path, cell.interior] if cell else null)
	var config := ConfigFile.new()
	config.set_value("layout", "version", VERSION)
	config.set_value("layout", "base_hash", base_hash)
	config.set_value("layout", "selection", selection)
	config.set_value("layout", "cells", cells)
	config.set_value("layout", "entry", world.entry_cell)
	config.set_value("layout", "world_settings", {
		cell_size = world.cell_size,
		active_radius = world.active_radius,
		preload_radius = world.preload_radius,
		actor_fade_distance = world.actor_fade_distance,
	})
	var host := world.door_arrival_host
	if host:
		config.set_value("layout", "host", [host.scene_path, host.streamer_path, host.transform])
	var path := path_for(world.resource_path)
	var pending := "%s.%d.tmp" % [path, OS.get_process_id()]
	error = config.save(pending)
	return DirAccess.rename_absolute(pending, path) if error == OK else error


static func read(path:String) -> Dictionary:
	var config := ConfigFile.new()
	if config.load(path_for(path)) != OK:
		return {}
	var version:Variant = config.get_value("layout", "version", 0)
	if version != 1 and version != VERSION:
		return {}
	var hash:Variant = config.get_value("layout", "base_hash", "")
	var selection:Variant = config.get_value("layout", "selection", false)
	var entry:Variant = config.get_value("layout", "entry", false)
	var rows:Variant = config.get_value("layout", "cells", false)
	if not hash is String or hash.is_empty() or not selection is Vector2i or not entry is StringName or not rows is Array:
		return {}
	var cells:Array[CellDefinition] = []
	for row:Variant in rows:
		if row == null:
			cells.append(null)
			continue
		if not row is Array or row.size() != 4 or not row[0] is StringName or not row[1] is Vector2i \
				or not row[2] is String or not row[3] is bool:
			return {}
		var cell := CellDefinition.new()
		cell.id = row[0]
		cell.grid_position = row[1]
		cell.scene_path = row[2]
		cell.interior = row[3]
		cells.append(cell)
	var host:DoorArrivalHost
	if config.has_section_key("layout", "host"):
		var stored_host:Variant = config.get_value("layout", "host")
		if not stored_host is Array or stored_host.size() != 3 or not stored_host[0] is String \
				or not stored_host[1] is NodePath or not stored_host[2] is Transform3D:
			return {}
		host = DoorArrivalHost.new()
		host.scene_path = stored_host[0]
		host.streamer_path = stored_host[1]
		host.transform = stored_host[2]
	var settings:Dictionary = {}
	var stored_settings:Variant = config.get_value("layout", "world_settings", {})
	if stored_settings is Dictionary and stored_settings.get("cell_size") is float \
			and stored_settings.get("active_radius") is int and stored_settings.get("preload_radius") is int \
			and stored_settings.get("actor_fade_distance") is float:
		settings = stored_settings
	return {base_hash = hash, selection = selection, cells = cells, entry = entry, host = host,
		world_settings = settings}


static func remove(path:String) -> Error:
	var draft := path_for(path)
	return DirAccess.remove_absolute(draft) if FileAccess.file_exists(draft) else OK
