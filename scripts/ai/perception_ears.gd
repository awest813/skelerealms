class_name PerceptionEars
extends CollisionShape3D
## Receives AI noise at this node's world position. A collision shape is optional
## for noise delivery, which uses distance instead of a physics overlap.

signal heard_something(emitter:AudioEventEmitter)
signal noise_heard(emitter:AudioEventEmitter, origin:Vector3, radius:float, kind:StringName)

@export var enabled:bool = true
## Optional logical world ID. Match it to the emitter when worlds share a viewport.
@export var world_id:StringName


func _ready() -> void:
	add_to_group(AudioEventEmitter.LISTENER_GROUP)


func hear_audio(emitter:AudioEventEmitter) -> void:
	heard_something.emit(emitter)


func hear_noise(emitter:AudioEventEmitter, origin:Vector3, radius:float, kind:StringName) -> void:
	noise_heard.emit(emitter, origin, radius, kind)
