class_name AudioEventEmitter
extends Node3D
## Delivers AI noise independently of audio playback.

const LISTENER_GROUP := &"audio_listener"

## Exclude related listeners and listeners under the same physics body.
@export var ignore_self:bool = false
## Optional logical world ID. PerceptionEars must use the same ID.
@export var world_id:StringName


## Emit at this node's position, including the legacy listener callbacks.
func send_play_event(radius:float) -> void:
	if is_inside_tree():
		_dispatch(global_position, radius, &"", true)


## Emit at an explicit world-space position, such as where a lure lands.
func emit_noise_at(origin:Vector3, radius:float, kind:StringName = &"") -> void:
	_dispatch(origin, radius, kind, false)


func _dispatch(origin:Vector3, radius:float, kind:StringName, legacy:bool) -> void:
	if not is_inside_tree() or not origin.is_finite() or not is_finite(radius) or radius <= 0.0:
		return
	var space := get_world_3d()
	var source_body := _find_source_body() if ignore_self else null
	var radius_squared := radius * radius
	for node in get_tree().get_nodes_in_group(LISTENER_GROUP):
		if not is_inside_tree():
			break
		if not is_instance_valid(node) or not node is Node3D or not node.is_inside_tree() or node.is_queued_for_deletion():
			continue
		var listener := node as Node3D
		if listener.get_world_3d() != space:
			continue
		if ignore_self and (listener == self or listener.is_ancestor_of(self) or is_ancestor_of(listener)
			or (is_instance_valid(source_body) and source_body.is_ancestor_of(listener))):
			continue
		var point := listener.global_position
		if not point.is_finite() or point.distance_squared_to(origin) > radius_squared:
			continue
		if listener is PerceptionEars:
			if not listener.enabled or listener.world_id != world_id:
				continue
			listener.hear_noise(self, origin, radius, kind)
			if legacy and is_instance_valid(listener) and listener.is_inside_tree():
				listener.hear_audio(self)
		elif legacy and listener.has_method(&"heard_audio"):
			listener.call(&"heard_audio", self)



func _find_source_body() -> CollisionObject3D:
	var ancestor := get_parent()
	while ancestor and not ancestor is CollisionObject3D:
		ancestor = ancestor.get_parent()
	return ancestor as CollisionObject3D
