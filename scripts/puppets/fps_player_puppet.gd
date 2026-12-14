class_name FPSPlayerPuppet
extends CharacterBody3D
## First-person player puppet for Skelerealms.
##
## Attach this script to a [CharacterBody3D] scene that will be used as the
## in-scene puppet for a player [SKEntity]. The scene is normally placed as a
## child of a [PuppetSpawnerComponent]; [PlayerComponent] then connects the
## [signal update_position] signal automatically so the entity stays in sync.
##
## [b]Required child nodes[/b] (configure paths via exports if names differ):
## [br]• A [Camera3D] — default path [code]Camera3D[/code]
## [br]• A [CollisionShape3D] for standing — default path [code]StandingCollisionShape[/code]
## [br]• A [CollisionShape3D] for crouching (optional) — default [code]CrouchingCollisionShape[/code]
##
## [b]Required input actions[/b] (add to your project's Input Map):
## [br]• [code]move_forward[/code], [code]move_back[/code], [code]move_left[/code], [code]move_right[/code]
## [br]• [code]jump[/code]
## [br]• [code]sprint[/code]
## [br]• [code]crouch[/code]
## [br]• [code]interact[/code]
##
## See [code]docs/user guide/fps_controller.md[/code] for full setup instructions.


## Emitted every physics frame with the puppet's world position so the entity
## position stays in sync. [PlayerComponent] connects this automatically.
signal update_position(pos: Vector3)

# ── Node paths ───────────────────────────────────────────────────────────────
@export_group("Node Paths")
## Path to the [Camera3D] used as the player's eye.
@export_node_path("Camera3D") var camera_path: NodePath = ^"Camera3D"
## Path to the standing [CollisionShape3D].
@export_node_path("CollisionShape3D") var standing_collision_path: NodePath = ^"StandingCollisionShape"
## Path to the crouching [CollisionShape3D]. Leave blank to skip.
@export_node_path("CollisionShape3D") var crouching_collision_path: NodePath = ^"CrouchingCollisionShape"
## Path to the [SKHUDShell] for interaction prompts and crosshair updates.
## Leave blank to skip HUD integration.
@export_node_path("Control") var hud_path: NodePath

# ── Movement ─────────────────────────────────────────────────────────────────
@export_group("Movement")
## Normal walking speed (m/s).
@export var walk_speed: float = 5.0
## Sprint speed (m/s). Applied while the [code]sprint[/code] action is held.
@export var sprint_speed: float = 8.0
## Crouch movement speed (m/s).
@export var crouch_speed: float = 3.0
## Impulse applied when jumping.
@export var jump_velocity: float = 4.5
## How much the camera drops when crouching (metres). Positive = down.
@export var crouch_depth: float = 0.9
## Velocity interpolation speed while grounded. Higher = snappier.
@export var lerp_speed: float = 10.0
## Velocity interpolation speed while airborne.
@export var air_lerp_speed: float = 6.0

# ── Camera ───────────────────────────────────────────────────────────────────
@export_group("Camera")
## Degrees of rotation per pixel of mouse movement.
@export var mouse_sensitivity: float = 0.25
## If [code]true[/code], moving the mouse up pitches the camera downward.
@export var invert_y: bool = false
## Furthest the view can pitch up or down, in degrees.
@export_range(1.0, 89.9) var max_pitch_degrees: float = 89.0
## Gamepad/keyboard look speed in degrees per second at full stick, read from
## the [code]look_left[/code], [code]look_right[/code], [code]look_up[/code]
## and [code]look_down[/code] actions when they exist in the Input Map.
@export var stick_look_speed: float = 160.0
## Look sensitivity multiplier while fully aimed down sights.
@export_range(0.05, 1.0) var ads_sensitivity_multiplier: float = 0.65
## Base field of view. 0 keeps the camera's own [member Camera3D.fov].
@export var base_fov: float = 0.0
## Field of view added while sprinting (degrees). Ignored while aimed.
@export var sprint_fov_boost: float = 6.0
## Apply recoil kick, damage shake and FOV changes. Off leaves the camera
## exactly as the player's look sets it.
@export var camera_feel_enabled: bool = true
## View climb in degrees per unit of weapon recoil.
@export var recoil_kick_degrees: float = 1.2
## Degrees per second the view settles back after recoil.
@export var recoil_return_speed: float = 9.0
## Screen shake (trauma) caused by losing a full health bar at once; smaller
## hits shake proportionally. 0 disables damage shake.
@export var damage_shake: float = 1.5

