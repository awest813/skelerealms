class_name WeaponController
extends Node
## Genre-agnostic weapon controller: turns trigger input into shots.
##
## Drives a [WeaponComponent] according to the equipped weapon's fire mode
## (single / semi / full-auto / burst), manages aiming-down-sights and recoil
## state, computes spread, and delegates hit resolution to [HitPipeline].
## Animation and audio are exposed as signals so a puppet or genre-specific
## controller can hook them without the framework knowing about any particular
## weapon feel. A fantasy bow, a sci-fi rifle and a modern pistol all use this
## same controller with different [WeaponDefinition] data.
##
## Hit resolution is separate from firing: [method pull_trigger] / auto-fire
## release shots (weapon state + [signal shot_fired]); the consumer calls
## [method resolve_shot] with a muzzle transform and physics space to land the
## hit. This keeps the controller testable headless and decoupled from puppets.


signal shot_fired(action: CombatAction)
signal dry_fire
signal aim_changed(aiming: bool)
signal reload_started
signal reload_finished

## Automatically start a reload when a shot comes up empty.
@export var auto_reload: bool = true
## Recoil recovery rate (recoil units per second).
@export var recoil_recovery_rate: float = 6.0

## The weapon component this controller drives.
var weapon_component: WeaponComponent
## Whether the trigger is currently held.
var trigger_held: bool = false
## Whether the shooter is aiming down sights.
var aiming: bool = false
## ADS transition progress, 0 (hip) to 1 (fully aimed).
var ads_progress: float = 0.0
## Accumulated recoil (decays over time); feeds spread and camera kick.
var recoil_accumulated: float = 0.0
## Shots left in the current burst.
var _burst_remaining: int = 0
## Latch so semi/single fire once per pull.
var _semi_latched: bool = false
var _shot_context:Dictionary = {}


func _init() -> void:
	name = "WeaponController"


## Link the controller to a weapon component. Re-linking disconnects the
## previous component so reload signals are not emitted twice.
func setup(component: WeaponComponent) -> void:
	var previous := weapon_component
	weapon_component = component
	if previous != null and previous != component and is_instance_valid(previous):
		if previous.reload_started.is_connected(reload_started.emit):
			previous.reload_started.disconnect(reload_started.emit)
		if previous.reload_finished.is_connected(reload_finished.emit):
			previous.reload_finished.disconnect(reload_finished.emit)
		if previous.weapon_equipped.is_connected(_on_weapon_equipped): previous.weapon_equipped.disconnect(_on_weapon_equipped)
		if previous.weapon_unequipped.is_connected(reset_transient): previous.weapon_unequipped.disconnect(reset_transient)
		if previous.state_restored.is_connected(reset_transient): previous.state_restored.disconnect(reset_transient)
	if previous != component: reset_transient()
	if is_instance_valid(weapon_component):
		if not weapon_component.reload_started.is_connected(reload_started.emit):
			weapon_component.reload_started.connect(reload_started.emit)
		if not weapon_component.reload_finished.is_connected(reload_finished.emit):
			weapon_component.reload_finished.connect(reload_finished.emit)
		if not weapon_component.weapon_equipped.is_connected(_on_weapon_equipped): weapon_component.weapon_equipped.connect(_on_weapon_equipped)
		if not weapon_component.weapon_unequipped.is_connected(reset_transient): weapon_component.weapon_unequipped.connect(reset_transient)
		if not weapon_component.state_restored.is_connected(reset_transient): weapon_component.state_restored.connect(reset_transient)


func _on_weapon_equipped(_definition:WeaponDefinition) -> void:
	reset_transient()


## Cancel unsaved input/presentation state on relink, swap, load, death or focus loss.
func reset_transient() -> void:
	release_trigger()
	set_aiming(false)
	ads_progress = 0
	recoil_accumulated = 0
	_shot_context = {}


func _process(delta: float) -> void:
	if not is_finite(delta) or delta < 0: return
	if not is_instance_valid(weapon_component) or not weapon_component._owner_available():
		reset_transient()
		return
	if weapon_component.equipped == null:
		return
	var def := weapon_component.equipped
	if not def.validate().is_empty():
		reset_transient()
		return

	# ADS transition.
	var target := 1.0 if aiming else 0.0
	var ads_time := maxf(def.ads_time, 0.001)
	ads_progress = move_toward(ads_progress, target, delta / ads_time)

	# Recoil recovery.
	recoil_accumulated = maxf(recoil_accumulated - recoil_recovery_rate * delta, 0.0)

	# Continuous fire modes never reach _release_shot() when empty because
	# can_fire() is false, so trigger the auto-reload here as well.
	if (
		trigger_held
		and auto_reload
		and weapon_component.get_ready_ammo() == 0
		and weapon_component._state == WeaponComponent.WeaponState.READY
	):
		weapon_component.start_reload()

	# Continuous fire modes.
	if trigger_held and (def.fire_mode == WeaponDefinition.FireMode.FULL_AUTO or def.fire_mode == WeaponDefinition.FireMode.BURST):
		if weapon_component.can_fire():
			_release_shot()
			if def.fire_mode == WeaponDefinition.FireMode.BURST:
				_burst_remaining -= 1
				if _burst_remaining <= 0:
					trigger_held = false


