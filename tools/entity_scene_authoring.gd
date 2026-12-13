@tool
extends RefCounted
## Shared path and scene rules for authoring runtime entity templates.

const NPC_TEMPLATE := "res://addons/skelerealms/npc_entity_template.tscn"
const ITEM_TEMPLATE := "res://addons/skelerealms/item_entity_template.tscn"


static func folder() -> String:
	return str(ProjectSettings.get_setting("skelerealms/entities_path", "res://entities")).simplify_path().trim_suffix("/")


static func is_registered_path(path:String) -> bool:
	var directory := folder()
	return directory.begins_with("res://") and path.begins_with("res://") and path.simplify_path().begins_with(directory + "/")


static func duplicate_file(directory:String, basename:String) -> String:
	for filename in DirAccess.get_files_at(directory):
		if filename.get_extension().to_lower() in ["tscn", "scn"] and filename.get_basename().nocasecmp_to(basename) == 0:
			return directory.path_join(filename)
	for subdirectory in DirAccess.get_directories_at(directory):
		var existing := duplicate_file(directory.path_join(subdirectory), basename)
		if not existing.is_empty():
			return existing
	return ""


static func create(path:String, source:PackedScene) -> Error:
	if not source or not source.can_instantiate():
		return ERR_CANT_OPEN
	var entity := source.instantiate()
	if not entity is SKEntity:
		if entity:
			entity.free()
		return ERR_INVALID_DATA
	var basename := path.get_file().get_basename()
	entity.name = basename
	entity.form_id = StringName(basename)
	entity.unique = false
	var scene := PackedScene.new()
	var result := scene.pack(entity)
	entity.free()
	if result != OK:
		return result
	return ResourceSaver.save(scene, path)


static func spawn_point(scene:PackedScene) -> NPCSpawnPoint:
	if not scene or not scene.can_instantiate():
		return null
	var instance := scene.instantiate()
	var is_npc := instance is SKEntity and instance.get_node_or_null(^"NPCComponent") is NPCComponent
	if instance:
		instance.free()
	if not is_npc:
		return null
	var option := NPCTemplateOption.new()
	option.template = scene
	var point := NPCSpawnPoint.new()
	point.name = scene.resource_path.get_file().get_basename() + "_spawn"
	point.templates = [option]
	return point