# ── Headbob ──────────────────────────────────────────────────────────────────
@export_group("Headbob")
@export var headbob_walk_intensity: float = 0.03
@export var headbob_walk_speed: float = 12.0
@export var headbob_sprint_intensity: float = 0.05
@export var headbob_sprint_speed: float = 16.0
@export var headbob_crouch_intensity: float = 0.08
@export var headbob_crouch_speed: float = 8.0

# ── Stamina ──────────────────────────────────────────────────────────────────
@export_group("Stamina")
## Moxie (stamina) drained per second while sprinting. Set to 0 to disable.
@export var sprint_moxie_drain: float = 5.0
## Moxie spent per jump. A winded or short player cannot jump. 0 = free.
@export var jump_moxie_cost: float = 0.0
## Movement speed multiplier while carrying more than the inventory's
## capacity. Overencumbered players also cannot sprint or jump.
@export var encumbered_speed_multiplier: float = 0.5

# ── Interaction ──────────────────────────────────────────────────────────────
@export_group("Interaction")
## Maximum distance (metres) at which the player can interact with objects.
@export var interaction_range: float = 2.5
## Input action name for the interact button.
@export var interact_action: StringName = &"interact"

# ── Private ──────────────────────────────────────────────────────────────────
var _camera: Camera3D
var _standing_collision: CollisionShape3D
var _crouching_collision: CollisionShape3D
var _hud: Control  # SKHUDShell — kept as Control to avoid hard type dep

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _is_sprinting: bool = false
var _is_crouching: bool = false
var _wiggle_index: float = 0.0
var _camera_base_y: float = 0.0
## Current crouch camera offset; headbob adds to this base instead of replacing it.
var _crouch_offset: float = 0.0
var _crouch_tween: Tween

var _vitals: VitalsComponent
var _entity: SKEntity

## Recoil, shake and FOV state. Tune or drive it directly (e.g.
## [code]puppet.camera_feel.add_trauma(0.6)[/code] for an explosion).
var camera_feel := SKCameraFeel.new()
## Weapon controller whose shots kick the view and whose ADS zooms it. Set it
## after creating the controller; leave null for weaponless games.
var weapon_controller: WeaponController:
	set(value):
		if is_instance_valid(weapon_controller) and weapon_controller.shot_fired.is_connected(_on_shot_fired):
			weapon_controller.shot_fired.disconnect(_on_shot_fired)
		weapon_controller = value
		if is_instance_valid(weapon_controller):
			weapon_controller.shot_fired.connect(_on_shot_fired)
## Player look pitch in radians, without recoil.
var _look_pitch: float = 0.0
## The pitch last written to the camera, to notice outside writes (loads).
var _applied_pitch: float = 0.0
var _applied_yaw: float = 0.0
var _last_health: float = -1.0
var _moving: bool = false


func _ready() -> void:
	_camera = get_node_or_null(camera_path) as Camera3D
	if not _camera:
		push_warning("FPSPlayerPuppet '%s': no Camera3D found at '%s'." % [name, camera_path])

	if not standing_collision_path.is_empty():
		_standing_collision = get_node_or_null(standing_collision_path) as CollisionShape3D
	if not crouching_collision_path.is_empty():
		_crouching_collision = get_node_or_null(crouching_collision_path) as CollisionShape3D

	if not hud_path.is_empty():
		_hud = get_node_or_null(hud_path)

	if _camera:
		_camera_base_y = _camera.position.y
		_look_pitch = _camera.rotation.x
		_applied_pitch = _look_pitch
		_applied_yaw = _camera.rotation.y
		if base_fov <= 0.0:
			base_fov = _camera.fov

	# Mouse capture is owned by GameInfo's skelerealms/capture_mouse_on_start
	# setting; the puppet must not override projects that manage the cursor.

	# Resolve the parent entity (puppet → PuppetSpawnerComponent → SKEntity).
	var parent_component := get_parent()
	if parent_component and parent_component.get_parent() is SKEntity:
		_entity = parent_component.get_parent() as SKEntity
		_vitals = _entity.get_component("VitalsComponent") as VitalsComponent


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_handle_mouse_look(event as InputEventMouseMotion)


func _handle_mouse_look(event: InputEventMouseMotion) -> void:
	if not _camera:
		return
	var scale := mouse_sensitivity * look_sensitivity_scale()
	# Mouse up (negative relative.y) looks up; invert flips it.
	add_look(-event.relative.x * scale, (event.relative.y if invert_y else -event.relative.y) * scale)


