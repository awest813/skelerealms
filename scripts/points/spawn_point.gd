class_name NPCSpawnPoint
extends Node3D


## This is used for one-shot spawners; the unique ID of the spawner will be stored in here if it
## spawned its NPC. This is a hash set.
## Persisted across save/load via [SpawnTrackerManager].
static var spawn_tracker: Dictionary
@export var templates: Array[NPCTemplateOption]
@export_enum("One Shot", "Every Time", "Must Be Triggered") var mode:int
@export var despawn_when_exit_scene:bool ## Whether this entity should despawn when it leaves the scene.


func _ready() -> void:
	if is_visible_in_tree():
		_roll()
	else:
		visibility_changed.connect(func(s:bool)->void: if s: _roll())


func _roll() -> void:
	match mode:
		0:
			if not spawn_tracker.has(generate_id()):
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
	spawn_tracker[generate_id()] = true
	e.world = str(GameInfo.world)
	e.position = global_position
	e.rotation = quaternion
	if despawn_when_exit_scene:
		e.left_scene.connect(func() -> void: SKEntityManager.instance.remove_entity(e.name))


func reset_spawner() -> void:
	spawn_tracker.erase(generate_id())


## Get a deterministic ID for this spawner.
func generate_id() -> int:
	return get_path().hash()


## Roll and select a template
func resolve_templates() -> PackedScene:
	if templates.size() == 0:
		push_warning("No templates to spawn from.")
		return null
	for t in templates:
		var res = t.resolve()
		if res:
			return t.template
	return null
