extends SKEntityComponent
## Encounter-local shield policy; suit asphyxiation bypasses combat shields.
@export var max_shield:float = 100
var shield:float = 0
var recharge_delay:float = 0
func _init() -> void: name = "StarwardShield"
func _entity_ready() -> void:
	shield = maxf(0, max_shield)
	parent_entity.get_node("DamageableComponent").damaged.connect(_on_damage)
func _on_damage(packet:DamageInfo) -> void:
	var vitals := parent_entity.get_node("VitalsComponent") as VitalsComponent
	if vitals.is_dead: return
	for kind in packet.damage_effects:
		var damage:float = maxf(0, packet.damage_effects[kind])
		var factor:float = 2.0 if kind == &"ion" else 1.0
		var absorbed:float = minf(shield, damage * factor)
		shield -= absorbed
		vitals.change_health(-(damage - absorbed / factor))
		recharge_delay = 4
	dirty = true
func step(delta:float) -> void:
	if not is_finite(delta) or delta <= 0 or parent_entity.get_node("VitalsComponent").is_dead: return
	var available:float = maxf(0, delta - recharge_delay)
	recharge_delay = maxf(0, recharge_delay - delta)
	shield = minf(max_shield, shield + available * 12)
	dirty = true
func save() -> Dictionary: return {"shield":shield, "delay":recharge_delay}
func load_data(data:Dictionary) -> void:
	var charge:float = float(data.get("shield", max_shield))
	var delay:float = float(data.get("delay", 0))
	shield = clampf(charge, 0, max_shield) if is_finite(charge) else 0
	recharge_delay = clampf(delay, 0, 4) if is_finite(delay) else 4
