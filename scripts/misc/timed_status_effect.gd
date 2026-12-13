class_name TimedStatusEffect
extends StatusEffect
## Reusable duration and persistence for buffs, curses and periodic effects.
## Override on_effect_tick for game policy; call super when overriding lifecycle.

@export_range(0.01, 86400.0) var duration:float = 5.0
## What re-applying an active effect does: 0 = ignore, 1 = reset to the full
## duration (default), 2 = add another full duration up to [member max_duration].
@export_enum("Ignore", "Refresh", "Extend") var reapply_mode:int = 1
## Cap for the Extend reapply mode; 0 or less means [member duration].
@export var max_duration:float = 0.0
var remaining:float = 0.0

func on_start_effect(target:StatusEffectHost) -> void:
	remaining = duration if is_finite(duration) else 0.0
	if remaining <= 0.0:
		target.remove_effect(_registered_id(target))

func on_reapply(target:StatusEffectHost) -> void:
	if not is_finite(duration) or duration <= 0.0: return
	match reapply_mode:
		1: remaining = maxf(remaining, duration)
		2:
			var cap := max_duration if is_finite(max_duration) and max_duration > 0.0 else duration
			remaining = minf(remaining + duration, maxf(cap, duration))

func on_update(delta:float, target:StatusEffectHost) -> void:
	var elapsed := minf(maxf(delta, 0.0), maxf(remaining, 0.0))
	remaining = maxf(remaining - elapsed, 0.0)
	if elapsed > 0.0:
		on_effect_tick(elapsed, target)
	if remaining <= 0.0:
		target.remove_effect(_registered_id(target))

func on_effect_tick(delta:float, target:StatusEffectHost) -> void:
	pass

func save_state() -> Dictionary:
	return {"remaining": remaining}

func load_state(data:Dictionary) -> void:
	var value:Variant = data.get("remaining", 0.0)
	remaining = maxf(float(value), 0.0) if (value is float or value is int) and is_finite(float(value)) else 0.0

func _registered_id(target:StatusEffectHost) -> StringName:
	for id:StringName in target.effects:
		if target.effects[id] == self: return id
	return &""
