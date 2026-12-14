## Companion combat assist and enemy AI behaviour (threat response, morale,
## calls for help, combat leash, follow recovery).
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _NamedComponent extends SKEntityComponent:
	func _init(component_name: String) -> void:
		name = component_name


class _StubPuppet extends Node3D:
	var targets: Array = []
	func set_movement_target(pos: Vector3) -> void:
		targets.append(pos)


const THREAT := preload("res://scripts/ai/Modules/default_threat_response.gd")
const DAMAGE := preload("res://scripts/ai/Modules/default_damage_module.gd")
const FOLLOW := preload("res://scripts/ai/Modules/companion_follow_module.gd")

var _manager: SKEntityManager
var _old_party: int
var _old_world: StringName
var _old_origin: Node3D
var _old_ff_cooldown: float


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	_old_party = CompanionSystem.max_party_size
	CompanionSystem.max_party_size = 4
	_old_world = GameInfo.world
	_old_origin = GameInfo.world_origin
	_old_ff_cooldown = CompanionSystem.friendly_fire_cooldown
	CompanionSystem._last_friendly_fire.clear()


func after_each() -> void:
	CompanionSystem.max_party_size = _old_party
	CompanionSystem.friendly_fire_cooldown = _old_ff_cooldown
	GameInfo.world = _old_world
	GameInfo.world_origin = _old_origin
	CrimeMaster.crime_queue.clear()


# ── Fixtures ─────────────────────────────────────────────────────────────


func _player(pos := Vector3.ZERO, world := &"w") -> SKEntity:
	var e := _EntityFixture.new()
	e.name = &"Player"
	e.form_id = &"player"
	e.world = world
	e.position = pos
	e.add_child(_NamedComponent.new("PlayerComponent"))
	e.add_child(DamageableComponent.new())
	e.add_child(VitalsComponent.new())
	for c in e.get_children():
		(c as Node).set_process(false)
	_manager._add_entity_raw(e)
	return e


## NPC with threat + damage modules (and follow for companions).
func _npc(ref: StringName, pos: Vector3, opinions := {}, companion := false, world := &"w") -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.form_id = &"npc"
	e.world = world
	e.position = pos
	var npc := NPCComponent.new()
	for k in opinions:
		npc.npc_opinions[k] = opinions[k]
	var threat = THREAT.new()
	threat.name = "Threat"
	npc.add_child(threat)
	var dmg = DAMAGE.new()
	dmg.name = "Damage"
	npc.add_child(dmg)
	if companion:
		var follow = FOLLOW.new()
		follow.name = "Follow"
		npc.add_child(follow)
	e.add_child(npc)
	e.add_child(NavigatorComponent.new())
	e.add_child(PuppetSpawnerComponent.new())
	e.add_child(InteractiveComponent.new())
	e.add_child(GOAPComponent.new())
	e.add_child(DamageableComponent.new())
	e.add_child(VitalsComponent.new())
	if companion:
		e.add_child(TeleportComponent.new())
		e.add_child(CompanionComponent.new())
	for c in e.get_children():
		(c as Node).set_process(false)
		(c as Node).set_physics_process(false)
	_manager._add_entity_raw(e)
	return e


func _npc_c(e: SKEntity) -> NPCComponent:
	return e.get_node("NPCComponent") as NPCComponent


func _threat(e: SKEntity) -> Node:
	return e.get_node("NPCComponent/Threat")


func _hit(victim: SKEntity, offender: StringName, amount := 5.0) -> void:
	(victim.get_node("DamageableComponent") as DamageableComponent).damage(DamageInfo.new(String(offender), {&"blunt": amount}))


func _recruit(ref: StringName) -> void:
	assert_true(CompanionSystem.recruit(ref), "recruit %s" % ref)


# ── Companion assist ─────────────────────────────────────────────────────


func test_companion_defends_player_when_enemy_targets_them() -> void:
	_player()
	var ally := _npc(&"ally", Vector3(3, 0, 0), {}, true)
	var bandit := _npc(&"bandit", Vector3(10, 0, 0), {&"Player": -100.0})
	_recruit(&"ally")
	watch_signals(CompanionSystem)
	_npc_c(bandit).set_combat_target(&"Player")
	assert_true(_npc_c(ally).in_combat)
	assert_eq(_npc_c(ally).get_combat_target(), &"bandit")
	assert_signal_emitted_with_parameters(CompanionSystem, "companion_assisting", [&"ally", &"bandit"])


func test_companion_retaliates_when_player_is_hit() -> void:
	var player := _player()
	var ally := _npc(&"ally", Vector3(3, 0, 0), {}, true)
	_npc(&"wolf", Vector3(5, 0, 0))
	_recruit(&"ally")
	_hit(player, &"wolf")
	assert_eq(_npc_c(ally).get_combat_target(), &"wolf", "Hits on the player pull companions in.")


