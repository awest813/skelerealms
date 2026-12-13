class_name EffectSpell
extends Spell
## Casts registered status effects on the caster or the first body in reach.

enum Delivery { SELF, AIMED }

@export var delivery:Delivery = Delivery.SELF
@export_range(0.01, 1000.0, 0.01, "or_greater") var reach:float = 20.0
@export_range(0.0, 1000.0, 0.1, "or_greater") var will_cost:float = 0.0

func on_spell_cast() -> void:
	if delivery == Delivery.AIMED and (not is_finite(reach) or reach <= 0.0):
		return
	if not is_instance_valid(_caster) or spell_effects.is_empty() or not _pay_cost():
		return
	if delivery == Delivery.SELF:
		_apply_to_actor(_caster.entity)
		return
	var hand := _caster
	var hit := await _raycast(hand.global_position, -hand.global_basis.z, reach, true)
	if not is_instance_valid(hand) or _caster != hand:
		return
	var collider := hit.get("collider") as Node
	if not is_instance_valid(collider):
		return
	var actor := SkeleRealmsGlobal.get_entity_in_tree(collider)
	if not _apply_to_actor(actor):
		_apply_effects(SkeleRealmsGlobal.get_spell_target_component(collider))


func _pay_cost() -> bool:
	if not is_finite(will_cost) or will_cost < 0.0:
		return false
	if is_zero_approx(will_cost):
		return true
	var actor := _caster.entity
	var vitals := actor.get_node_or_null(^"VitalsComponent") as VitalsComponent if is_instance_valid(actor) else null
	if not vitals or float(vitals.vitals.get("will", 0.0)) < will_cost:
		return false
	vitals.cast_spell(will_cost)
	return true


func _apply_to_actor(actor:SKEntity) -> bool:
	if not is_instance_valid(actor):
		return false
	var effects := actor.get_node_or_null(^"EffectsComponent") as EffectsComponent
	if not effects or not is_instance_valid(effects.host):
		return false
	_apply_effects(effects)
	return true


func _apply_effects(target:Node) -> void:
	if not is_instance_valid(target):
		return
	for effect in spell_effects:
		if is_instance_valid(target) and not effect.is_empty():
			_apply_spell_effect_to(target, effect)
