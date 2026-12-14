class_name SKSettlement
extends Node3D
## Saved building at authored Marker3D sockets, with optional shared storage
## and a home marker for companions. Name each settlement uniquely in the host.

@export var world_id:StringName
@export var sockets:Node3D
@export var home:Marker3D
@export var storage:InventoryComponent
@export var blueprints:Array[SKSettlementBlueprint] = []
signal buildings_changed

var _built:Dictionary[StringName, StringName] = {}
var _instances:Dictionary[StringName, Node3D] = {}
var _committing := false


func _ready() -> void:
	add_to_group("savegame_other")


func building_at(socket_id:StringName) -> StringName:
	return _built.get(socket_id, &"")


func build(socket_id:StringName, blueprint_id:StringName, payer:InventoryComponent = null) -> bool:
	if _committing or _built.has(socket_id):
		return false
	var blueprint := _find_blueprint(blueprint_id)
	var socket := _find_socket(socket_id)
	var instance := _instantiate(blueprint, socket)
	if not instance:
		return false
	_committing = true
	if blueprint.cost > 0 and (not is_instance_valid(payer) or not payer.remove_money(blueprint.cost, blueprint.currency)):
		_committing = false
		instance.free()
		return false
	_place(socket, blueprint, instance)
	_committing = false
	buildings_changed.emit()
	return true


## Dismantling frees the socket. Games can award salvage separately.
func dismantle(socket_id:StringName) -> bool:
	if _committing or not _built.erase(socket_id):
		return false
	var instance := _instances.get(socket_id) as Node3D
	_instances.erase(socket_id)
	if is_instance_valid(instance):
		instance.get_parent().remove_child(instance)
		instance.queue_free()
	buildings_changed.emit()
	return true


func transfer_storage(owner:InventoryComponent, item_id:StringName, deposit:bool) -> bool:
	if not is_instance_valid(owner) or not is_instance_valid(storage):
		return false
	return owner.transfer_item_to(storage, String(item_id)) if deposit else storage.transfer_item_to(owner, String(item_id))


func assign_companion_home(ref_id:StringName) -> bool:
	return is_instance_valid(home) and CompanionSystem.set_home(ref_id, world_id, home.global_position)


func _find_blueprint(blueprint_id:StringName) -> SKSettlementBlueprint:
	if not blueprint_id.is_empty():
		for blueprint in blueprints:
			if blueprint and blueprint.id == blueprint_id:
				return blueprint
	return null


func _find_socket(socket_id:StringName) -> Marker3D:
	if not is_instance_valid(sockets):
		return null
	for socket in sockets.get_children():
		if socket.name == socket_id:
			return socket as Marker3D
	return null


func _instantiate(blueprint:SKSettlementBlueprint, socket:Marker3D) -> Node3D:
	if not socket or not blueprint or not blueprint.scene or not blueprint.scene.can_instantiate():
		return null
	if blueprint.cost < 0 or (blueprint.cost > 0 and blueprint.currency.is_empty()):
		return null
	if not blueprint.allowed_sockets.is_empty() and not blueprint.allowed_sockets.has(socket.name):
		return null
	var instance := blueprint.scene.instantiate()
	if instance is Node3D:
		return instance
	instance.free()
	return null


func _place(socket:Marker3D, blueprint:SKSettlementBlueprint, instance:Node3D) -> void:
	_built[socket.name] = blueprint.id
	_instances[socket.name] = instance
	socket.add_child(instance)


func save() -> Dictionary:
	var buildings := {}
	for socket_id in _built:
		buildings[String(socket_id)] = String(_built[socket_id])
	return {"buildings": buildings}


func load_data(data:Dictionary) -> void:
	if _committing:
		return
	_committing = true
	for instance in _instances.values():
		if is_instance_valid(instance):
			instance.get_parent().remove_child(instance)
			instance.queue_free()
	_instances.clear()
	_built.clear()
	var buildings:Variant = data.get("buildings", {})
	if buildings is Dictionary:
		for socket_id in buildings:
			var socket := _find_socket(StringName(str(socket_id)))
			var blueprint := _find_blueprint(StringName(str(buildings[socket_id])))
			var instance := _instantiate(blueprint, socket)
			if instance:
				_place(socket, blueprint, instance)
	_committing = false
	buildings_changed.emit()


func reset_data() -> void:
	load_data({})
