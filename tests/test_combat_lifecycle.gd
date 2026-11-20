extends GutTest

class _Entity extends SKEntity:
	func _enter_tree() -> void: pass
	func _process(_delta:float) -> void: pass

var entity:SKEntity
var vitals:VitalsComponent
var combatant:CombatantComponent
var machine:CombatStateMachine

func before_each() -> void:
	entity = _Entity.new()
	vitals = VitalsComponent.new()
	combatant = CombatantComponent.new()
	entity.add_child(vitals)
	entity.add_child(combatant)
	entity.add_child(DamageableComponent.new())
	add_child_autofree(entity)
	machine = CombatStateMachine.new()
	entity.add_child(machine)
	machine.initialize(entity)
	machine.set_process(false)

func test_initialization_is_idempotent() -> void:
	machine.initialize(entity)
	assert_eq(machine.get_child_count(), 6)
	assert_eq(machine.get_current_state_name(), &"Idle")

func test_dead_actor_cannot_start_action_even_without_death_module() -> void:
	vitals.set_health(0)
	assert_eq(machine.get_current_state_name(), &"Death")
	assert_false(machine.execute_action(CombatAction.new()))

func test_load_alive_after_death_restores_ability_to_act() -> void:
	vitals.set_health(0)
	vitals.load_data({"health": 100})
	SaveSystem.load_complete.emit()
	assert_eq(machine.get_current_state_name(), &"Idle")
	assert_true(machine.can_act())

func test_loaded_dead_actor_enters_death_without_replaying_kill_signal() -> void:
	vitals.load_data({"health": 0})
	SaveSystem.load_complete.emit()
	watch_signals(machine)
	SaveSystem.load_complete.emit()
	assert_eq(machine.get_current_state_name(), &"Death")
	assert_signal_not_emitted(machine, "entity_died")

func test_load_cancels_attack_and_transient_invulnerability() -> void:
	assert_true(machine.execute_action(CombatAction.new()))
	combatant.invincible = true
	combatant.blocking = true
	combatant.parrying = true
	SaveSystem.load_complete.emit()
	assert_null(machine._current_action)
	assert_eq(machine.get_current_state_name(), &"Idle")
	assert_false(combatant.invincible)
	assert_false(combatant.blocking)
	assert_false(combatant.parrying)

func test_loaded_broken_poise_recovers_through_stagger() -> void:
	combatant.load_data({"poise": 0, "poise_broken": true})
	SaveSystem.load_complete.emit()
	assert_eq(machine.get_current_state_name(), &"Stagger")
	machine._process(1)
	assert_true(machine.can_act())
	assert_eq(combatant.poise, combatant.max_poise)

func test_repeated_death_is_one_event() -> void:
	watch_signals(machine)
	machine.die()
	machine.die()
	assert_signal_emit_count(machine, "entity_died", 1)

func test_invalid_or_null_action_is_rejected_without_spending_resources() -> void:
	assert_false(machine.execute_action(null))
	for field in ["mana_cost", "stamina_cost", "startup_duration", "active_duration", "recovery_duration"]:
		var action := CombatAction.new()
		action.set(field, -1)
		assert_false(machine.execute_action(action))
	assert_eq(vitals.vitals.will, 100.0)
	assert_eq(vitals.vitals.moxie, 100.0)

func test_nonfinite_timing_or_damage_is_rejected() -> void:
	var action := CombatAction.new()
	action.active_duration = INF
	assert_false(machine.execute_action(action))
	action.active_duration = 0.1
	action.base_damage[&"flame"] = NAN
	assert_false(machine.execute_action(action))
