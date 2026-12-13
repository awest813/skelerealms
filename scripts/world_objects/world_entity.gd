@tool
class_name SKWorldEntity
extends Marker3D


@export var entity:PackedScene:
	set(val):
		entity = val 
		if Engine.is_editor_hint():
			if get_child_count() > 0:
				get_child(0)
			if val:
				_show_preview()


func _ready() -> void:
	if Engine.is_editor_hint():
		_show_preview()
	elif entity and SKEntityManager.instance:
		var id := SKEntityManager.instance.get_entity_id_for_scene(entity)
		if id == &"" and not entity._bundled.names.is_empty():
			id = StringName(entity._bundled.names[0])
		if id != &"":
			SKEntityManager.instance.get_entity(id)


func _show_preview() -> void:
	if not entity:
		return
	if get_child_count() > 0:
		get_child(0).free()
	var e:SKEntity = entity.instantiate()
	if e == null:
		return
	var preview := e.get_world_entity_preview()
	var n:Node = preview.duplicate() if preview else null
	e.queue_free()
	if not n:
		return
	add_child(n)


func _sync() -> void:
	if not Engine.is_editor_hint():
		return
	# Export templates do not expose EditorInterface as a GDScript identifier.
	# Resolve it only while running the placement tool in the editor.
	if not entity or not Engine.has_singleton("EditorInterface"):
		return
	var editor := Engine.get_singleton("EditorInterface")
	var scene_root := editor.call("get_edited_scene_root") as Node
	if scene_root == null:
		return

	var e:SKEntity = entity.instantiate()
	if not e:
		return
	
	e.position = global_position
	e.world = scene_root.name
	
	entity.pack(e)
	e.free()