## Press the trigger. Single/semi fire once per pull; auto/burst fire while held.
func pull_trigger() -> void:
	if not is_instance_valid(weapon_component) or weapon_component.equipped == null or _semi_latched:
		return
	var def := weapon_component.equipped
	_semi_latched = true
	trigger_held = true
	match def.fire_mode:
		WeaponDefinition.FireMode.SINGLE, WeaponDefinition.FireMode.SEMI_AUTO:
			_release_shot()
		WeaponDefinition.FireMode.BURST:
			_burst_remaining = maxi(def.burst_count, 1)
			if weapon_component.can_fire():
				_release_shot()
				_burst_remaining -= 1
			if _burst_remaining <= 0:
				trigger_held = false
		WeaponDefinition.FireMode.FULL_AUTO:
			if weapon_component.can_fire():
				_release_shot()


## Release the trigger; cancels any ongoing burst.
func release_trigger() -> void:
	trigger_held = false
	_burst_remaining = 0
	_semi_latched = false


## Toggle aiming down sights.
func set_aiming(value: bool) -> void:
	if aiming != value:
		aiming = value
		aim_changed.emit(value)


## Current spread in degrees: hip/ads blend plus accumulated recoil.
func compute_spread() -> float:
	if not is_instance_valid(weapon_component) or weapon_component.equipped == null:
		return 0.0
	var def := weapon_component.equipped
	var base := lerpf(def.spread, def.ads_spread, ads_progress)
	return base + recoil_accumulated if is_finite(base) and is_finite(recoil_accumulated) else 0.0


func _release_shot() -> void:
	var component := weapon_component
	if not is_instance_valid(component): return
	var result := component.try_fire()
	match result:
		WeaponComponent.FireResult.FIRED:
			if not is_instance_valid(component) or component.last_shot.is_empty(): return
			_shot_context = component.last_shot.duplicate(true)
			recoil_accumulated += float(_shot_context.recoil)
			_shot_context["spread_degrees"] = lerpf(float(_shot_context.spread), float(_shot_context.ads_spread), ads_progress) + recoil_accumulated
			shot_fired.emit(_shot_context.action)
		WeaponComponent.FireResult.EMPTY:
			dry_fire.emit()
			if auto_reload and is_instance_valid(component):
				component.start_reload()


## Apply the current spread to a direction (random cone). Returns a normalized
## direction. Used by [method resolve_shot].
func apply_spread(direction: Vector3, degrees:float = -1.0) -> Vector3:
	if not direction.is_finite() or direction.is_zero_approx(): return Vector3.ZERO
	var spread_rad := deg_to_rad(clampf(compute_spread() if degrees < 0 else degrees, 0, 89))
	if spread_rad <= 0.0:
		return direction.normalized()
	var dir := direction.normalized()
	var right := dir.cross(Vector3.UP)
	if right.length_squared() < 0.0001:
		right = dir.cross(Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(dir).normalized()
	var angle := randf() * TAU
	var radius := randf() * spread_rad
	var offset := (right * cos(angle) + up * sin(angle)) * tan(radius)
	return (dir + offset).normalized()


## Resolve a shot against the physics world through [HitPipeline], applying
## spread and the weapon's condition damage scale. For a multi-ray shot,
## returns the most effective hit while still resolving every ray.
func resolve_shot(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	direction: Vector3,
	exclude: Array[RID] = [],
	up_hint: Vector3 = Vector3.UP,
) -> HitPipeline.HitResult:
	if space_state == null: return HitPipeline.HitResult.MISSED
	if not _shot_context.is_empty():
		return HitPipeline.resolve_hitscan_pattern(space_state, from, apply_spread(direction, _shot_context.spread_degrees),
			_shot_context.action, _shot_context.offender, _shot_context.weapon_id, exclude,
			_shot_context.damage_scale, _shot_context.projectile_offsets, up_hint)
	if not is_instance_valid(weapon_component) or weapon_component.equipped == null:
		return HitPipeline.HitResult.MISSED
	var def := weapon_component.equipped
	if def.attack_action == null:
		return HitPipeline.HitResult.MISSED
	var offender := ""
	if weapon_component.parent_entity:
		offender = weapon_component.parent_entity.name
	var spread_dir := apply_spread(direction)
	return HitPipeline.resolve_hitscan_pattern(
		space_state, from, spread_dir, def.attack_action,
		offender, def.id, exclude, weapon_component.get_damage_scale(), def.projectile_offsets, up_hint,
	)