func test_companion_joins_mutual_fight_but_not_peaceful_bystander() -> void:
	_player()
	var ally := _npc(&"ally", Vector3(3, 0, 0), {}, true)
	var thug := _npc(&"thug", Vector3(6, 0, 0), {&"Player": -100.0})
	var farmer := _npc(&"farmer", Vector3(6, 0, 0))
	_threat(farmer).aggression = 0
	_recruit(&"ally")
	_hit(farmer, &"Player")
	assert_false(_npc_c(ally).in_combat, "A stray hit on a peaceful bystander is not a fight.")
	_hit(thug, &"Player")
	assert_eq(_npc_c(ally).get_combat_target(), &"thug", "The thug fights back, so the companion joins.")


func test_companions_ignore_out_of_range_and_dead() -> void:
	_player()
	var far := _npc(&"far", Vector3(500, 0, 0), {}, true)
	var dead := _npc(&"dead", Vector3(2, 0, 0), {}, true)
	_npc(&"bandit", Vector3(10, 0, 0))
	_recruit(&"far")
	_recruit(&"dead")
	(dead.get_node("VitalsComponent") as VitalsComponent).vitals["health"] = 0.0
	assert_eq(CompanionSystem.assist_player(&"bandit"), 0)
	assert_false(_npc_c(far).in_combat)
	assert_eq(CompanionSystem.assist_player(&"far"), 0, "Companions are never assist targets.")


func test_companion_tolerates_player_friendly_fire() -> void:
	_player()
	var ally := _npc(&"ally", Vector3(3, 0, 0), {&"Player": -100.0}, true)
	_recruit(&"ally")
	CompanionSystem.friendly_fire_cooldown = 1000.0
	_hit(ally, &"Player")
	_hit(ally, &"Player")
	assert_false(_npc_c(ally).in_combat, "Companions never turn on the player.")
	assert_eq(CompanionSystem.get_affinity(&"ally"), -1, "One affinity point per volley window.")


# ── Enemy AI ─────────────────────────────────────────────────────────────


func test_friend_tolerates_limited_friendly_fire_in_combat() -> void:
	_npc(&"guard_foe", Vector3(9, 0, 0))
	var guard := _npc(&"guard", Vector3.ZERO, {&"pal": 50.0})
	_npc(&"pal", Vector3(2, 0, 0))
	_npc_c(guard).set_combat_target(&"guard_foe")
	var t := _threat(guard)
	t.friendly_fire_tolerance = 2
	_hit(guard, &"pal", 1.0)
	_hit(guard, &"pal", 1.0)
	assert_eq(_npc_c(guard).get_combat_target(), &"guard_foe", "Two stray hits are tolerated.")
	_hit(guard, &"pal", 1.0)
	assert_eq(_npc_c(guard).get_combat_target(), &"pal", "The third within the window is deliberate.")


func test_friendly_hits_outside_window_are_forgotten() -> void:
	_npc(&"foe", Vector3(9, 0, 0))
	var guard := _npc(&"guard", Vector3.ZERO, {&"pal": 50.0})
	_npc(&"pal", Vector3(2, 0, 0))
	_npc_c(guard).set_combat_target(&"foe")
	var t := _threat(guard)
	t.friendly_fire_tolerance = 1
	t.friendly_fire_window = 5.0
	_hit(guard, &"pal", 1.0)
	t._process(6.0)
	_hit(guard, &"pal", 1.0)
	assert_eq(_npc_c(guard).get_combat_target(), &"foe")


func test_morale_flee_and_recovery() -> void:
	var raider := _npc(&"raider", Vector3.ZERO, {&"brute": -100.0})
	var brute := _npc(&"brute", Vector3(3, 0, 0))
	var t := _threat(raider)
	t.flee_health_fraction = 0.5
	t.flee_safe_distance = 20.0
	(raider.get_node("VitalsComponent") as VitalsComponent).vitals["health"] = 45.0
	watch_signals(_npc_c(raider))
	_hit(raider, &"brute", 5.0)
	assert_true(t.is_fleeing(), "Badly hurt NPCs run.")
	assert_signal_emitted(_npc_c(raider), "flee")
	_hit(raider, &"brute", 1.0)
	assert_signal_emit_count(_npc_c(raider), "flee", 1, "Fleeing is not restarted on every hit.")
	brute.position = Vector3(100, 0, 0)
	watch_signals(t)
	t._process(0.6)
	assert_false(t.is_fleeing(), "Far from the threat, the NPC calms down.")
	assert_signal_emitted(t, "stopped_fleeing")


func test_foolhardy_never_flees() -> void:
	var raider := _npc(&"raider", Vector3.ZERO, {&"brute": -100.0})
	_npc(&"brute", Vector3(3, 0, 0))
	var t := _threat(raider)
	t.flee_health_fraction = 0.9
	t.confidence = 4
	_hit(raider, &"brute", 50.0)
	assert_false(t.is_fleeing())
	assert_eq(_npc_c(raider).get_combat_target(), &"brute")


