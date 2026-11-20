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
	host.message_broadcast.connect(parent_entity.broadcast_message.bind())


## Pass-through for [method StatusEffectHost.add_effect].
func add_effect(what:StringName) -> void:
	host.add_effect(what)


func remove_effect(e:StringName) -> void:
	host.remove_effect(e)


func save() -> Dictionary:
	dirty = false
	return host.save() if is_instance_valid(host) else {}


func load_data(data:Dictionary) -> void:
	if is_instance_valid(host):
		host.load_data(data)
	dirty = false
