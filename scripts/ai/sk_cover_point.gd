class_name SKCoverPoint
extends Marker3D
## Authored ground position and optional firing position just outside cover.

@export var peek_offset := Vector3.ZERO
@export_range(0.2, 3.0) var crouch_height := 0.9
@export_range(0.2, 3.0) var aim_height := 1.5


func peek_position() -> Vector3:
	return to_global(peek_offset)
