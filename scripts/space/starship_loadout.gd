class_name StarshipLoadout
extends RefCounted
## Bounded fitting budget and derived stats; callers own purchase transactions.
const POWER_CAPACITY:float = 14
const STARTER := {"engine":"cruise_drive", "weapon":"pulse_turret", "shield":"screen_mk1", "hull":"light_frame"}
var catalog:Dictionary = {}
var fitted:Dictionary = STARTER.duplicate()
var error:String = ""
func _init() -> void:
	_module(&"cruise_drive", &"engine", "Cruise drive", 0, 2, 3, {"speed":80.0,"acceleration":18.0,"boost_speed":130.0,"fuel_factor":1.0})
	_module(&"interceptor_drive", &"engine", "Interceptor drive", 180, 3, 6, {"speed":120.0,"acceleration":26.0,"boost_speed":190.0,"fuel_factor":1.2})
	_module(&"efficient_drive", &"engine", "Survey drive", 150, 2, 2, {"speed":70.0,"acceleration":14.0,"boost_speed":100.0,"fuel_factor":0.75})
	_module(&"pulse_turret", &"weapon", "Pulse cannon", 0, 2, 3, {"damage":16.0,"energy_cost":8.0,"shot_interval":0.25,"range":700.0})
	_module(&"heavy_lance", &"weapon", "Heavy lance", 220, 4, 6, {"damage":32.0,"energy_cost":18.0,"shot_interval":0.6,"range":1000.0})
	_module(&"screen_mk1", &"shield", "Shield screen", 0, 2, 3, {"max_shield":60.0,"shield_regen":12.0})
	_module(&"barrier_mk2", &"shield", "Barrier array", 200, 4, 6, {"max_shield":110.0,"shield_regen":16.0})
	_module(&"light_frame", &"hull", "Light frame", 0, 0, 0, {"max_hull":120.0})
	_module(&"reinforced_frame", &"hull", "Reinforced frame", 160, 5, 0, {"max_hull":200.0})
func _module(id:StringName, slot:StringName, title:String, price:int, mass:float, power:float, stats:Dictionary) -> void:
	var module := ShipModuleDefinition.new()
	module.id=id;module.slot=slot;module.display_name=title;module.price=price;module.mass=mass;module.power=power;module.stats=stats
	catalog[str(id)] = module
func valid_configuration(candidate:Dictionary, owned:Array = []) -> bool:
	error = ""
	if candidate.size() != STARTER.size(): error="Four slots are required.";return false
	var power:float = 0
	for slot in STARTER:
		var id:String = str(candidate.get(slot, ""))
		var module:ShipModuleDefinition = catalog.get(id)
		if module == null or not module.validate() or str(module.slot) != slot: error="Invalid module/slot.";return false
		if not owned.is_empty() and not owned.has(id): error="Module is not owned.";return false
		power += module.power
	if power > POWER_CAPACITY: error="Power budget exceeded (14 maximum).";return false
	return true
func apply(candidate:Dictionary, owned:Array = []) -> bool:
	if not valid_configuration(candidate, owned): return false
	fitted = candidate.duplicate(true)
	return true
func derive() -> Dictionary:
	var result:Dictionary = {"mass":10.0,"power":0.0,"max_energy":100.0,"energy_regen":15.0,"max_fuel":120.0}
	for id in fitted.values():
		var module:ShipModuleDefinition = catalog[str(id)]
		result.mass += module.mass
		result.power += module.power
		result.merge(module.stats, true)
	var handling:float = clampf(16.0 / result.mass, 0.5, 1.25)
	for key in ["speed","acceleration","boost_speed"]: result[key] *= handling
	return result
