class_name PlayerComponent
extends SKEntityComponent
## Player component.


var _connected_puppet: Node3D
var _travel_loader: WorldLoader
var _arrival_world: String
var _arrival_position: Vector3
var _arrival_rotation: Variant = null

## Emitted when the player arrives somewhere through [method teleport]:
## after the destination world loaded, or at once within the same world.
signal arrived(world: String, position: Vector3)

## Per-damage-type resistance modifiers. Keys are StringName damage types,
## values are multipliers (1.0 = full damage, 0.5 = half damage, 0.0 = immune).
## Any damage type not listed here uses a multiplier of 1.0.
@export var damage_modifiers:Dictionary[StringName, float] = {}


func _init() -> void:
	name = "PlayerComponent"


func _ready() -> void:
	super._ready()
	var teleport_component := parent_entity.get_node_or_null("TeleportComponent") as TeleportComponent
	if teleport_component and not teleport_component.teleporting.is_connected(teleport):
		teleport_component.teleporting.connect(teleport)
	var damageable := parent_entity.get_node_or_null("DamageableComponent") as DamageableComponent
	if damageable and not damageable.damaged.is_connected(on_damage):
		damageable.damaged.connect(on_damage)


func on_damage(info:DamageInfo) -> void:
	var vitals:VitalsComponent = parent_entity.get_component("VitalsComponent") as VitalsComponent
	if not vitals:
		return
	
	var accumulated_damage:float = 0.0
	for effect_name in info.damage_effects:
		var effect_amount:float = info.damage_effects[effect_name]
		var modifier:float = damage_modifiers.get(effect_name, 1.0)
		match effect_name:
			&"moxie":
				vitals.change_moxie(-effect_amount * modifier)
			&"will":
				vitals.change_will(-effect_amount * modifier)
			_:
				accumulated_damage += effect_amount * modifier
	
	if not is_zero_approx(accumulated_damage):
		vitals.change_health(-accumulated_damage)
	
	# Apply spell effects
	var spell_target:SpellTargetComponent = parent_entity.get_component("SpellTargetComponent") as SpellTargetComponent
	if spell_target:
		for eff in info.spell_effects:
			spell_target.add_effect(eff)


## Set the entity's position.
func set_entity_position(pos:Vector3) -> void:
	parent_entity.position = pos


func set_entity_rotation(q:Quaternion) -> void:
	parent_entity.rotation = q


func _process(_delta: float) -> void:
	if GameInfo.is_loading:
		return
	parent_entity.world = str(GameInfo.world)
	var spawner := parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	var puppet: Node3D = spawner.puppet as Node3D if spawner else null
	if not is_instance_valid(puppet):
		if GameInfo.world_origin == _connected_puppet:
			GameInfo.world_origin = null
		return
	if puppet != _connected_puppet:
		_connected_puppet = puppet
		if puppet.has_signal("update_position") and not puppet.is_connected("update_position", set_entity_position):
			puppet.connect("update_position", set_entity_position)
	GameInfo.world_origin = puppet
	parent_entity.rotation = puppet.quaternion


## Change world first; apply arrival only after a successful commit.
## Travel within the current world is immediate; it never reloads the world.
func teleport(world: String, pos: Vector3) -> void:
	if GameInfo.is_loading:
		return
	var tc := parent_entity.get_node_or_null("TeleportComponent") as TeleportComponent
	_arrival_rotation = tc.arrival_rotation if tc else null
	_arrival_world = world
	_arrival_position = pos
	var loader := get_tree().root.find_child("WorldLoader", true, false) as WorldLoader
	if loader and loader.is_world_active(world):
		_finish_teleport()
		return
	if not loader:
		push_error("PlayerComponent: no WorldLoader in the game tree.")
		return
	_travel_loader = loader
	loader.world_loading_ready.connect(_finish_teleport)
	loader.world_loading_failed.connect(_cancel_teleport)
	if not loader.load_world(world):
		_disconnect_travel()

func _finish_teleport() -> void:
	parent_entity.world = _arrival_world
	parent_entity.position = _arrival_position
	if _arrival_rotation != null:
		parent_entity.rotation = _arrival_rotation
	var spawner := parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	if spawner:
		spawner.set_puppet_position(_arrival_position)
		if _arrival_rotation != null:
			spawner.set_puppet_rotation(_arrival_rotation)
	_disconnect_travel()
	arrived.emit(_arrival_world, _arrival_position)

func _cancel_teleport(_message: String) -> void:
	_disconnect_travel()

func _disconnect_travel() -> void:
	if is_instance_valid(_travel_loader):
		if _travel_loader.world_loading_ready.is_connected(_finish_teleport):
			_travel_loader.world_loading_ready.disconnect(_finish_teleport)
		if _travel_loader.world_loading_failed.is_connected(_cancel_teleport):
			_travel_loader.world_loading_failed.disconnect(_cancel_teleport)
	_travel_loader = null
