extends GutTest

class _DamageBody extends StaticBody3D:
	var received:Array[DamagePacket] = []
	func damage(packet:DamagePacket) -> void: received.append(packet)

func _target(pos:Vector3) -> _DamageBody:
	var body := _DamageBody.new()
	body.position = pos
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = Vector3(1, 1, 0.1)
	body.add_child(collision)
	add_child_autofree(body)
	return body

func _projectile() -> CombatProjectile:
	var projectile := CombatProjectile.new()
	add_child_autofree(projectile)
	projectile.set_physics_process(false)
	return projectile

func test_fast_projectile_sweep_hits_thin_target_once() -> void:
	var body := _target(Vector3(0, 0, -10))
	var projectile := _projectile()
	projectile.speed = 1000
	var action := CombatAction.new()
	action.base_damage[&"piercing"] = 15
	action.crit_chance = 0
	assert_true(projectile.launch(action, "archer", Vector3.FORWARD))
	await get_tree().physics_frame
	projectile._physics_process(0.02)
	assert_eq(body.received.size(), 1)
	if not body.received.is_empty(): assert_eq(body.received[0].damage_effects[&"piercing"], 15.0)
	projectile._physics_process(0.02)
	assert_eq(body.received.size(), 1)

func test_projectile_cannot_damage_beyond_action_range() -> void:
	var body := _target(Vector3(0, 0, -10))
	var projectile := _projectile()
	projectile.speed = 1000
	var action := CombatAction.new()
	action.hitscan_range = 5
	assert_true(projectile.launch(action, "archer", Vector3.FORWARD))
	await get_tree().physics_frame
	watch_signals(projectile)
	projectile._physics_process(0.1)
	assert_eq(body.received.size(), 0)
	assert_signal_emitted(projectile, "expired")
	assert_almost_eq(projectile.position.z, -5.0, 0.01)

func test_projectile_exclusions_skip_shooter_and_hit_target() -> void:
	var shooter := _target(Vector3(0, 0, -1))
	var target := _target(Vector3(0, 0, -5))
	var projectile := _projectile()
	assert_true(projectile.launch(CombatAction.new(), "archer", Vector3.FORWARD, [shooter.get_rid()]))
	await get_tree().physics_frame
	projectile._physics_process(0.5)
	assert_eq(shooter.received.size(), 0)
	assert_eq(target.received.size(), 1)

func test_projectile_launch_validates_direction_and_runtime_configuration() -> void:
	var projectile := _projectile()
	assert_false(projectile.launch(null, "archer", Vector3.FORWARD))
	assert_false(projectile.launch(CombatAction.new(), "archer", Vector3.ZERO))
	projectile.speed = INF
	assert_false(projectile.launch(CombatAction.new(), "archer", Vector3.FORWARD))
	projectile.speed = 10
	assert_true(projectile.launch(CombatAction.new(), "archer", Vector3.FORWARD))
	assert_false(projectile.launch(CombatAction.new(), "archer", Vector3.FORWARD), "A launch cannot reset a live projectile.")

func _player(with_crouch:bool = true) -> FPSPlayerPuppet:
	var player := FPSPlayerPuppet.new()
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	player.add_child(camera)
	var standing := CollisionShape3D.new()
	standing.name = "StandingCollisionShape"
	standing.shape = CapsuleShape3D.new()
	standing.shape.height = 1.8
	standing.shape.radius = 0.3
	standing.position.y = 0.9
	player.add_child(standing)
	if with_crouch:
		var crouching := CollisionShape3D.new()
		crouching.name = "CrouchingCollisionShape"
		crouching.shape = CapsuleShape3D.new()
		crouching.shape.height = 1
		crouching.shape.radius = 0.3
		crouching.position.y = 0.5
		crouching.disabled = true
		player.add_child(crouching)
	add_child_autofree(player)
	player.set_physics_process(false)
	return player

func test_player_cannot_uncrouch_under_low_ceiling() -> void:
	var player := _player()
	var ceiling := _target(Vector3(0, 1.4, 0))
	(ceiling.get_child(0) as CollisionShape3D).shape.size = Vector3(4, 0.3, 4)
	player._set_crouch(true)
	await get_tree().physics_frame
	assert_false(player.can_stand())
	player._set_crouch(false)
	assert_true(player._is_crouching)
	assert_true(player._standing_collision.disabled)
	ceiling.position.y = 4
	await get_tree().physics_frame
	player._set_crouch(false)
	assert_false(player._is_crouching)
	assert_false(player._standing_collision.disabled)

func test_missing_crouch_shape_keeps_actor_collision_enabled() -> void:
	var player := _player(false)
	player._set_crouch(true)
	assert_false(player._is_crouching)
	assert_false(player._standing_collision.disabled)

func after_each() -> void:
	await get_tree().process_frame

func test_projectile_applies_damage_scale_and_ignores_triggers() -> void:
	var body := _target(Vector3(0, 0, -10))
	var trigger := Area3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = Vector3(3, 3, 3)
	trigger.add_child(collision)
	trigger.position = Vector3(0, 0, -5)
	add_child_autofree(trigger)
	var projectile := _projectile()
	projectile.speed = 1000
	var action := CombatAction.new()
	action.base_damage[&"piercing"] = 10
	action.crit_chance = 0
	assert_false(projectile.launch(action, "archer", Vector3.FORWARD, [], &"", -1.0))
	assert_true(projectile.launch(action, "archer", Vector3.FORWARD, [], &"bow", 0.5))
	await get_tree().physics_frame
	projectile._physics_process(0.02)
	assert_eq(body.received.size(), 1, "The trigger volume does not stop the arrow.")
	if not body.received.is_empty(): assert_eq(body.received[0].damage_effects[&"piercing"], 5.0)
