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
## Emitted by [method resolve_shot] for every ray (pellet) that struck a
## collider, wall or target, for decals, impact effects and hit markers.
## [param impact] holds result, position, normal, collider, distance, pellet.
signal shot_impacted(impact: Dictionary)

## Automatically start a reload when a shot comes up empty.
@export var auto_reload: bool = true
## Recoil recovery rate (recoil units per second).
@export var recoil_recovery_rate: float = 6.0
## Upper bound on accumulated recoil, in spread degrees, so sustained automatic
## fire settles into a wide but usable cone. 0 or less disables the cap.
@export var max_recoil: float = 10.0
## A semi/single pull that lands this close (seconds) before the shot interval
## elapses is buffered and fires as soon as it can, so fast clicking is not
## swallowed. 0 disables buffering.
@export var trigger_buffer_time: float = 0.1
## Pulling the trigger during a reload with a round still chambered cancels the
## reload and fires (shell-by-shell / tactical reload feel). Off by default.
@export var interrupt_reload_to_fire: bool = false
## Physics layers shot rays can hit.
@export_flags_3d_physics var shot_collision_mask: int = 0xFFFFFFFF
## Safety cap on shots released in one frame when the rate of fire outpaces
## the frame rate (automatic/burst catch-up).
const MAX_SHOTS_PER_FRAME := 8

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
## Remaining lifetime of a buffered semi/single pull (0 = nothing buffered).
var _buffered_pull: float = 0.0
var _shot_context:Dictionary = {}
## Optional RNG for spread, so replays and tests can be deterministic. Falls
## back to the global RNG when null.
var rng: RandomNumberGenerator = null
## Per-ray impacts of the last [method resolve_shot] call (see
## [method resolve_shot_rays]).
var last_impacts: Array[Dictionary] = []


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
	_buffered_pull = 0.0
	_shot_context = {}
	last_impacts = []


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

	# A buffered semi/single pull fires once the interval elapses.
	if _buffered_pull > 0.0:
		if weapon_component.get_shot_cooldown() <= 0.0:
			_buffered_pull = 0.0
			_release_shot()
		else:
			_buffered_pull = maxf(_buffered_pull - delta, 0.0)

	# Continuous fire modes.
	if trigger_held and (def.fire_mode == WeaponDefinition.FireMode.FULL_AUTO or def.fire_mode == WeaponDefinition.FireMode.BURST):
		_continue_fire(def)


## Press the trigger. Single/semi fire once per pull; auto/burst fire while held.
func pull_trigger() -> void:
	if not is_instance_valid(weapon_component) or weapon_component.equipped == null or _semi_latched:
		return
	var def := weapon_component.equipped
	_semi_latched = true
	trigger_held = true
	if interrupt_reload_to_fire and weapon_component.is_reloading() and weapon_component.chambered:
		weapon_component.cancel_reload()
	match def.fire_mode:
		WeaponDefinition.FireMode.SINGLE, WeaponDefinition.FireMode.SEMI_AUTO:
			var result := _release_shot()
			var cooldown := weapon_component.get_shot_cooldown() if is_instance_valid(weapon_component) else 0.0
			if result == WeaponComponent.FireResult.COOLDOWN and cooldown <= trigger_buffer_time:
				_buffered_pull = trigger_buffer_time
		WeaponDefinition.FireMode.BURST:
			_burst_remaining = maxi(def.burst_count, 1)
			_continue_fire(def)
		WeaponDefinition.FireMode.FULL_AUTO:
			_continue_fire(def)


## Release shots for a held automatic/burst trigger until the interval, the
## burst or the ammunition says stop. Running dry clicks once (and auto-reloads)
## and ends the hold: the shooter must pull again after reloading.
func _continue_fire(def: WeaponDefinition) -> void:
	for i in MAX_SHOTS_PER_FRAME:
		if not trigger_held or not is_instance_valid(weapon_component) or weapon_component.equipped != def:
			return
		var result := _release_shot()
		match result:
			WeaponComponent.FireResult.FIRED:
				if def.fire_mode == WeaponDefinition.FireMode.BURST:
					_burst_remaining -= 1
					if _burst_remaining <= 0:
						trigger_held = false
						return
			WeaponComponent.FireResult.EMPTY, WeaponComponent.FireResult.BROKEN:
				trigger_held = false
				_burst_remaining = 0
				return
			_:
				return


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


