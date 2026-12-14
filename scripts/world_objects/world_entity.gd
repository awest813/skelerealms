@tool
class_name SKWorldEntity
extends Marker3D
## Places an entity scene in a world. In the editor it shows the entity's
## preview; at runtime it makes sure the entity is loaded. Use "Sync" (the
## inspector button or the Scene Check page) to write this marker's
## position, rotation and world into the entity scene.

## Meta key marking the editor-only preview child.
const PREVIEW_META := &"_sk_world_entity_preview"


@export var entity:PackedScene:
	set(val):
		entity = val
		if Engine.is_editor_hint() and is_inside_tree():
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


## Replace the preview child. Only the tagged preview is ever removed, never
## nodes the author added under the marker. Clearing [member entity] clears it.
func _show_preview() -> void:
	_clear_preview()
	if not entity or not entity.can_instantiate():
		return
	var inst := entity.instantiate()
	var e := inst as SKEntity
	if e == null:
		if inst: inst.free()
		return
	var preview := e.get_world_entity_preview()
	var n:Node = preview.duplicate() if preview else null
	e.free()
	if not n:
		return
	n.set_meta(PREVIEW_META, true)
	add_child(n) # not owned: previews are never saved into the world scene


func _clear_preview() -> void:
	for child in get_children():
		if child.has_meta(PREVIEW_META):
			remove_child(child)
			child.free()


## Write this marker's transform and world into the entity scene and save it.
func _sync() -> void:
	if not Engine.is_editor_hint() or not entity:
		return
	# Export templates do not expose EditorInterface as a GDScript identifier.
	# Resolve it only while running the placement tool in the editor.
	if not entity or not Engine.has_singleton("EditorInterface"):
		return
	var editor := Engine.get_singleton("EditorInterface")
	var scene_root := editor.call("get_edited_scene_root") as Node
	if scene_root == null:
		return
	# Writes position, rotation and world, and saves the entity scene to disk.
	var err := SKWorldAuthoring.sync_world_entity(self, SKWorldAuthoring.world_id_of(scene_root))
	if err != OK:
		push_warning("SKWorldEntity '%s': sync failed (%s)." % [name, error_string(err)])
