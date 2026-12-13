class_name CombatProjectile
extends Node3D
## Continuous swept-ray projectile delivery for arrows, bolts and magic.
## The game owns its mesh/particles and spawn timing. In-flight projectiles are
## transient; clear them when changing worlds or restoring a save.

signal impacted(result:HitPipeline.HitResult, position:Vector3)
signal expired
@export var speed:float = 40.0
@export var gravity:float = 0.0
@export var lifetime:float = 5.0
@export_flags_3d_physics var collision_mask:int = 0xFFFFFFFF
var action:CombatAction
var offender:String = ""
var source_weapon:StringName = &""
## Damage multiplier applied on impact (e.g. the firing weapon's condition).
var damage_scale:float = 1.0
var exclusions:Array[RID] = []
var velocity:Vector3
var _remaining:float = 0.0
var _distance:float = 0.0
var _launched:bool = false

func launch(definition:CombatAction, shooter:String, direction:Vector3,
	ignore:Array[RID] = [], weapon:StringName = &"", scale:float = 1.0) -> bool:
	if not is_finite(scale) or scale < 0: return false
	if _launched or definition == null or not definition.validate().is_empty() or not direction.is_finite() or direction.is_zero_approx(): return false
	if not is_finite(speed) or speed <= 0 or not is_finite(lifetime) or lifetime <= 0 or not is_finite(gravity): return false
	action = definition.duplicate(true)
	offender = shooter
	source_weapon = weapon
	damage_scale = scale
	exclusions.assign(ignore)
	velocity = direction.normalized() * speed
	_remaining = lifetime
	_launched = true
	return true

func _physics_process(delta:float) -> void:
	if not _launched: return
	var elapsed := minf(maxf(delta, 0.0), _remaining)
	var step := velocity * elapsed + Vector3.DOWN * gravity * elapsed * elapsed * 0.5
	velocity += Vector3.DOWN * gravity * elapsed
	var available := maxf(action.hitscan_range - _distance, 0.0)
	if step.length() > available: step = step.normalized() * available
	var from := global_position
	var destination := from + step
	if not step.is_zero_approx():
		# Triggers, perception volumes and the shooter's own hurtboxes do not
		# stop the projectile (same rules as hitscan).
		var collision := HitPipeline.cast_shot_ray(get_world_3d().direct_space_state, from, destination, exclusions, collision_mask, offender)
		if not collision.is_empty():
			_launched = false
			global_position = collision.position
			var result := HitPipeline.resolve_collision(collision.collider, action, offender, source_weapon, damage_scale)
			impacted.emit(result, global_position)
			queue_free()
			return
	global_position = destination
	_distance += step.length()
	_remaining = maxf(_remaining - elapsed, 0.0)
	if _remaining <= 0 or _distance >= action.hitscan_range:
		_launched = false
		expired.emit()
		queue_free()
