extends SKEntityComponent

func _entity_ready() -> void:
	var damageable := parent_entity.get_node("DamageableComponent") as DamageableComponent
	damageable.damaged.connect(_receive_damage)

func _receive_damage(packet:DamageInfo) -> void:
	var vitals := parent_entity.get_node("VitalsComponent") as VitalsComponent
	vitals.change_health(-packet.damage_effects.get(&"pulse", 0.0))
