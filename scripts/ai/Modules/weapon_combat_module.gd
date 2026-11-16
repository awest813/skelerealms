class_name WeaponCombatModule
extends AIModule
## Drives an NPC's [WeaponComponent] during combat: reloads when empty and fires
## when ready and the target is within engagement range.
##
## This is the NPC counterpart of the player's [WeaponController]. It makes the
## weapon *decision* (consume ammo, start reloads) and emits [signal request_shot]
## so the puppet / a controller resolves aim, line-of-sight and the actual hit
## through [HitPipeline]. Cover, suppression and squad tactics are genre/game
## concerns layered on top via that hook — the framework stays genre-agnostic.


## Seconds between weapon decisions.
@export var decision_interval: float = 0.3
## Maximum range at which the NPC will engage with its weapon.
@export var engage_range: float = 60.0

## Emitted when the NPC releases a shot; the consumer resolves the hit.
signal request_shot(action: CombatAction, target_ref: StringName)

var _decision_timer: float = 0.0
var _weapon: WeaponComponent


func initialize() -> void:
	if _npc and _npc.parent_entity:
		_weapon = _npc.parent_entity.get_component("WeaponComponent") as WeaponComponent


func _process(delta: float) -> void:
	if not _npc or not _npc.in_combat:
		return
	if _weapon == null or _weapon.equipped == null:
		return
	_decision_timer += delta
	if _decision_timer < decision_interval:
		return
	_decision_timer = 0.0
	_decide()


func _decide() -> void:
	var target_ref := StringName(_npc._combat_target)
	if target_ref == &"":
		return
	var target := SKEntityManager.instance.get_entity(target_ref) if SKEntityManager.instance else null
	if not target:
		return
	var dist := _npc.parent_entity.position.distance_to(target.position)
	if dist > engage_range:
		return

	# Reload priority when the weapon is empty.
	if _weapon.get_ready_ammo() == 0:
		if _weapon.reserve_ammo > 0:
			_weapon.start_reload()
		return

	if _weapon.can_fire():
		var result := _weapon.try_fire()
		if result == WeaponComponent.FireResult.FIRED:
			request_shot.emit(_weapon.equipped.attack_action, target_ref)


func get_type() -> String:
	return "WeaponCombatModule"
