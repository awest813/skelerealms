class_name WeaponPuppetBridge
extends Node
## Bridges a [WeaponController] to a scene puppet.
##
## The framework deliberately does not know about animation players, audio
## streams or muzzle marker layouts. This node supplies the missing scene glue:
## [br]• [method get_muzzle_position] / [method get_muzzle_direction] for aiming.
## [br]• [method get_exclusions] so the shooter (and any configured extras) does
##   not shoot itself through its own collision body.
## [br]• [method resolve_shot] which feeds the muzzle transform and exclusions
##   into [method WeaponController.resolve_shot].
## [br]• [signal animation_requested] / [signal sound_requested] driven by the
##   presentation ids on the equipped [WeaponDefinition].
##
## The game binds those two signals to its own animation state machine and audio
## player. A fantasy bow, a modern rifle and a sci-fi caster use the same bridge.


## Emitted when the equipped weapon asks for an animation.
signal animation_requested(animation: StringName)
## Emitted when the equipped weapon asks for a sound.
signal sound_requested(sound: StringName)
## Emitted after [method resolve_shot] resolves against the physics world.
signal shot_resolved(result: HitPipeline.HitResult)

## The controller whose shots this bridge presents and resolves.
@export var controller: WeaponController
## Marker at the muzzle. Falls back to the shooter/puppet position when unset.
@export var muzzle: Node3D
## The shooter's collision body (normally the puppet). Its RID is excluded from
## shot raycasts so the weapon cannot hit its own owner.
@export var shooter: Node3D
## Extra RIDs to exclude from shot raycasts (e.g. a vehicle the shooter rides).
var extra_exclusions: Array[RID] = []


func _ready() -> void:
	if is_instance_valid(controller):
		setup(controller, muzzle, shooter)


## Link the bridge to a controller and scene nodes. Safe to call more than once.
func setup(
	weapon_controller: WeaponController,
	muzzle_marker: Node3D = null,
	shooter_body: Node3D = null,
) -> void:
	if is_instance_valid(controller) and controller != weapon_controller:
		_disconnect_controller()
	controller = weapon_controller
	muzzle = muzzle_marker
	shooter = shooter_body
	if not is_instance_valid(controller):
		return
	if not controller.shot_fired.is_connected(_on_shot_fired):
		controller.shot_fired.connect(_on_shot_fired)
	if not controller.dry_fire.is_connected(_on_dry_fire):
		controller.dry_fire.connect(_on_dry_fire)
	if not controller.reload_started.is_connected(_on_reload_started):
		controller.reload_started.connect(_on_reload_started)


func _disconnect_controller() -> void:
	if not is_instance_valid(controller):
		return
	if controller.shot_fired.is_connected(_on_shot_fired):
		controller.shot_fired.disconnect(_on_shot_fired)
	if controller.dry_fire.is_connected(_on_dry_fire):
		controller.dry_fire.disconnect(_on_dry_fire)
	if controller.reload_started.is_connected(_on_reload_started):
		controller.reload_started.disconnect(_on_reload_started)


## World-space muzzle position, falling back to the shooter then the weapon
## entity's logical position.
func get_muzzle_position() -> Vector3:
	if is_instance_valid(muzzle):
		return muzzle.global_position
	var body := _get_shooter()
	if is_instance_valid(body):
		return body.global_position
	return _get_entity_position()


## Normalized world-space muzzle direction (-Z of the muzzle marker).
func get_muzzle_direction() -> Vector3:
	if is_instance_valid(muzzle):
		return -muzzle.global_basis.z.normalized()
	var body := _get_shooter()
	if is_instance_valid(body):
		return -body.global_basis.z.normalized()
	return Vector3.FORWARD


## RIDs to exclude from this shot's raycast: the shooter's collision body and
## everything below it, plus [member extra_exclusions].
func get_exclusions() -> Array[RID]:
	var exclusions: Array[RID] = []
	var body := _get_shooter()
	if body is CollisionObject3D:
		exclusions.append((body as CollisionObject3D).get_rid())
		for node in body.find_children("*", "CollisionObject3D", true, false):
			exclusions.append((node as CollisionObject3D).get_rid())
	for rid in extra_exclusions:
		if not exclusions.has(rid):
			exclusions.append(rid)
	return exclusions


## Resolve the current shot from the muzzle through [HitPipeline], excluding the
## shooter. Returns the pipeline result.
func resolve_shot(space_state: PhysicsDirectSpaceState3D) -> HitPipeline.HitResult:
	if not is_instance_valid(controller):
		return HitPipeline.HitResult.MISSED
	var aim_node := muzzle if is_instance_valid(muzzle) else _get_shooter()
	var up_hint := aim_node.global_basis.y if is_instance_valid(aim_node) else Vector3.UP
	var result := controller.resolve_shot(
		space_state,
		get_muzzle_position(),
		get_muzzle_direction(),
		get_exclusions(),
		up_hint,
	)
	shot_resolved.emit(result)
	return result


func _get_shooter() -> Node3D:
	if is_instance_valid(shooter):
		return shooter
	if is_instance_valid(controller) and is_instance_valid(controller.weapon_component):
		var entity := controller.weapon_component.parent_entity
		if entity != null:
			var psc := entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
			if psc and psc.puppet is Node3D:
				return psc.puppet as Node3D
	return null


func _get_entity_position() -> Vector3:
	if is_instance_valid(controller) and is_instance_valid(controller.weapon_component):
		var entity := controller.weapon_component.parent_entity
		if entity != null:
			return entity.position
	return Vector3.ZERO


func _equipped_definition() -> WeaponDefinition:
	if not is_instance_valid(controller) or not is_instance_valid(controller.weapon_component):
		return null
	return controller.weapon_component.equipped


func _on_shot_fired(_action: CombatAction) -> void:
	if is_instance_valid(controller) and not controller._shot_context.is_empty():
		var shot := controller._shot_context
		if shot.fire_animation != &"": animation_requested.emit(shot.fire_animation)
		if shot.fire_sound != &"": sound_requested.emit(shot.fire_sound)
		return
	var def := _equipped_definition()
	if def == null:
		return
	if def.fire_animation != &"":
		animation_requested.emit(def.fire_animation)
	if def.fire_sound != &"":
		sound_requested.emit(def.fire_sound)


func _on_dry_fire() -> void:
	var def := _equipped_definition()
	if def == null:
		return
	if def.empty_animation != &"":
		animation_requested.emit(def.empty_animation)
	if def.empty_sound != &"":
		sound_requested.emit(def.empty_sound)


func _on_reload_started() -> void:
	var def := _equipped_definition()
	if def == null:
		return
	if def.reload_animation != &"":
		animation_requested.emit(def.reload_animation)
	if def.reload_sound != &"":
		sound_requested.emit(def.reload_sound)
