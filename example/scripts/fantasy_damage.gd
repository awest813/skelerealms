extends SKEntityComponent
## Example game policy: translate delivered damage into vitals changes.

func _init() -> void:
	name = "FantasyDamage"

func _entity_ready() -> void:
	parent_entity.get_node("DamageableComponent").damaged.connect(_on_damage)

func _on_damage(packet:DamageInfo) -> void:
	var vitals := parent_entity.get_node("VitalsComponent") as VitalsComponent
	if vitals.is_dead:
		return
	for kind in packet.damage_effects:
		match kind:
			&"will": vitals.change_will(-packet.damage_effects[kind])
			&"moxie": vitals.change_moxie(-packet.damage_effects[kind])
			_: vitals.change_health(-packet.damage_effects[kind])
