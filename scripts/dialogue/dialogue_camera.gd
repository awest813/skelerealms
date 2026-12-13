class_name SKDialogueCamera
extends Node3D
## Optional first-person conversation camera. A dedicated temporary camera
## leaves the player camera's local transform and settings untouched.

@export_range(15, 100) var conversation_fov := 42.0
@export_range(0, 2) var transition_seconds := 0.24
@export var eye_offset := Vector3(0, 1.55, 0)
var _original:Camera3D
var _shot:Camera3D
var _speaker:Node3D
var _world:StringName
var _blend := 0.0
var _returning := false
var _motion:Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	DialogueSystem.dialogue_ended.connect(_on_dialogue_ended)
	SaveSystem.load_complete.connect(cancel)


## Focus on a speaker root, or pass a head marker with eye_offset set to zero.
## Call after starting dialogue. Call again when a later line changes speaker.
func focus(speaker:Node3D) -> bool:
	if not is_instance_valid(speaker) or not speaker.is_inside_tree() or speaker.get_world_3d() != get_world_3d():
		return false
	if not is_instance_valid(_shot):
		_original = get_viewport().get_camera_3d()
		if not _original or _original.get_world_3d() != speaker.get_world_3d():
			return false
		_world = GameInfo.world
		_shot = Camera3D.new()
		_shot.cull_mask = _original.cull_mask
		_shot.near = _original.near
		_shot.far = _original.far
		_shot.environment = _original.environment
		_shot.attributes = _original.attributes
		add_child(_shot)
		_shot.global_transform = _original.global_transform
		_shot.fov = _original.fov
		_shot.make_current()
	_speaker = speaker
	_returning = false
	set_process(true)
	_animate(1.0)
	return true


func _process(_delta:float) -> void:
	if not is_instance_valid(_original) or not _original.is_inside_tree() or not is_instance_valid(_speaker) or not _speaker.is_inside_tree() or GameInfo.is_loading or GameInfo.world != _world or not _shot.current:
		cancel()
		return
	var source := _original.global_transform
	var target := _speaker.global_position + eye_offset
	var direction := source.origin.direction_to(target)
	if direction.is_zero_approx():
		return
	var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.99 else Vector3.UP
	var target_pose := source.looking_at(target, up)
	_shot.global_transform = source.interpolate_with(target_pose, _blend)
	_shot.fov = lerpf(_original.fov, minf(conversation_fov, _original.fov), _blend)


func _animate(value:float) -> void:
	if _motion:
		_motion.kill()
	if transition_seconds <= 0:
		_blend = value
		if _returning:
			cancel()
		return
	_motion = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_motion.tween_property(self, "_blend", value, transition_seconds).set_trans(Tween.TRANS_SINE)
	if _returning:
		_motion.tween_callback(cancel)


func _on_dialogue_ended(_dialogue_id:StringName) -> void:
	if is_instance_valid(_shot):
		_returning = true
		_animate(0.0)


func cancel() -> void:
	if _motion:
		_motion.kill()
		_motion = null
	if is_instance_valid(_shot):
		if _shot.current and is_instance_valid(_original) and _original.is_inside_tree():
			_original.make_current()
		_shot.queue_free()
	_shot = null
	_original = null
	_speaker = null
	_blend = 0
	set_process(false)


func _exit_tree() -> void:
	cancel()
