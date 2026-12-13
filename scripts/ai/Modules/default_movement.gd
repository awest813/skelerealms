extends AIModule


## Default movement that doesn't interface with animations at all. Just gliding across the floor like Jamiroquai.
## Steers on the horizontal plane (slopes are handled by move_and_slide),
## applies gravity so actors stay grounded, and turns the puppet toward its
## walking direction so its eyes look where it is going.


## Apply project gravity while airborne. Disable for puppets in scenes
## without floor collision (the navmesh alone does not hold a body up).
@export var use_gravity:bool = true
## How quickly the puppet turns to face its movement, in radians per second.
## 0 disables turning.
@export var turn_speed:float = 10.0


func get_type() -> String:
	return "DefaultMovementModule"


func initialize() -> void:
	if not _npc.puppet_request_move.is_connected(move):
		_npc.puppet_request_move.connect(move)


## Pure steering math, extracted for tests: velocity toward a point at speed.
static func steering_velocity(from_pos: Vector3, target_pos: Vector3, speed: float) -> Vector3:
	return from_pos.direction_to(target_pos) * speed


## Horizontal steering: velocity toward a point at speed, ignoring height so
## a path point slightly above or below never makes the actor fly or dig.
static func planar_steering_velocity(from_pos: Vector3, target_pos: Vector3, speed: float) -> Vector3:
	var offset := target_pos - from_pos
	offset.y = 0.0
	if offset.length_squared() < 0.000001:
		return Vector3.ZERO
	return offset.normalized() * speed


## Yaw (rotation.y) that makes -Z face along [param velocity]; returns
## [param current] when there is no horizontal motion.
static func facing_yaw(velocity: Vector3, current: float) -> float:
	if Vector2(velocity.x, velocity.z).length_squared() < 0.0001:
		return current
	return atan2(-velocity.x, -velocity.z)


func move(puppet:NPCPuppet) -> void:
	var delta := puppet.get_physics_process_delta_time()
	var velocity := puppet.velocity
	var planar := Vector3.ZERO
	if not puppet.navigation_agent.is_navigation_finished():
		var target:Vector3 = puppet.navigation_agent.get_next_path_position()
		planar = planar_steering_velocity(puppet.global_position, target, puppet.movement_speed)
	velocity.x = planar.x
	velocity.z = planar.z
	if use_gravity and not puppet.is_on_floor():
		velocity.y -= float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * delta
	elif velocity.y < 0.0 or not use_gravity:
		velocity.y = 0.0
	# Standing still on the floor: nothing to resolve.
	if planar == Vector3.ZERO and is_zero_approx(velocity.y) and (puppet.is_on_floor() or not use_gravity):
		puppet.velocity = Vector3.ZERO
		return
	if turn_speed > 0.0 and planar != Vector3.ZERO:
		var yaw := facing_yaw(planar, puppet.rotation.y)
		puppet.rotation.y = rotate_toward(puppet.rotation.y, yaw, turn_speed * delta)
	puppet.velocity = velocity
	puppet.move_and_slide()
