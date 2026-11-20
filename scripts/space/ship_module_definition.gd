class_name ShipModuleDefinition
extends Resource
## Optional ship-game data. Independent of humanoid inventory/weapon policy.
@export var id:StringName
@export var slot:StringName
@export var display_name:String
@export var price:int = 0
@export var mass:float = 0
@export var power:float = 0
@export var stats:Dictionary = {}
func validate() -> bool:
	if id == &"" or slot not in [&"engine", &"weapon", &"shield", &"hull"] or price < 0: return false
	if not is_finite(mass) or mass < 0 or not is_finite(power) or power < 0: return false
	var required:Dictionary = {&"engine":["speed","acceleration","boost_speed","fuel_factor"], &"weapon":["damage","energy_cost","shot_interval","range"], &"shield":["max_shield","shield_regen"], &"hull":["max_hull"]}
	if stats.size() != required[slot].size(): return false
	for key in required[slot]:
		if not stats.has(key) or not typeof(stats[key]) in [TYPE_INT,TYPE_FLOAT] or float(stats[key]) <= 0: return false
	for value in stats.values():
		if not typeof(value) in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(value)) or float(value) < 0: return false
	return true
