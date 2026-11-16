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
	if weapon_component:
		if not weapon_component.reload_started.is_connected(reload_started.emit):
			weapon_component.reload_started.connect(reload_started.emit)
		if not weapon_component.reload_finished.is_connected(reload_finished.emit):
			weapon_component.reload_finished.connect(reload_finished.emit)


func _process(delta: float) -> void:
	if weapon_component == null or weapon_component.equipped == null:
		return
	var def := weapon_component.equipped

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
	if weapon_component == null or weapon_component.equipped == null:
		return
	var def := weapon_component.equipped
	trigger_held = true
	match def.fire_mode:
		WeaponDefinition.FireMode.SINGLE, WeaponDefinition.FireMode.SEMI_AUTO:
			if not _semi_latched:
				_semi_latched = true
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
	if weapon_component == null or weapon_component.equipped == null:
		return 0.0
	var def := weapon_component.equipped
	var base := lerpf(def.spread, def.ads_spread, ads_progress)
	return base + recoil_accumulated


func _release_shot() -> void:
	var result := weapon_component.try_fire()
	match result:
		WeaponComponent.FireResult.FIRED:
			recoil_accumulated += weapon_component.equipped.recoil
			shot_fired.emit(weapon_component.equipped.attack_action)
		WeaponComponent.FireResult.EMPTY:
			dry_fire.emit()
			if auto_reload:
				weapon_component.start_reload()


## Apply the current spread to a direction (random cone). Returns a normalized
## direction. Used by [method resolve_shot].
func apply_spread(direction: Vector3) -> Vector3:
	var spread_rad := deg_to_rad(compute_spread())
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
## spread and the weapon's condition damage scale. Returns the hit result.
func resolve_shot(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	direction: Vector3,
	exclude: Array[RID] = [],
) -> HitPipeline.HitResult:
	if weapon_component == null or weapon_component.equipped == null:
		return HitPipeline.HitResult.MISSED
	var def := weapon_component.equipped
	if def.attack_action == null:
		return HitPipeline.HitResult.MISSED
	var offender := ""
	if weapon_component.parent_entity:
		offender = weapon_component.parent_entity.name
	var spread_dir := apply_spread(direction)
	return HitPipeline.resolve_hitscan(
		space_state, from, spread_dir, def.attack_action,
		offender, def.id, exclude, weapon_component.get_damage_scale(),
	)
