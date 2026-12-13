extends AIModule
## Example implementation of a damage processing AI Module.


@export_category("Physical")
@export var sharp_modifier:float = 1.0
@export var piercing_modifier:float = 1.0
@export var blunt_modifier:float = 1.0
@export var poison_modifier:float = 1.0
@export_category("Magic")
@export var magic_modifier:float = 1.0
@export var light_modifier:float = 1.0
@export var frost_modifier:float = 1.0
@export var flame_modifier:float = 1.0
@export var plant_modifier:float = 1.0
@export_category("Attribute")
@export var stamina_modifier:float = 1.0
@export var will_modifier:float = 1.0

var spell_component:SpellTargetComponent
var vitals_component:VitalsComponent

signal damage_received


func initialize() -> void:
	var damageable := _npc.parent_entity.get_node_or_null("DamageableComponent") as DamageableComponent
	if damageable and not damageable.damaged.is_connected(process_damage):
		damageable.damaged.connect(process_damage)
	spell_component = _npc.parent_entity.get_node_or_null("SpellTargetComponent") as SpellTargetComponent
	vitals_component = _npc.parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent


func process_damage(info:DamageInfo) -> void:
	if vitals_component == null:
		return
	# Damage effects
	var accumulated_damage: float = 0.0
	for effect in info.damage_effects:
		var effect_amount = info.damage_effects[effect]
		# if you have many more than these, some sort of dictionary may be in order.
		match effect:
			# Physical
			&"sharp":
				accumulated_damage += effect_amount * sharp_modifier
			&"piercing":
				accumulated_damage += effect_amount * piercing_modifier
			&"blunt":
				accumulated_damage += effect_amount * blunt_modifier
			&"poison":
				accumulated_damage += effect_amount * poison_modifier
			# Magic
			&"light":
				accumulated_damage += effect_amount * light_modifier * magic_modifier
			&"frost":
				accumulated_damage += effect_amount * frost_modifier * magic_modifier
			&"flame":
				accumulated_damage += effect_amount * flame_modifier * magic_modifier
			&"plant":
				accumulated_damage += effect_amount * plant_modifier * magic_modifier
			# Attribute
			&"moxie":
				vitals_component.change_moxie(-effect_amount * stamina_modifier)
			&"will":
				vitals_component.change_will(-effect_amount * will_modifier)
			_:
				# Unknown/genre-specific damage types (ballistic, laser, energy...)
				# use full damage rather than being silently ignored.
				accumulated_damage += effect_amount
		
		_npc.damaged_with_effect.emit(effect)
	
	# Track whether this entity was alive before applying health damage
	var was_alive := not vitals_component.is_dead

	# Apply damage through the proper API so signals, clamping, and dirty-tracking fire.
	vitals_component.change_health(-accumulated_damage)
	
	# Broadcast assault or murder crime when another entity deals health damage
	if accumulated_damage > 0 and not info.offender.is_empty() and was_alive:
		var victim_name: String = _npc.parent_entity.name
		var crime_type: StringName = &"murder" if vitals_component.is_dead else &"assault"
		CrimeMaster.crime_committed.emit(
			Crime.new(crime_type, info.offender, victim_name),
			_npc.parent_entity.position
		)
	
	# Add magic effects
	if spell_component:
		for eff in info.spell_effects:
			spell_component.add_effect(eff)
	
	# Send damaging signal if we are hit by an entity
	# Could also add behavior somewhere to avoid areas that cause damage. Looking at you, Lydia Skyrim.
	if not info.offender == "":
		_npc.hit_by.emit(info.offender)
		# Runs after this NPC's own reaction, so companions see whether it fights back.
		var companions = CompanionSystem
		if companions and CovenSystem.is_player(info.offender):
			companions.on_player_attacked(_npc.parent_entity.name)
	
	damage_received.emit()


func get_type() -> String:
	return "DefaultDamageModule"
