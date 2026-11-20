class_name CombatStateMachine
extends FSMMachine
## Combat-specific state machine that manages attack, cast, stagger,
## knockdown, and death states for an entity.
##
## Sits as a child of an [SKEntity] (via [CombatantComponent] or directly)
## and drives combat flow through signals that puppets and animation
## controllers can listen to.


## The entity this combat machine belongs to.
var entity:SKEntity
## The action currently being executed, if any.
var _current_action:CombatAction
var _initialized:bool = false

## Emitted when the combat state changes, with the state name as a StringName.
signal combat_state_changed(state_name:StringName)
## Emitted when an attack action begins.
signal attack_started(action:CombatAction)
## Emitted when an attack action completes all phases.
signal attack_finished(action:CombatAction)
## Emitted to request the puppet play an animation.
signal animation_requested(anim_name:StringName)
## Emitted to enable/disable hitbox detection.
signal hitbox_active(active:bool)
## Emitted when the entity dies.
signal entity_died


func _init() -> void:
	name = "CombatStateMachine"


## Initialize the combat state machine with all combat states.
## Call this after adding to the scene tree.
func initialize(p_entity:SKEntity) -> void:
	if _initialized or not is_instance_valid(p_entity):
		return
	entity = p_entity
	initial_state = "Idle"
	var states:Array[FSMState] = [
		CombatIdleState.new(),
		CombatAttackState.new(),
		CombatCastState.new(),
		CombatStaggerState.new(),
		CombatKnockdownState.new(),
		CombatDeathState.new(),
	]
	setup(states)
	_initialized = true
	SaveSystem.load_complete.connect(synchronize_after_load)
	var vitals := entity.get_node_or_null("VitalsComponent") as VitalsComponent
	if vitals and not vitals.dies.is_connected(die):
		vitals.dies.connect(die)
	synchronize_after_load()


## Request execution of a [CombatAction]. Returns false if the entity
## cannot currently act (wrong state, insufficient resources, etc.).
func execute_action(action:CombatAction) -> bool:
	# Can only act from idle
	if not can_act() or action == null or not action.validate().is_empty():
		return false

	# Check resource cost
	var vitals:VitalsComponent = entity.get_component("VitalsComponent") as VitalsComponent
	if not vitals and (action.stamina_cost > 0.0 or action.mana_cost > 0.0):
		return false
	if vitals and not action.can_afford(vitals):
		return false

	# Route to appropriate state
	match action.action_type:
		CombatAction.ActionType.MELEE, CombatAction.ActionType.RANGED:
			transition("Attack", {"action": action})
		CombatAction.ActionType.SPELL:
			transition("Cast", {"action": action})

	return true


## Force the entity into a stagger state (e.g. from poise break).
func apply_stagger(duration:float = CombatStaggerState.DEFAULT_STAGGER_DURATION) -> void:
	# Can stagger from any state except death
	if state and state.name == "Death":
		return
	_current_action = null
	transition("Stagger", {"duration": duration})


## Force the entity into a knockdown state.
func apply_knockdown(duration:float = CombatKnockdownState.DEFAULT_KNOCKDOWN_DURATION) -> void:
	if state and state.name == "Death":
		return
	_current_action = null
	transition("Knockdown", {"duration": duration})


## Transition to the death state.
func die() -> void:
	if not _initialized or (state and state.name == "Death"):
		return
	_current_action = null
	transition("Death")


## Whether the entity can currently execute an action.
func can_act() -> bool:
	if not is_instance_valid(entity) or state == null or state.name != "Idle":
		return false
	var vitals := entity.get_node_or_null("VitalsComponent") as VitalsComponent
	return vitals == null or not vitals.is_dead


## Saves persist entity vitals/poise, not an in-flight attack or trigger. Cancel
## transient actions after restore, then derive Death/Stagger/Idle from saved
## state. This also permits loading an earlier living save after dying.
func synchronize_after_load() -> void:
	if not _initialized or not is_instance_valid(entity):
		return
	_current_action = null
	hitbox_active.emit(false)
	var combatant := entity.get_node_or_null("CombatantComponent") as CombatantComponent
	if combatant:
		combatant.blocking = false
		combatant.parrying = false
		combatant.invincible = false
	var vitals := entity.get_node_or_null("VitalsComponent") as VitalsComponent
	if vitals and vitals.is_dead:
		die()
	elif combatant and combatant._poise_is_broken:
		transition("Stagger")
	else:
		transition("Idle")


## Queue a combo follow-up while the current attack is in recovery.
## Returns false if the entity is not in an attack/cast recovery phase,
## or the action is not a valid combo link.
func queue_combo(action:CombatAction) -> bool:
	if state is CombatAttackState:
		return (state as CombatAttackState).queue_combo(action)
	return false


## Whether the current state is in a recovery phase that accepts combo input.
func is_in_combo_window() -> bool:
	if state is CombatAttackState:
		return (state as CombatAttackState).is_in_recovery_phase()
	return false


## Get the name of the current combat state.
func get_current_state_name() -> StringName:
	if state:
		return StringName(state.name)
	return &""
