class_name StarshipComponent
extends SKEntityComponent
## Ship pools and firing clocks, delivered through generic DamageableComponent.
signal hit_received
signal destroyed
var loadout := StarshipLoadout.new()
var stats:Dictionary
var hull:float
var shield:float
var energy:float = 100
var fuel:float = 100
var missiles:int = 6
var velocity:Vector3 = Vector3.ZERO
var attitude:Vector3 = Vector3.ZERO
var shield_delay:float = 0
var shot_cooldown:float = 0
var missile_cooldown:float = 0
@export var hull_scale:float = 1
@export var shield_scale:float = 1
@export var damage_scale:float = 1
var dead:bool:
	get: return hull <= 0
func _init() -> void: name="StarshipComponent";_derive();hull=stats.max_hull;shield=stats.max_shield
func _entity_ready() -> void:
	_derive();hull=stats.max_hull;shield=stats.max_shield
	parent_entity.get_node("DamageableComponent").damaged.connect(_on_damage)
func _derive() -> void:
	stats = loadout.derive()
	stats.max_hull *= hull_scale
	stats.max_shield *= shield_scale
func refit(candidate:Dictionary, owned:Array = []) -> bool:
	if dead or not loadout.apply(candidate, owned): return false
	_derive()
	hull=minf(hull,stats.max_hull);shield=minf(shield,stats.max_shield);energy=minf(energy,stats.max_energy);fuel=minf(fuel,stats.max_fuel)
	dirty=true
	return true
func reconcile_ownership(owned:Array) -> void:
	if loadout.valid_configuration(loadout.fitted,owned):return
	loadout.apply(StarshipLoadout.STARTER,owned);_derive()
	hull=minf(hull,stats.max_hull);shield=minf(shield,stats.max_shield);energy=minf(energy,stats.max_energy);fuel=minf(fuel,stats.max_fuel)
func step(delta:float) -> void:
	if dead or not is_finite(delta) or delta <= 0: return
	var available:float=maxf(0,delta-shield_delay)
	shield_delay=maxf(0,shield_delay-delta)
	shield=minf(stats.max_shield,shield+available*stats.shield_regen)
	energy=minf(stats.max_energy,energy+stats.energy_regen*delta)
	shot_cooldown=maxf(0,shot_cooldown-delta)
	missile_cooldown=maxf(0,missile_cooldown-delta)
	dirty=true
func spend_energy(amount:float) -> bool:
	if dead or not is_finite(amount) or amount <= 0 or energy < amount: return false
	energy-=amount;dirty=true
	return true
func try_fire() -> bool:
	if shot_cooldown > 0 or not spend_energy(stats.energy_cost): return false
	shot_cooldown=stats.shot_interval
	return true
func try_missile() -> bool:
	if dead or missiles <= 0 or missile_cooldown > 0: return false
	missiles-=1;missile_cooldown=2;dirty=true
	return true
func _on_damage(packet:DamageInfo) -> void:
	var amount:float=0
	for value:float in packet.damage_effects.values():
		if is_finite(value): amount+=maxf(0,value)
	apply_damage(amount)
func apply_damage(amount:float) -> void:
	if dead or not is_finite(amount) or amount <= 0: return
	var absorbed:float=minf(shield,amount)
	shield-=absorbed;hull=maxf(0,hull-(amount-absorbed));shield_delay=4;dirty=true
	hit_received.emit()
	if dead: velocity=Vector3.ZERO;destroyed.emit()
func save() -> Dictionary:
	return {"fitted":loadout.fitted.duplicate(),"hull":hull,"shield":shield,"energy":energy,"fuel":fuel,"missiles":missiles,
		"velocity":[velocity.x,velocity.y,velocity.z],"attitude":[attitude.x,attitude.y,attitude.z],"shield_delay":shield_delay,"shot_cooldown":shot_cooldown,"missile_cooldown":missile_cooldown}
func _number(value:Variant, maximum:float, fallback:float=0) -> float:
	if not typeof(value) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(value)): return fallback
	return clampf(float(value),0,maximum)
func _vector(value:Variant, maximum:float=250) -> Vector3:
	if not value is Array or value.size()!=3: return Vector3.ZERO
	for entry in value:
		if not typeof(entry) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(entry)): return Vector3.ZERO
	# Godot's Vector3 uses 32-bit elements even when JSON numbers are doubles.
	# Clamp before conversion so a finite saved double cannot overflow to INF.
	return Vector3(clampf(float(value[0]),-maximum,maximum),clampf(float(value[1]),-maximum,maximum),clampf(float(value[2]),-maximum,maximum))
func load_data(data:Dictionary) -> void:
	var fitted:Variant=data.get("fitted",StarshipLoadout.STARTER)
	if not fitted is Dictionary or not loadout.apply(fitted): loadout.apply(StarshipLoadout.STARTER)
	_derive()
	hull=_number(data.get("hull",stats.max_hull),stats.max_hull)
	shield=_number(data.get("shield",stats.max_shield),stats.max_shield)
	energy=_number(data.get("energy",100),100);fuel=_number(data.get("fuel",100),stats.max_fuel)
	missiles=int(_number(data.get("missiles",6),6))
	velocity=_vector(data.get("velocity",[])).limit_length(250)
	attitude=_vector(data.get("attitude",[]),TAU)
	shield_delay=_number(data.get("shield_delay",0),4)
	shot_cooldown=_number(data.get("shot_cooldown",0),2)
	missile_cooldown=_number(data.get("missile_cooldown",0),2)
	if dead: velocity=Vector3.ZERO
