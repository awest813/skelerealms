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
	
	if not entity:
		return
	
	var e:SKEntity = entity.instantiate()
	if not e:
		return
	
	e.position = global_position
	e.world = EditorInterface.get_edited_scene_root().name
	
	entity.pack(e)
	e.free()
