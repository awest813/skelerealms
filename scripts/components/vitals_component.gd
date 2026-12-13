class_name VitalsComponent
extends SKEntityComponent
## Component keeping check of the main 3 attributes of an entity - health, stamina, and magica.
## Works for both player and NPC entities. Player-specific features (Dishonored-style will
## recharge, spell casting) are gated behind [member is_player].

## Called when this entity's health reaches 0. See [member health].
signal dies
## Called when the stamina value reaches 0. See [member moxie].
signal exhausted
## Called when the magica value reaches 0. See [member will].
signal drained
signal hurt
signal vitals_updated(data:Dictionary)


## Whether this entity is the player. Gates player-specific mechanics like
## Dishonored-style will recharge.
@export var is_player:bool = false
## If true (and [member is_player] is also true), will recharges to the
## pre-cast value after a delay instead of continuously regenerating.
@export var dishonored_mode:bool = false
## Rate at which stamina (moxie) regenerates per second. Set to 0 to disable.
@export var moxie_recharge_rate:float = 2.0
## Rate at which magica (will) regenerates per second. Set to 0 to disable.
@export var will_recharge_rate:float = 1.0
## Seconds after spending stamina before it starts to regenerate.
@export var moxie_regen_delay:float = 0.75
## Seconds after spending will before it starts to regenerate (outside
## Dishonored mode).
@export var will_regen_delay:float = 0.0
## Once exhausted, stamina must climb back to this fraction of its maximum
## before [member is_winded] clears. Stops sprint/attack stutter at 0.
@export_range(0.0, 1.0) var exhaustion_recovery:float = 0.25
## Health, stamina, magica, and max of values.
var vitals:Dictionary[String, float] = {
	"health": 100.0,
	"moxie": 100.0,
	"will": 100.0,
	"max_health": 100.0,
	"max_moxie": 100.0,
	"max_will": 100.0,
	"return_to_will": 0.0,
}:
	get:
		return vitals
	set(val):
		vitals = val
		dirty = true
		vitals_updated.emit(vitals)
var moxie_just_changed:bool
var will_just_changed:bool
## Seconds left before stamina / will regenerate.
var _moxie_regen_wait:float = 0.0
var _will_regen_wait:float = 0.0
## Set on exhaustion, cleared at [member exhaustion_recovery].
var _winded:bool = false


## Whether this agent is dead.
var is_dead:bool: 
	get:
		return vitals["health"] <= 0.0
## Whether this agent is exhausted.
var is_exhausted:bool: 
	get:
		return vitals["moxie"] < 1
## Whether this agent is drained.
var is_drained:bool: 
	get:
		return vitals["will"] < 1
## Whether stamina is recovering from exhaustion: true from the moment it
## runs out until it regains [member exhaustion_recovery] of its maximum.
## Sprinting and stamina actions should check this rather than
## [member is_exhausted].
var is_winded:bool:
	get:
		return _winded or is_exhausted
var will_timer:Timer
var tween:Tween


func _init() -> void:
	name = "VitalsComponent"


func _ready() -> void:
	super._ready()
	will_timer = Timer.new()
	add_child(will_timer)
	will_timer.timeout.connect(do_return_to_will.bind())
	will_timer.one_shot = true


func set_health(val:float) -> void:
	if not is_finite(val):
		return
	var was_dead := is_dead
	var before:float = vitals["health"]
	vitals["health"] = clampf(val, 0.0, vitals["max_health"])
	dirty = true
	vitals_updated.emit(vitals)
	if vitals["health"] < before:
		hurt.emit()
	if is_dead and not was_dead:
		dies.emit()


func change_health(val:float) -> void:
	set_health(vitals["health"] + val)


func set_moxie(val:float) -> void:
	if not is_finite(val):
		return
	var was_exhausted := is_exhausted
	var before:float = vitals["moxie"]
	vitals["moxie"] = clampf(val, 0.0, vitals["max_moxie"])
	dirty = true
	vitals_updated.emit(vitals)
	moxie_just_changed = true
	if vitals["moxie"] < before:
		_moxie_regen_wait = maxf(_moxie_regen_wait, moxie_regen_delay)
	if is_exhausted:
		_winded = true
		if not was_exhausted:
			exhausted.emit()
	elif _winded and vitals["moxie"] >= vitals["max_moxie"] * exhaustion_recovery:
		_winded = false


