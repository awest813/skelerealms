class_name TeleportComponent
extends SKEntityComponent
## Allows an entity to warp.


## Emitted when teleporting. Used to let puppet holders know to move their puppets.
signal teleporting(world:String, position:Vector3)
## Requests a player arrival. A null orientation preserves the current facing.
signal arrival_requested(world:String, position:Vector3, orientation:Variant)


## Teleport the entity to a world and position.
func teleport(world:String, position:Vector3) -> void:
	_request_arrival(world, position, null)


## Teleport to a position with an authored facing.
func teleport_to_pose(world:String, position:Vector3, orientation:Quaternion) -> void:
	_request_arrival(world, position, orientation)


func _request_arrival(world:String, position:Vector3, orientation:Variant) -> void:
	if parent_entity.has_component("PlayerComponent"):
		arrival_requested.emit(world, position, orientation)
	else:
		apply_arrival(parent_entity, world, position, orientation)
	teleporting.emit(world, position)


static func apply_arrival(entity:SKEntity, world:String, position:Vector3, orientation:Variant) -> void:
	entity.world = world
	entity.position = position
	var spawner := entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	if spawner:
		spawner.set_puppet_position(position)
		if orientation is Quaternion:
			spawner.set_arrival_rotation(orientation)
	elif orientation is Quaternion:
		entity.rotation = orientation


func _init() -> void:
	name = "TeleportComponent"
