class_name NPCSpawnPoint
extends Node3D

const CELL_KEY_PREFIX := "cell:"
const WORLD_KEY_PREFIX := "world:"

## This is used for one-shot spawners; the unique ID of the spawner will be stored in here if it
## spawned its NPC. This is a hash set.
## Persisted across save/load via [SpawnTrackerManager].
static var spawn_tracker: Dictionary
@export var templates: Array[NPCTemplateOption]
@export_enum("One Shot", "Every Time", "Must Be Triggered") var mode:int
@export var despawn_when_exit_scene:bool ## Whether this entity should despawn when it leaves the scene.
## Optional stable name for this point. Keep it unique inside the cell or standalone world.
@export var persistence_id:StringName


func _ready() -> void:
	if is_visible_in_tree():
		_roll()
	else:
		visibility_changed.connect(_roll_when_visible)


func _roll_when_visible() -> void:
	if is_visible_in_tree():
		_roll()


func _roll() -> void:
	match mode:
		0:
			if not _has_spawned():
				spawn()
		1:
			spawn()


func spawn() -> void:
	var t := resolve_templates()
	if t == null or SKEntityManager.instance == null:
		return
	# Unique templates are keyed by their root name; spawning twice would
	# overwrite the manager entry and leave an orphan node behind.
	var template_name: StringName = &""
	if not t._bundled.names.is_empty():
		template_name = StringName(t._bundled.names[0])
	if template_name != &"" and SKEntityManager.instance.entities.has(template_name):
		return
	var e := SKEntityManager.instance.add_entity(t)
	if e == null:
		return
	spawn_tracker[get_persistence_key()] = true
	e.world = str(GameInfo.world)
	e.position = global_position
	e.rotation = global_basis.orthonormalized().get_rotation_quaternion()
	if despawn_when_exit_scene:
		e.left_scene.connect(func() -> void: SKEntityManager.instance.remove_entity(e.name))


func reset_spawner() -> void:
	for key in _persistence_keys():
		spawn_tracker.erase(key)


## Legacy scene-tree path hash used by standalone points without an authored ID.
func generate_id() -> int:
	return get_path().hash()


## Save key for this point's placement. Shared scenes get a key per streamed cell.
func get_persistence_key() -> Variant:
	return _persistence_keys()[0]


func _has_spawned() -> bool:
	var keys := _persistence_keys()
	for index in keys.size():
		var key = keys[index]
		if spawn_tracker.has(key):
			if index > 0:
				spawn_tracker[keys[0]] = spawn_tracker[key]
				spawn_tracker.erase(key)
			return true
	return false


func _persistence_keys() -> Array:
	var ancestor:Node = self
	while ancestor:
		if ancestor.has_meta(CellChunkAdapter.SPAWN_SCOPE):
			var scope:Array = ancestor.get_meta(CellChunkAdapter.SPAWN_SCOPE)
			var layout_id := str(scope[0]) if not String(scope[0]).is_empty() else str(GameInfo.world)
			var path_key := CELL_KEY_PREFIX + JSON.stringify([layout_id, scope[1], "path", String(ancestor.get_path_to(self))])
			if persistence_id.is_empty():
				return [path_key]
			var named_key := CELL_KEY_PREFIX + JSON.stringify([layout_id, scope[1], "point", String(persistence_id)])
			return [named_key, path_key]
		ancestor = ancestor.get_parent()
	var legacy := generate_id()
	if persistence_id.is_empty():
		return [legacy]
	return [WORLD_KEY_PREFIX + JSON.stringify([str(GameInfo.world), String(persistence_id)]), legacy]


## Roll and select a template
func resolve_templates() -> PackedScene:
	if templates.size() == 0:
		push_warning("No templates to spawn from.")
		return null
	for t in templates:
		if t and t.resolve():
			return t.template
	return null