## Spend stamina if enough is available. Returns false (spending nothing)
## when winded or short. Use for jumps, dodges, power attacks.
func spend_moxie(amount:float) -> bool:
	if not is_finite(amount) or amount < 0.0:
		return false
	if amount == 0.0:
		return true
	if is_winded or vitals["moxie"] < amount:
		return false
	change_moxie(-amount)
	return true


func change_moxie(val:float) -> void:
	set_moxie(vitals["moxie"] + val)


func set_will(val:float) -> void:
	if not is_finite(val):
		return
	var was_drained := is_drained
	var before:float = vitals["will"]
	vitals["will"] = clampf(val, 0.0, vitals["max_will"])
	dirty = true
	vitals_updated.emit(vitals)
	will_just_changed = true
	if vitals["will"] < before:
		_will_regen_wait = maxf(_will_regen_wait, will_regen_delay)
	if is_drained and not was_drained:
		drained.emit()


## Cast a spell, consuming will. Dishonored-style recharge only applies when
## [member is_player] and [member dishonored_mode] are both true.
func cast_spell(cost:float) -> void:
	if is_player and dishonored_mode:
		if tween:
			tween.kill()
		vitals.return_to_will = vitals["will"]
		will_just_changed = true
		will_timer.start(1.0)
	change_will(-cost)


func do_return_to_will() -> void:
	if tween:
		tween.kill()
	tween = get_tree().create_tween()
	tween.tween_method(set_will.bind(), vitals.will, vitals.return_to_will, 1.0)
	tween.tween_callback(func(): 
		will_just_changed = false)


func change_will(val:float) -> void:
	set_will(vitals["will"] + val)


func save() -> Dictionary:
	dirty = false
	return {
		"health" = vitals.get("health", 100.0),
		"moxie" = vitals.get("moxie", 100.0),
		"will" = vitals.get("will", 100.0),
		"max_health" = vitals.get("max_health", 100.0),
		"max_moxie" = vitals.get("max_moxie", 100.0),
		"max_will" = vitals.get("max_will", 100.0),
		"return_to_will" = vitals.get("return_to_will", 0.0),
	}


func load_data(data:Dictionary) -> void:
	# Merge loaded values into current vitals so missing keys keep defaults
	for key in ["max_health", "max_moxie", "max_will", "health", "moxie", "will", "return_to_will"]:
		if data.has(key):
			var value := float(data[key])
			if not is_finite(value):
				continue
			if key.begins_with("max_"):
				value = maxf(value, 1.0)
			elif key != "return_to_will":
				value = clampf(value, 0.0, vitals["max_" + key])
			vitals[key] = value
	_moxie_regen_wait = 0.0
	_will_regen_wait = 0.0
	_winded = is_exhausted
	dirty = false
	vitals_updated.emit(vitals)


func _physics_process(delta: float) -> void:
	tick_regen(delta)


## Advance stamina and will regeneration. Called every physics frame; public
## for tests and games that drive time themselves. The dead do not recover.
## Perk stats [code]moxie_regen[/code] and [code]will_regen[/code] scale the
## rates.
func tick_regen(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	if is_dead:
		moxie_just_changed = false
		will_just_changed = false
		return
	# Only the part of this tick after the delay runs out regenerates.
	var moxie_dt := maxf(delta - _moxie_regen_wait, 0.0)
	var will_dt := maxf(delta - _will_regen_wait, 0.0)
	_moxie_regen_wait = maxf(_moxie_regen_wait - delta, 0.0)
	_will_regen_wait = maxf(_will_regen_wait - delta, 0.0)
	if not is_zero_approx(moxie_recharge_rate):
		if not moxie_just_changed and moxie_dt > 0.0 and vitals.moxie < vitals.max_moxie:
			change_moxie(moxie_recharge_rate * _regen_multiplier(&"moxie_regen") * moxie_dt)
			moxie_just_changed = false
	moxie_just_changed = false

	if not is_zero_approx(will_recharge_rate):
		if not will_just_changed and will_dt > 0.0 and vitals.will < vitals.max_will:
			change_will(will_recharge_rate * _regen_multiplier(&"will_regen") * will_dt)
			will_just_changed = false
	if not (is_player and dishonored_mode):
		will_just_changed = false


func _regen_multiplier(stat:StringName) -> float:
	return PerkSystem.multiplier(parent_entity, stat) if is_instance_valid(parent_entity) else 1.0


func gather_debug_info() -> String:
	return """
[b]VitalsComponent[/b]
	Is Player: %s
	Dishonored Mode: %s
	Vitals: 
%s
""" % [
	is_player,
	dishonored_mode,
	JSON.stringify(vitals, '\t').indent("\t\t")
]
