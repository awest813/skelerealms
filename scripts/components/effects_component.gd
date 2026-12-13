class_name EffectsComponent
extends SKEntityComponent


## This component governs active effects on this entity. 


var host:StatusEffectHost


func _init() -> void:
	name = "EffectsComponent"


func _ready() -> void:
	super._ready()
	host = StatusEffectHost.new()
	add_child(host)
	if parent_entity:
		host.message_broadcast.connect(parent_entity.broadcast_message.bind())


## Pass-through for [method StatusEffectHost.add_effect]. Returns true if active afterwards.
func add_effect(what:StringName) -> bool:
	if not is_instance_valid(host): return false
	var ok := host.add_effect(what)
	dirty = true
	return ok


func remove_effect(e:StringName) -> void:
	if not is_instance_valid(host): return
	host.remove_effect(e)
	dirty = true


func has_effect(e:StringName) -> bool:
	return is_instance_valid(host) and host.has_effect(e)


func has_effect_with_tag(tag:StringName) -> bool:
	return is_instance_valid(host) and host.has_effect_with_tag(tag)


## Remove every effect with [param tag] (e.g. a "cure poison" potion). Returns the count.
func remove_effects_with_tag(tag:StringName) -> int:
	if not is_instance_valid(host): return 0
	dirty = true
	return host.remove_effects_with_tag(tag)


func save() -> Dictionary:
	dirty = false
	return host.save() if is_instance_valid(host) else {}


func load_data(data:Dictionary) -> void:
	if is_instance_valid(host):
		host.load_data(data)
	dirty = false