## Turn the view by [param yaw_degrees] (positive = left) and
## [param pitch_degrees] (positive = up). Pitch is clamped to
## [member max_pitch_degrees].
func add_look(yaw_degrees: float, pitch_degrees: float) -> void:
	if not _camera or not is_finite(yaw_degrees) or not is_finite(pitch_degrees):
		return
	_adopt_external_pitch()
	rotate_y(deg_to_rad(yaw_degrees))
	var limit := deg_to_rad(max_pitch_degrees)
	_look_pitch = clampf(_look_pitch + deg_to_rad(pitch_degrees), -limit, limit)
	_apply_camera()


## Set the look direction outright (yaw on the body, pitch on the camera), in
## radians. Clears recoil and shake; use when restoring a save or teleporting.
func set_look(yaw: float, pitch: float) -> void:
	if not is_finite(yaw) or not is_finite(pitch):
		return
	rotation.y = yaw
	var limit := deg_to_rad(max_pitch_degrees)
	_look_pitch = clampf(pitch, -limit, limit)
	camera_feel.reset()
	_apply_camera()


## Player look pitch in radians, without the transient recoil offset. Save
## this rather than the camera's rotation.
func get_look_pitch() -> float:
	_adopt_external_pitch()
	return _look_pitch


## Sensitivity multiplier for the current aim state (1 at the hip, down to
## [member ads_sensitivity_multiplier] fully aimed).
func look_sensitivity_scale() -> float:
	var ads := weapon_controller.ads_progress if is_instance_valid(weapon_controller) else 0.0
	return lerpf(1.0, ads_sensitivity_multiplier, clampf(ads, 0.0, 1.0))


## Whether the player is sprinting this frame.
func is_sprinting() -> bool:
	return _is_sprinting


## Shake the view (0..1 trauma; see [method SKCameraFeel.add_trauma]).
func add_trauma(amount: float) -> void:
	camera_feel.add_trauma(amount)


func _on_shot_fired(_action: CombatAction) -> void:
	if not camera_feel_enabled or not is_instance_valid(weapon_controller):
		return
	var weapon := weapon_controller.weapon_component
	if is_instance_valid(weapon):
		# Record the kick but leave the camera alone until the next update:
		# the shot being fired resolves along the current aim (first-shot
		# accuracy), whatever order shot_fired handlers run in.
		_adopt_external_pitch()
		camera_feel.recoil_kick_degrees = recoil_kick_degrees
		camera_feel.kick(float(weapon.last_shot.get("recoil", 0.0)))


## A script turned the camera directly (an older save loader, a cutscene,
## [method Node3D.look_at]): take its pitch as the new look pitch, move its
## yaw onto the body (the view does not change) and drop transient offsets.
func _adopt_external_pitch() -> void:
	if not _camera:
		return
	var pitch_changed := not is_equal_approx(_camera.rotation.x, _applied_pitch)
	var yaw_changed := not is_equal_approx(_camera.rotation.y, _applied_yaw)
	if not pitch_changed and not yaw_changed:
		return
	if yaw_changed:
		rotation.y += _camera.rotation.y
		_camera.rotation.y = 0.0
	_look_pitch = _camera.rotation.x
	camera_feel.reset()
	_applied_pitch = _camera.rotation.x
	_applied_yaw = 0.0


func _apply_camera() -> void:
	if not _camera:
		return
	var limit := deg_to_rad(max_pitch_degrees)
	var recoil_pitch := deg_to_rad(camera_feel.recoil_pitch) if camera_feel_enabled else 0.0
	_camera.rotation.x = clampf(_look_pitch + recoil_pitch, -limit, limit)
	_camera.rotation.y = deg_to_rad(camera_feel.recoil_yaw) if camera_feel_enabled else 0.0
	_applied_pitch = _camera.rotation.x
	_applied_yaw = _camera.rotation.y


