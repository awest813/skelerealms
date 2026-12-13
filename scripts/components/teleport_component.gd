class_name TeleportComponent
extends SKEntityComponent
## Allows an entity to warp between and within worlds.


## Emitted when teleporting. Used to let puppet holders know to move their puppets.
signal teleporting(world:String, position:Vector3)

## Facing requested by the last [method teleport], or null for "keep facing".
## The player's travel applies it when the destination world is ready.
var arrival_rotation:Variant = null


## Teleport the entity to a world and position. [param facing] is optional:
## a [Quaternion], or a [Vector3] of Euler angles in radians (the shape
## [DoorInstance] stores).
func teleport(world:String, position:Vector3, facing:Variant = null) -> void:
	arrival_rotation = to_rotation(facing)
	# Player travel is transactional; its component applies the pose on commit.
	if not parent_entity.has_component("PlayerComponent"):
		parent_entity.world = world
		parent_entity.position = position
		if arrival_rotation != null:
			parent_entity.rotation = arrival_rotation
		var spawner := parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
		if spawner and is_instance_valid(spawner.puppet):
			spawner.set_puppet_position(position)
			if arrival_rotation != null:
				spawner.set_puppet_rotation(arrival_rotation)
	teleporting.emit(world, position)


## [param facing] as a normalized Quaternion, or null when absent or invalid.
static func to_rotation(facing:Variant) -> Variant:
	if facing is Quaternion:
		var q:Quaternion = facing
		return q.normalized() if q.is_finite() and q.length_squared() > 0.0 else null
	if facing is Vector3 and (facing as Vector3).is_finite():
		return Quaternion.from_euler(facing)
	return null


func _init() -> void:
	name = "TeleportComponent"
