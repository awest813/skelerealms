class_name TeleportComponent
extends SKEntityComponent
## Allows an entity to warp.


## Emitted when teleporting. Used to let puppet holders know to move their puppets.
signal teleporting(world:String, position:Vector3)


## Teleport the entity to a world and position.
func teleport(world:String, position:Vector3) -> void:
	# Player travel is transactional; its component applies the pose on commit.
	if not parent_entity.has_component("PlayerComponent"):
		parent_entity.world = world
		parent_entity.position = position
		var spawner := parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
		if spawner and is_instance_valid(spawner.puppet):
			spawner.set_puppet_position(position)
	teleporting.emit(world, position)


func _init() -> void:
	name = "TeleportComponent"
