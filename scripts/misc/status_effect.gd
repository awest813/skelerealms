class_name StatusEffect
extends Resource


## Base class for all status effects.


## The name of this effect.
@export var name:StringName
## Whether this effect is included in the owning entity's save data.
@export var persistent:bool = true
## The tags this status effect has.
@export var tags:Array[StringName] = []
## Status effects that this status effect will remove when applied to an entity.
## For example, the "wet" effect will negate the "burning" effect.
@export var negates:Array[StringName] = []
## Status effects with these tags will be removed when this status effect is applied.
## For example, the "muddy" and "slimy" effects may have a "dirty" tag. The "wet" effect
## would remove the "dirty" tag.
@export var negates_tags:Array[StringName] = []
## If an entity has an effect on this list, this effect will not be applied.
@export var incompatible:Array[StringName] = []
## If there are any effects with this tag on the entity, this status effect will not be applied.
@export var imcompatible_tags:Array[StringName] = []
## Correctly-spelled alias for [member imcompatible_tags]. The misspelled
## exported field is retained so existing resources keep their data.
var incompatible_tags:Array[StringName]:
	get:
		return imcompatible_tags
	set(value):
		imcompatible_tags = value


## Called every frame as the effect is active.
func on_update(delta:float, target: StatusEffectHost) -> void:
	pass


## Called when the effect first begins.
func on_start_effect(target: StatusEffectHost) -> void:
	pass


## Called when the effect is applied again while already active. The default
## does nothing; [TimedStatusEffect] refreshes its duration.
func on_reapply(target: StatusEffectHost) -> void:
	pass


## Called when the effect ends.
func on_end_effect(target: StatusEffectHost) -> void:
	pass


## Runtime state only; resource definition fields come from the effect registry.
func save_state() -> Dictionary:
	return {}


func load_state(data:Dictionary) -> void:
	pass


## Restore presentation or transient handles after loading saved runtime state.
## Do not reapply stat changes already persisted by the entity's components.
## This is separate from on_start_effect to avoid applying a buff twice on load.
func on_restore_effect(target:StatusEffectHost) -> void:
	pass


## Release game-owned presentation when the host unloads or replaces its state.
## Unlike on_end_effect, this must not reverse changes in persisted components.
func on_discard_effect(target:StatusEffectHost) -> void:
	pass
