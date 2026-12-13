@tool
class_name PuppetSpawnerComponent
extends SKEntityComponent
## Manages spawning and despawning of puppets.


var prefab: PackedScene
## The puppet node.
var puppet:Node 
## Whether the current puppet has been announced through [signal spawned_puppet].
var _spawned_once:bool = false

signal spawned_puppet(puppet:Node)
signal despawned_puppet


func _init() -> void:
	name = "PuppetSpawnerComponent"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	super._ready()
	# brute force getting the puppet for the player if it already exists.
	if get_child_count() > 0:
		puppet = get_child(0)


func get_world_entity_preview() -> Node:
	return get_child(0)


func _on_enter_scene() -> void:
	spawn()


func _on_exit_scene() -> void:
	despawn()


## Spawn a new puppet.
func spawn() -> void:
	if is_instance_valid(puppet):
		# Dropping an item spawns the puppet, then the entity enters the scene and
		# requests a spawn again. Reuse the existing puppet instead of duplicating,
		# but still announce an authored puppet on its first spawn.
		_update_puppet_transform(puppet)
		if not _spawned_once:
			_spawned_once = true
			spawned_puppet.emit(puppet)
		return
	var n:Node3D
	if not prefab and get_child_count() > 0:
		var ps: PackedScene = PackedScene.new()
		ps.pack(get_child(0))
		prefab = ps
		n = get_child(0)
	else:
		if not prefab:
			printe("Failed spawning: no prefab.")
			return
		n = prefab.instantiate()
		add_child(n)
	_update_puppet_transform(n)
	puppet = n
	_spawned_once = true
	spawned_puppet.emit(puppet)
	printe("spawned at %s : %s" % [parent_entity.world, parent_entity.position])


func _update_puppet_transform(n:Node3D) -> void:
	n.set_position(parent_entity.position)
	n.quaternion = parent_entity.rotation


## Despawn a puppet.
func despawn() -> void:
	printe("despawned.")
	if not prefab and get_child_count() > 0:
		var ps: PackedScene = PackedScene.new()
		ps.pack(get_child(0))
		prefab = ps
	
	for n in get_children():
		n.queue_free()
	puppet = null
	_spawned_once = false
	despawned_puppet.emit()


## Set the puppet's position.
func set_puppet_position(pos:Vector3) -> void:
	if is_instance_valid(puppet) and puppet is Node3D:
		(puppet as Node3D).position = pos


## Turn the puppet to face [param q]. Puppets that manage their own look
## (a [code]set_look(yaw, pitch)[/code] method, like the FPS player puppet)
## are turned through it so their camera state stays consistent.
func set_puppet_rotation(q:Quaternion) -> void:
	if not is_instance_valid(puppet) or not puppet is Node3D:
		return
	if puppet.has_method(&"set_look"):
		puppet.call(&"set_look", q.get_euler().y, 0.0)
	else:
		(puppet as Node3D).quaternion = q.normalized()