func _update_camera(delta: float) -> void:
	if not _camera:
		return
	_adopt_external_pitch()
	# Stick look.
	if InputMap.has_action(&"look_left") and InputMap.has_action(&"look_right") \
			and InputMap.has_action(&"look_up") and InputMap.has_action(&"look_down"):
		var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
		if not stick.is_zero_approx():
			var rate := stick_look_speed * look_sensitivity_scale() * delta
			add_look(-stick.x * rate, (stick.y if invert_y else -stick.y) * rate)
	# Damage shake.
	if _vitals and damage_shake > 0.0:
		var health: float = _vitals.vitals.get("health", 0.0)
		if _last_health >= 0.0 and health < _last_health:
			var max_health := maxf(float(_vitals.vitals.get("max_health", 100.0)), 1.0)
			camera_feel.add_trauma((_last_health - health) / max_health * damage_shake)
		_last_health = health
	if not camera_feel_enabled:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0
		_apply_camera()
		return
	camera_feel.recoil_return_speed = recoil_return_speed
	camera_feel.step(delta)
	_camera.h_offset = camera_feel.shake_offset.x
	_camera.v_offset = camera_feel.shake_offset.y
	# Field of view: ADS zoom and sprint widening.
	var ads := 0.0
	var ads_multiplier := 1.0
	if is_instance_valid(weapon_controller):
		ads = weapon_controller.ads_progress
		var weapon := weapon_controller.weapon_component
		if is_instance_valid(weapon) and weapon.equipped:
			ads_multiplier = weapon.equipped.ads_fov_multiplier
	var boost := sprint_fov_boost if _is_sprinting and _moving else 0.0
	if base_fov > 0.0:
		_camera.fov = camera_feel.step_fov(SKCameraFeel.target_fov(base_fov, ads, ads_multiplier, boost), delta)
	_apply_camera()


## Apply a door's camera orientation while keeping the collision body upright.
func set_arrival_rotation(orientation:Quaternion) -> void:
	rotation = Vector3(0.0, orientation.get_euler().y, 0.0)
	if _camera:
		_camera.global_basis = Basis(orientation)


func _physics_process(delta: float) -> void:
	# ── Gravity ──────────────────────────────────────────────────────────────
	if not is_on_floor():
		velocity.y -= _gravity * delta

	# ── Jump ─────────────────────────────────────────────────────────────────
	if Input.is_action_just_pressed("jump") and is_on_floor() and not is_overencumbered() and _can_pay_jump():
		velocity.y = jump_velocity

	# ── Crouch ───────────────────────────────────────────────────────────────
	var want_crouch := Input.is_action_pressed("crouch")
	if want_crouch != _is_crouching:
		_set_crouch(want_crouch)

	# ── Sprint ────────────────────────────────────────────────────────────────
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	_moving = not input_dir.is_zero_approx()
	_is_sprinting = can_sprint() and _moving and Input.is_action_pressed("sprint")

	# Standing still or airborne with sprint held costs nothing.
	if _is_sprinting and _vitals and is_on_floor() and sprint_moxie_drain > 0.0:
		_vitals.change_moxie(-sprint_moxie_drain * _sprint_cost_multiplier() * delta)

	# ── Horizontal movement ───────────────────────────────────────────────────
	var current_speed: float = sprint_speed if _is_sprinting else (crouch_speed if _is_crouching else walk_speed)
	if is_overencumbered():
		current_speed *= clampf(encumbered_speed_multiplier, 0.0, 1.0)
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	var lerp_factor := lerp_speed if is_on_floor() else air_lerp_speed
	var weight: float = clampf(lerp_factor * delta, 0.0, 1.0)
	velocity.x = lerp(velocity.x, direction.x * current_speed, weight)
	velocity.z = lerp(velocity.z, direction.z * current_speed, weight)
	move_and_slide()

	# ── Headbob and camera feel ───────────────────────────────────────────────
	_update_headbob(delta, direction)
	_update_camera(delta)

	# ── Sync entity position ──────────────────────────────────────────────────
	update_position.emit(global_position)

	# ── Interaction prompt ────────────────────────────────────────────────────
	_update_interaction_prompt()


## Whether the player may sprint now: standing and not winded (stamina must
## recover past [member VitalsComponent.exhaustion_recovery] after running
## out, so sprint does not stutter at empty).
func can_sprint() -> bool:
	return not _is_crouching and (not _vitals or not _vitals.is_winded) and not is_overencumbered()


## Whether the player's inventory is over its carry capacity.
func is_overencumbered() -> bool:
	if not is_instance_valid(_entity):
		return false
	var inventory := _entity.get_node_or_null(^"InventoryComponent") as InventoryComponent
	return inventory != null and inventory.is_overencumbered()


func _can_pay_jump() -> bool:
	if jump_moxie_cost <= 0.0 or not _vitals:
		return true
	return _vitals.spend_moxie(jump_moxie_cost * _sprint_cost_multiplier())


func _sprint_cost_multiplier() -> float:
	return PerkSystem.multiplier(_entity, &"sprint_cost") if is_instance_valid(_entity) else 1.0


