extends SKEntityComponent
## Example body-armor policy; the generic damage pipeline stays genre agnostic.

@export var max_armor:float = 75
var armor:float = 0

func _init() -> void:
	name = "ModernProtection"

func _entity_ready() -> void:
	armor = maxf(0, max_armor)
	parent_entity.get_node("DamageableComponent").damaged.connect(_on_damage)

func _on_damage(packet:DamageInfo) -> void:
	var vitals := parent_entity.get_node("VitalsComponent") as VitalsComponent
	if vitals.is_dead: return
	for kind in packet.damage_effects:
		var damage:float = maxf(0, packet.damage_effects[kind])
		if kind == &"ballistic":
			var absorbed := minf(armor, damage * 0.6)
			armor -= absorbed
			damage -= absorbed
		vitals.change_health(-damage)
	dirty = true

func repair_plate(amount:float) -> bool:
	if not is_finite(amount) or amount <= 0 or armor >= max_armor: return false
	armor = minf(max_armor, armor + amount)
	dirty = true
	return true

func save() -> Dictionary:
	return {"armor": armor}

func load_data(data:Dictionary) -> void:
	var value:float = float(data.get("armor", max_armor))
	armor = clampf(value, 0, max_armor) if is_finite(value) else 0