func _release_shot() -> WeaponComponent.FireResult:
	var component := weapon_component
	if not is_instance_valid(component): return WeaponComponent.FireResult.UNAVAILABLE
	var result := component.try_fire()
	match result:
		WeaponComponent.FireResult.FIRED:
			if not is_instance_valid(component) or component.last_shot.is_empty(): return result
			_shot_context = component.last_shot.duplicate(true)
			# The shot leaves with the recoil built up by earlier shots; its own
			# kick only affects the shots after it (first-shot accuracy).
			_shot_context["spread_degrees"] = lerpf(float(_shot_context.spread), float(_shot_context.ads_spread), ads_progress) + recoil_accumulated
			recoil_accumulated += float(_shot_context.recoil)
			if max_recoil > 0.0:
				recoil_accumulated = minf(recoil_accumulated, max_recoil)
			shot_fired.emit(_shot_context.action)
		WeaponComponent.FireResult.EMPTY:
			dry_fire.emit()
			if auto_reload and is_instance_valid(component):
				component.start_reload()
	return result


## Apply the current spread to a direction (random cone). Returns a normalized
## direction. Used by [method resolve_shot].
func apply_spread(direction: Vector3, degrees:float = -1.0) -> Vector3:
	return spread_direction(direction, compute_spread() if degrees < 0 else degrees, rng)