func _set_crouch(crouching: bool) -> void:
	if not crouching and _is_crouching and not can_stand():
		return
	# A missing crouch shape must never disable the actor's only collision.
	if crouching and _crouching_collision == null:
		return
	_is_crouching = crouching
	if _standing_collision:
		_standing_collision.disabled = crouching
	if _crouching_collision:
		_crouching_collision.disabled = not crouching
	var target_offset := -crouch_depth if crouching else 0.0
	if is_instance_valid(_crouch_tween):
		_crouch_tween.kill()
	_crouch_tween = create_tween()
	_crouch_tween.tween_property(self, "_crouch_offset", target_offset, 0.15)


## Test the authored standing volume before uncrouching under a ceiling.
func can_stand() -> bool:
	if _standing_collision == null or _standing_collision.shape == null or not is_inside_tree():
		return true
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _standing_collision.shape
	query.transform = _standing_collision.global_transform
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	# Ignore touching floor surfaces; only actual overlap blocks standing.
	query.margin = 0.0
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _update_headbob(delta: float, direction: Vector3) -> void:
	if not _camera:
		return
	var camera_base := _camera_base_y + _crouch_offset
	if direction.is_zero_approx() or not is_on_floor():
		# Smoothly return to the current (crouched or standing) base position.
		var return_weight: float = clampf(lerp_speed * delta, 0.0, 1.0)
		_camera.position.y = lerp(_camera.position.y, camera_base, return_weight)
		_camera.position.x = lerp(_camera.position.x, 0.0, return_weight)
		return

	var intensity: float
	var speed: float
	if _is_crouching:
		intensity = headbob_crouch_intensity
		speed = headbob_crouch_speed
	elif _is_sprinting:
		intensity = headbob_sprint_intensity
		speed = headbob_sprint_speed
	else:
		intensity = headbob_walk_intensity
		speed = headbob_walk_speed

	_wiggle_index += delta * speed
	_camera.position.y = camera_base + sin(_wiggle_index) * intensity
	# Horizontal sway uses half the vertical frequency for a natural figure-8 motion.
	_camera.position.x = sin(_wiggle_index * 0.5) * intensity


func _update_interaction_prompt() -> void:
	if not _camera:
		return

	var space := get_world_3d().direct_space_state
	var from := _camera.global_position
	var to := from + (-_camera.global_transform.basis.z * interaction_range)
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = [get_rid()]
	var result := space.intersect_ray(ray)

	if result.is_empty():
		_hide_prompt()
		_set_crosshair(&"default")
		return

	var collider: Object = result["collider"]

	# ── InteractiveObject (world object) ──────────────────────────────────────
	var io := _find_interactive_object(collider as Node)
	if io and io.interactible:
		_show_prompt("%s %s" % [io.interact_verb, io.object_name], interact_action)
		_set_crosshair(&"interactive")
		if Input.is_action_just_pressed(interact_action):
			io.interact(_entity.name if _entity else "")
		return

	# ── SKEntity with InteractiveComponent ────────────────────────────────────
	var ic := _find_interactive_component(collider as Node)
	if ic and ic.interactible:
		_show_prompt("%s %s" % [ic.interact_verb, ic.interact_name], interact_action)
		_set_crosshair(&"interactive")
		if Input.is_action_just_pressed(interact_action):
			ic.interact(_entity.name if _entity else "")
		return

	_hide_prompt()
	_set_crosshair(&"default")


## Walk the scene tree from [param node] upward looking for an [InteractiveObject].
func _find_interactive_object(node: Node) -> InteractiveObject:
	var n := node
	while n:
		if n is InteractiveObject:
			return n as InteractiveObject
		n = n.get_parent()
	return null


## Walk the scene tree from [param node] upward to find an [SKEntity] that has
## an [InteractiveComponent].
func _find_interactive_component(node: Node) -> InteractiveComponent:
	var n := node
	while n:
		if n is SKEntity:
			return (n as SKEntity).get_component("InteractiveComponent") as InteractiveComponent
		n = n.get_parent()
	return null


func _show_prompt(text: String, action: StringName) -> void:
	if _hud and _hud.has_method("show_interaction_prompt"):
		_hud.call("show_interaction_prompt", text, action)


func _hide_prompt() -> void:
	if _hud and _hud.has_method("hide_interaction_prompt"):
		_hud.call("hide_interaction_prompt")


func _set_crosshair(state: StringName) -> void:
	if _hud and _hud.has_method("set_crosshair_state"):
		_hud.call("set_crosshair_state", state)
