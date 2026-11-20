class_name TimedStatusEffect
extends StatusEffect
## Reusable duration and persistence for buffs, curses and periodic effects.
## Override on_effect_tick for game policy; call super when overriding lifecycle.

@export_range(0.01, 86400.0) var duration:float = 5.0
var remaining:float = 0.0

func on_start_effect(target:StatusEffectHost) -> void:
	remaining = duration if is_finite(duration) else 0.0
	if remaining <= 0.0:
		target.remove_effect(_registered_id(target))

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
