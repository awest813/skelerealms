extends SKEntityComponent
## Example policy: delivered combat damage changes actor health.

func _init() -> void:
	name = "WastelandDamage"

func _entity_ready() -> void:
	parent_entity.get_node("DamageableComponent").damaged.connect(_on_damage)

func _on_damage(packet:DamageInfo) -> void:
	var vitals := parent_entity.get_node("VitalsComponent") as VitalsComponent
	if vitals.is_dead: return
	for amount:float in packet.damage_effects.values():
		vitals.change_health(-amount)
