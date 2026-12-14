class_name Door
extends InteractiveObject
## Example implementation of an interactive object.
## Interacting with this teleports the interactor.


@export var instance:DoorInstance
@export var destination_instance:DoorInstance
## Start loading the destination world in the background when this door
## enters the scene, so walking through it is near-instant. Costs memory for
## as long as the world stays warm (see [member WorldLoader.max_preloaded_worlds]).
@export var preload_destination:bool = false
var dest_world:String:
	get:
		return destination_instance.world if destination_instance else ""

var dest_pos:Vector3:
	get:
		return destination_instance.position if destination_instance else Vector3.ZERO


func _ready() -> void:
	super._ready()
	on_interact.connect(_handle_teleport_request.bind())
	if preload_destination and not Engine.is_editor_hint():
		_preload_destination.call_deferred()


## Ask the [WorldLoader] to warm the destination world. Returns false when
## there is no loader, no destination, or the destination is this world.
func _preload_destination() -> bool:
	if destination_instance == null or not is_inside_tree():
		return false
	var loader := get_tree().root.find_child("WorldLoader", true, false) as WorldLoader
	if loader == null or loader.is_world_active(dest_world):
		return false
	return loader.preload_world(dest_world)


# You could also override #interact, instead of binding to signal.
func _handle_teleport_request(id:String) -> void:
	if destination_instance == null:
		push_warning("Door: no destination configured.")
		return
	if destination_instance.world.is_empty() or not destination_instance.position.is_finite() or not destination_instance.rotation.is_finite():
		push_warning("Door: invalid destination.")
		return
	var teleportee = SKEntityManager.instance.get_entity(id) # get an entity
	if teleportee: # if there is a valid object
		var tc = teleportee.get_component("TeleportComponent")  # Try to get a teleport component
		if tc:
			(tc as TeleportComponent).teleport_to_pose(dest_world, dest_pos, Quaternion.from_euler(destination_instance.rotation))