func test_dead_npc_does_not_react() -> void:
	var victim := _npc(&"victim", Vector3.ZERO, {&"killer": -100.0})
	_npc(&"killer", Vector3(2, 0, 0))
	(victim.get_node("VitalsComponent") as VitalsComponent).vitals["health"] = 0.0
	_npc_c(victim).hit_by.emit("killer")
	assert_false(_npc_c(victim).in_combat, "Corpses do not retaliate.")


func test_allies_answer_call_for_help() -> void:
	var victim := _npc(&"villager", Vector3.ZERO, {&"bandit": -100.0})
	_npc(&"bandit", Vector3(3, 0, 0))
	var guard := _npc(&"guard", Vector3(10, 0, 0), {&"villager": 50.0, &"bandit": -20.0})
	var stranger := _npc(&"stranger", Vector3(10, 0, 0))
	var faraway := _npc(&"faraway", Vector3(200, 0, 0), {&"villager": 50.0})
	var loner := _npc(&"loner", Vector3(5, 0, 0), {&"villager": 50.0})
	_threat(loner).assistance = 0
	watch_signals(_threat(victim))
	_hit(victim, &"bandit")
	assert_eq(_npc_c(guard).get_combat_target(), &"bandit", "Allies who like the victim join in.")
	assert_false(_npc_c(stranger).in_combat, "Neutral bystanders stay out of it.")
	assert_false(_npc_c(faraway).in_combat, "Allies beyond help_radius do not hear.")
	assert_false(_npc_c(loner).in_combat, "\"Helps nobody\" NPCs never assist.")
	assert_signal_emitted(_threat(victim), "called_for_help")


func test_combat_leash_ends_chase() -> void:
	var hunter := _npc(&"hunter", Vector3.ZERO)
	var prey := _npc(&"prey", Vector3(10, 0, 0))
	var npc := _npc_c(hunter)
	npc.combat_leash_distance = 30.0
	npc.set_combat_target(&"prey")
	npc.add_enemy(&"prey")
	assert_eq(npc.refresh_combat_target(), &"prey")
	prey.position = Vector3(100, 0, 0)
	assert_eq(npc.refresh_combat_target(), &"", "Escaped enemies are given up on.")
	assert_false(npc.in_combat)


func test_forget_enemy_switches_target() -> void:
	var hunter := _npc(&"hunter", Vector3.ZERO)
	_npc(&"a", Vector3(3, 0, 0))
	_npc(&"b", Vector3(4, 0, 0))
	var npc := _npc_c(hunter)
	npc.set_combat_target(&"a")
	npc.add_enemy(&"a")
	npc.add_enemy(&"b")
	npc.forget_enemy(&"a")
	assert_eq(npc.get_combat_target(), &"b")
	npc.forget_enemy(&"b")
	assert_false(npc.in_combat)


# ── Follow recovery ──────────────────────────────────────────────────────


func _anchor(pos: Vector3) -> Node3D:
	var marker := Node3D.new()
	marker.position = pos
	add_child_autofree(marker)
	GameInfo.world_origin = marker
	return marker


func test_companion_breaks_off_combat_to_follow_across_worlds() -> void:
	_player()
	var ally := _npc(&"ally", Vector3(3, 0, 0), {}, true)
	_npc(&"bandit", Vector3(10, 0, 0))
	_recruit(&"ally")
	CompanionSystem.assist_player(&"bandit")
	assert_true(_npc_c(ally).in_combat)
	GameInfo.world = &"dungeon"
	_anchor(Vector3(50, 0, 0))
	_npc_c(ally).updated.emit(0.1)
	assert_false(_npc_c(ally).in_combat, "Combat ends when the player leaves.")
	assert_eq(String(ally.world), "dungeon", "The companion catches up.")


func test_dead_companion_stays_put_and_arrival_stops_puppet() -> void:
	_player()
	GameInfo.world = &"w"
	var anchor := _anchor(Vector3(50, 0, 0))
	var ally := _npc(&"ally", Vector3(0, 0, 0), {}, true)
	_recruit(&"ally")
	(ally.get_node("VitalsComponent") as VitalsComponent).vitals["health"] = 0.0
	_npc_c(ally).updated.emit(0.1)
	assert_eq(ally.position, Vector3.ZERO, "The dead do not follow.")
	(ally.get_node("VitalsComponent") as VitalsComponent).vitals["health"] = 100.0
	var puppet := _StubPuppet.new()
	add_child_autofree(puppet)
	(ally.get_node("PuppetSpawnerComponent") as PuppetSpawnerComponent).puppet = puppet
	puppet.global_position = Vector3(40, 0, 0)
	_npc_c(ally).updated.emit(0.1)
	assert_eq(puppet.targets.back(), anchor.global_position - Vector3(3, 0, 0), "Walks to follow distance from the player.")
	puppet.global_position = Vector3(49, 0, 0)
	_npc_c(ally).updated.emit(0.1)
	assert_eq(puppet.targets.back(), Vector3(49, 0, 0), "Stops on arrival.")
	var count := puppet.targets.size()
	_npc_c(ally).updated.emit(0.1)
	assert_eq(puppet.targets.size(), count, "No repeated stop orders while idle.")
