@tool
extends DialogueContext
## Stores conversation effects in the current editor preview.

var values:Dictionary = {}
var effects:PackedStringArray = []
var persuasion_mode := 0


func value(kind:String, id:String) -> Variant:
	var category:Dictionary = values.get(kind, {})
	match kind:
		"Flag", "Recruited":
			return category.get(id, false)
		"Quest":
			return category.get(id, "inactive")
		_:
			return category.get(id, 0)


func set_value(kind:String, id:String, new_value:Variant) -> void:
	var category:Dictionary = values.get_or_add(kind, {})
	category[id] = new_value


func get_flag(flag:String) -> bool:
	return value("Flag", flag)


func set_flag(flag:String, enabled:bool) -> void:
	set_value("Flag", flag, enabled)
	effects.append("Flag %s = %s" % [flag, enabled])


func get_faction_reputation(faction_id:StringName) -> int:
	return value("Reputation", String(faction_id))


func adjust_faction_reputation(faction_id:StringName, amount:int) -> void:
	var reputation := get_faction_reputation(faction_id) + amount
	set_value("Reputation", String(faction_id), reputation)
	effects.append("Reputation %s = %d" % [faction_id, reputation])


func get_quest_status(quest_id:StringName) -> String:
	return value("Quest", String(quest_id))


func activate_quest(quest_id:StringName) -> void:
	if get_quest_status(quest_id) == "inactive":
		set_value("Quest", String(quest_id), "active")
		effects.append("Activated quest %s" % quest_id)


func get_inventory_count(item_id:StringName) -> int:
	return value("Inventory", String(item_id))


func give_item(item_id:StringName, quantity:int) -> void:
	set_value("Inventory", String(item_id), get_inventory_count(item_id) + quantity)
	effects.append("Gave %d × %s" % [quantity, item_id])


func consume_item(item_id:StringName, quantity:int) -> bool:
	var available := get_inventory_count(item_id)
	if quantity < 0 or available < quantity:
		effects.append("Could not consume %d × %s" % [quantity, item_id])
		return false
	set_value("Inventory", String(item_id), available - quantity)
	effects.append("Consumed %d × %s" % [quantity, item_id])
	return true


func get_skill_level(skill_id:StringName) -> int:
	return value("Skill", String(skill_id))


func get_disposition(speaker:String) -> int:
	return value("Disposition", speaker)


func resolve_persuasion(chance:float, rng:RandomNumberGenerator) -> bool:
	if persuasion_mode != 0:
		return persuasion_mode == 1
	return super.resolve_persuasion(chance, rng)


func emit_event(event_id:StringName, _payload:Dictionary = {}) -> void:
	effects.append("Emitted event %s" % event_id)


func is_companion_recruited(companion_id:StringName) -> bool:
	return value("Recruited", String(companion_id))


func get_companion_affinity(companion_id:StringName) -> int:
	return value("Affinity", String(companion_id))


func recruit_companion(companion_id:StringName) -> bool:
	set_value("Recruited", String(companion_id), true)
	effects.append("Recruited %s" % companion_id)
	return true


func dismiss_companion(companion_id:StringName) -> bool:
	set_value("Recruited", String(companion_id), false)
	effects.append("Dismissed %s" % companion_id)
	return true