## Random direction inside a cone of [param degrees] half-angle around
## [param direction]. Returns [constant Vector3.ZERO] for an invalid direction.
static func spread_direction(direction: Vector3, degrees: float, generator: RandomNumberGenerator = null) -> Vector3:
	if not direction.is_finite() or direction.is_zero_approx(): return Vector3.ZERO
	var spread_rad := deg_to_rad(clampf(degrees if is_finite(degrees) else 0.0, 0, 89))
	if spread_rad <= 0.0:
		return direction.normalized()
	var dir := direction.normalized()
	var right := dir.cross(Vector3.UP)
	if right.length_squared() < 0.0001:
		right = dir.cross(Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(dir).normalized()
	var angle := (generator.randf() if generator else randf()) * TAU
	var radius := (generator.randf() if generator else randf()) * spread_rad
	var offset := (right * cos(angle) + up * sin(angle)) * tan(radius)
	return (dir + offset).normalized()


## Resolve a shot against the physics world through [HitPipeline], applying
## spread, condition damage scale and range falloff. Multi-pellet weapons cast
## one ray per pellet, each with its own spread; weapons with authored
## [member WeaponDefinition.projectile_offsets] cast one ray per offset around
## a single spread roll. Per-ray impacts are stored in [member last_impacts] and
## emitted through [signal shot_impacted]; the best outcome is returned
## (landed > blocked > parried > invincible > missed). Every ray is resolved.
func resolve_shot(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	direction: Vector3,
	exclude: Array[RID] = [],
	up_hint: Vector3 = Vector3.UP,
) -> HitPipeline.HitResult:
	last_impacts = []
	if space_state == null: return HitPipeline.HitResult.MISSED
	var shot := _shot_context
	var spread_degrees := -1.0
	if not shot.is_empty():
		spread_degrees = float(shot.get("spread_degrees", -1.0))
	else:
		if not is_instance_valid(weapon_component) or weapon_component.equipped == null:
			return HitPipeline.HitResult.MISSED
		var def := weapon_component.equipped
		if def.attack_action == null:
			return HitPipeline.HitResult.MISSED
		shot = weapon_component.describe_shot(def, def.attack_action, weapon_component.get_damage_scale())
	if spread_degrees < 0.0:
		spread_degrees = compute_spread()
	last_impacts = resolve_shot_rays(space_state, from, direction, exclude, shot, spread_degrees, rng, shot_collision_mask, up_hint)
	for impact in last_impacts:
		if impact.hit:
			shot_impacted.emit(impact)
	return best_result(last_impacts)


## Resolve every ray (pellet) of a shot described by [param shot] (the shape of
## [member WeaponComponent.last_shot]) and return one impact dictionary per ray:
## [code]{result, hit, position, normal, collider, distance, pellet}[/code].
## [code]hit[/code] is false when the ray struck nothing within range. Shared by
## the player controller and [WeaponCombatModule].
static func resolve_shot_rays(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	direction: Vector3,
	exclude: Array[RID],
	shot: Dictionary,
	spread_degrees: float,
	generator: RandomNumberGenerator = null,
	collision_mask: int = 0xFFFFFFFF,
	up_hint: Vector3 = Vector3.UP,
) -> Array[Dictionary]:
	var impacts: Array[Dictionary] = []
	var action := shot.get("action") as CombatAction
	var damage_scale := float(shot.get("damage_scale", 1.0))
	if space_state == null or action == null or not action.validate().is_empty() or not from.is_finite() \
			or not is_finite(damage_scale) or damage_scale < 0.0:
		return impacts
	var offender := str(shot.get("offender", ""))
	var weapon_id := StringName(str(shot.get("weapon_id", "")))
	var directions := shot_directions(direction, shot, spread_degrees, generator, up_hint)
	# Trace the whole volley first: a damage callback that retires a hurtbox
	# must not let a later ray of the same shot pass through its old position.
	var traces: Array[Dictionary] = []
	for dir: Vector3 in directions:
		var end := from + dir * action.hitscan_range
		traces.append({"dir": dir, "hit": HitPipeline.cast_shot_ray(space_state, from, end, exclude, collision_mask, offender)})
	for pellet in traces.size():
		var dir: Vector3 = traces[pellet].dir
		var hit: Dictionary = traces[pellet].hit
		if hit.is_empty():
			impacts.append({"result": HitPipeline.HitResult.MISSED, "hit": false, "pellet": pellet,
				"position": from + dir * action.hitscan_range, "normal": Vector3.ZERO, "collider": null, "distance": action.hitscan_range})
			continue
		var collider: Object = hit.collider
		var distance := from.distance_to(hit.position)
		var result := HitPipeline.HitResult.MISSED
		if is_instance_valid(collider):
			var falloff := WeaponDefinition.falloff_multiplier(distance, float(shot.get("falloff_start", 0.0)),
				float(shot.get("falloff_end", 0.0)), float(shot.get("falloff_min", 1.0)))
			result = HitPipeline.resolve_collision(collider, action, offender, weapon_id, damage_scale * falloff)
		impacts.append({"result": result, "hit": true, "pellet": pellet, "position": hit.position,
			"normal": hit.normal, "collider": collider, "distance": distance})
	return impacts


## Ray directions for one shot. With [code]projectile_offsets[/code] in
## [param shot], one spread roll aims the pattern and each offset (horizontal and
## vertical slope around the aim, oriented by [param up_hint]) is one ray.
## Otherwise each of [code]pellets[/code] rolls its own spread.
static func shot_directions(direction: Vector3, shot: Dictionary, spread_degrees: float,
		generator: RandomNumberGenerator = null, up_hint: Vector3 = Vector3.UP) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var offsets: PackedVector2Array = shot.get("projectile_offsets", PackedVector2Array())
	if offsets.is_empty():
		for i in clampi(int(shot.get("pellets", 1)), 1, HitPipeline.MAX_HITSCAN_PROJECTILES):
			var dir := spread_direction(direction, spread_degrees, generator)
			if dir != Vector3.ZERO:
				out.append(dir)
		return out
	if not HitPipeline.valid_hitscan_pattern(offsets) or not up_hint.is_finite():
		return out
	var forward := spread_direction(direction, spread_degrees, generator)
	if forward == Vector3.ZERO:
		return out
	var right := forward.cross(up_hint.normalized()) if not up_hint.is_zero_approx() else Vector3.ZERO
	if right.length_squared() < 0.0001:
		right = forward.cross(Vector3.UP if absf(forward.y) < 0.99 else Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(forward)
	for offset in offsets:
		var ray := forward + right * offset.x + up * offset.y
		if ray.is_finite() and not ray.is_zero_approx():
			out.append(ray.normalized())
	return out


## Best outcome across a shot's impacts (landed > blocked > parried >
## invincible > missed).
static func best_result(impacts: Array[Dictionary]) -> HitPipeline.HitResult:
	var best := HitPipeline.HitResult.MISSED
	for impact in impacts:
		if _RESULT_RANK[impact.result] > _RESULT_RANK[best]:
			best = impact.result
	return best


const _RESULT_RANK := {
	HitPipeline.HitResult.MISSED: 0,
	HitPipeline.HitResult.INVINCIBLE: 1,
	HitPipeline.HitResult.PARRIED: 2,
	HitPipeline.HitResult.BLOCKED: 3,
	HitPipeline.HitResult.LANDED: 4,
}
