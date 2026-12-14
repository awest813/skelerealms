class_name WeaponComponent
extends SKEntityComponent
## Runtime weapon state for an entity (player or NPC), genre-agnostic.
##
## Tracks the equipped [WeaponDefinition] and its live state: magazine and
## chambered ammunition, reserve ammo, condition/durability, reload timing and
## shot cooldown. It does [b]not[/b] resolve hits or read input — that is the
## [WeaponController]'s job. Firing emits [signal fired] with the weapon's
## [CombatAction]; the controller (or an AI module) delivers the hit through
## [HitPipeline].
##
## Ammunition model:
## [br]- Magazine weapons hold [member magazine_ammo] in the magazine plus one
##   [member chambered] round (the "+1"). Firing consumes the chambered round and
##   chambers the next from the magazine.
## [br]- Single-shot weapons (magazine size 0) chamber directly from the reserve
##   on reload.
## [br]- Ammo-less weapons (melee, spell focus) ignore all ammo state.


## Outcome of a [method try_fire] call.
enum FireResult {
	FIRED,      ## A shot was released.
	NO_WEAPON,  ## Nothing equipped.
	EQUIPPING,  ## Still swapping to the weapon.
	RELOADING,  ## A reload is in progress.
	COOLDOWN,   ## Shot interval has not elapsed.
	EMPTY,      ## No chambered round (dry fire).
	BROKEN,     ## Condition reached zero.
	UNAVAILABLE, ## Invalid definition, dead owner, or reentrant shot.
}

## Internal weapon state.
enum WeaponState { READY, RELOADING, EQUIPPING }

signal weapon_equipped(definition: WeaponDefinition)
signal weapon_unequipped
signal fired(action: CombatAction)
signal dry_fired
signal reload_started
signal reload_finished
## Emitted for each round loaded by a per-round reload
## ([member WeaponDefinition.reload_per_round]).
signal round_loaded
## Emitted whenever ready or reserve ammunition changes (fire, reload,
## unload, pickups for the equipped type, equip/unequip and load).
signal ammo_changed(ready: int, reserve: int)
signal condition_changed(value: float)
signal jammed
## Restoring persistent state cancels controller trigger/aim transients.
signal state_restored

## The currently equipped definition (null if none).
var equipped: WeaponDefinition = null
## Inventory item backing this weapon, or empty for a data-only/natural weapon.
var equipped_item_ref:StringName = &""
## Rounds in the magazine (not counting the chambered round).
var magazine_ammo: int = 0
## Whether a round is chambered / nocked and ready to fire.
var chambered: bool = false
## Reserve ammunition carried. When [member inventory] is linked this reads the
## inventory's stack for the equipped [member WeaponDefinition.ammo_type],
## otherwise it is the standalone fallback counter. Assigning updates the
## fallback only. Read it through [method get_reserve_ammo] for either case.
var reserve_ammo: int:
	get:
		return get_reserve_ammo()
	set(value):
		_reserve_ammo_fallback = maxi(value, 0)
## Current condition/durability.
var condition: float = 0.0
## Optional inventory that owns reserve ammo as quantity-based stacks. Linked
## automatically to a sibling [InventoryComponent] in [method _ready], or
## explicitly with [method link_inventory].
var inventory: InventoryComponent = null

var _state: WeaponState = WeaponState.READY
var _reload_timer: float = 0.0
var _shot_cooldown: float = 0.0
var _equip_timer: float = 0.0
## Backing value for the [member reserve_ammo] property while no inventory is
## linked.
var _reserve_ammo_fallback: int = 0
## Weapon id restored from a save, awaiting re-resolution by the host.
var _pending_weapon_id: StringName = &""
var _firing:bool = false
var _reloading:bool = false
var last_shot:Dictionary = {}
var _state_revision:int = 0


func _init() -> void:
	name = "WeaponComponent"


func _ready() -> void:
	super._ready()
	if inventory == null and parent_entity:
		inventory = parent_entity.get_node_or_null("InventoryComponent") as InventoryComponent
	link_inventory(inventory)


## Route reserve ammo through an [InventoryComponent]. Passing null unpins the
## inventory and falls back to the standalone [member reserve_ammo] counter.
func link_inventory(inv: InventoryComponent) -> void:
	if is_instance_valid(inventory) and inventory.removed_from_inventory.is_connected(_on_item_removed):
		inventory.removed_from_inventory.disconnect(_on_item_removed)
	if is_instance_valid(inventory) and inventory.ammo_changed.is_connected(_on_inventory_ammo_changed):
		inventory.ammo_changed.disconnect(_on_inventory_ammo_changed)
	inventory = inv
	if is_instance_valid(inventory):
		inventory.removed_from_inventory.connect(_on_item_removed)
		inventory.ammo_changed.connect(_on_inventory_ammo_changed)


func _on_inventory_ammo_changed(ammo_type: StringName, _total: int) -> void:
	if equipped != null and equipped.ammo_type == ammo_type:
		_emit_ammo()


func _emit_ammo() -> void:
	ammo_changed.emit(get_ready_ammo(), get_reserve_ammo())


func _on_item_removed(id:String) -> void:
	if equipped_item_ref != &"" and equipped_item_ref == StringName(id):
		unequip()


## Reserve rounds available for reloads. Reads the linked inventory's stack when
## possible, so weapons and inventories never disagree about carried ammo.
func get_reserve_ammo() -> int:
	if is_instance_valid(inventory) and equipped != null and equipped.uses_ammo():
		return inventory.count_ammo(equipped.ammo_type)
	return _reserve_ammo_fallback


func _process(delta: float) -> void:
	if not is_finite(delta) or delta < 0: return
	if _shot_cooldown > 0.0:
		# Keep the overshoot past zero for one frame so the next shot can bank
		# it: rate of fire then matches shot_interval instead of rounding up to
		# whole frames. An idle frame drops the carry.
		_shot_cooldown -= delta
	elif _shot_cooldown < 0.0:
		_shot_cooldown = 0.0
	match _state:
		WeaponState.EQUIPPING:
			_equip_timer -= delta
			if _equip_timer <= 0.0:
				_state = WeaponState.READY
		WeaponState.RELOADING:
			_reload_timer -= delta
			if _reload_timer <= 0.0:
				_complete_reload()


## Equip a weapon definition. When [param loaded] is true the weapon starts with
## a full magazine and a chambered round (single-shot weapons start chambered).
## Reserve ammo is unchanged. Returns false for a null definition.
func equip_weapon(definition: WeaponDefinition, loaded: bool = true, item_ref:StringName = &"") -> bool:
	if definition == null or not definition.validate().is_empty():
		return false
	if item_ref != &"" and (not is_instance_valid(inventory) or not inventory.has_item(item_ref)):
		return false
	if definition == equipped and item_ref != &"" and item_ref == equipped_item_ref:
		return true
	_persist_item_state()
	_state_revision += 1
	if _state == WeaponState.RELOADING:
		cancel_reload()
	equipped = definition
	equipped_item_ref = item_ref
	_pending_weapon_id = definition.id
	_shot_cooldown = 0.0
	condition = definition.max_condition if definition.uses_condition() else 0.0
	if loaded and definition.uses_ammo():
		magazine_ammo = definition.magazine_size
		chambered = true
	else:
		magazine_ammo = 0
		chambered = false
	_state = WeaponState.EQUIPPING
	_equip_timer = maxf(definition.equip_time, 0.0)
	if _equip_timer <= 0.0:
		_state = WeaponState.READY
	var item_data := _weapon_item_data(item_ref)
	if item_data and item_data.runtime_state.get("weapon_id") == str(definition.id):
		var saved := item_data.runtime_state
		magazine_ammo = maxi(0, int(saved.get("magazine_ammo", 0)))
		chambered = bool(saved.get("chambered", false))
		condition = float(saved.get("condition", definition.max_condition))
	_normalize_state()
	_persist_item_state()
	dirty = true
	weapon_equipped.emit(definition)
	_emit_ammo()
	return true


## Equip a weapon from an inventory item that carries a [WeaponDataComponent].
## Returns false if the item is unknown or not a weapon.
func equip_from_item(item_ref: StringName, loaded: bool = true) -> bool:
	var e := SKEntityManager.instance.get_entity(item_ref) if SKEntityManager.instance else null
	if not e:
		return false
	var ic := e.get_node_or_null("ItemComponent") as ItemComponent
	if not ic:
		return false
	var wd := ic.get_component("WeaponDataComponent") as WeaponDataComponent
	if not wd or wd.weapon_definition == null:
		return false
	return equip_weapon(wd.weapon_definition, loaded, item_ref)


## Unequip the current weapon, clearing its runtime state.
func unequip() -> void:
	_state_revision += 1
	_persist_item_state()
	equipped_item_ref = &""
	_pending_weapon_id = &""
	if equipped == null:
		return
	equipped = null
	_pending_weapon_id = &""
	magazine_ammo = 0
	chambered = false
	_state = WeaponState.READY
	_reload_timer = 0.0
	_shot_cooldown = 0.0
	_equip_timer = 0.0
	dirty = true
	weapon_unequipped.emit()
	_emit_ammo()


## Rounds ready to fire (magazine + chambered).
func get_ready_ammo() -> int:
	return magazine_ammo + (1 if chambered else 0)


## Total ammo carried (ready + reserve).
func get_total_ammo() -> int:
	return get_ready_ammo() + get_reserve_ammo()


## Whether the weapon is at full ammo (mag full and chambered, or chambered for
## single-shot).
func is_ammo_full() -> bool:
	if not equipped or not equipped.uses_ammo():
		return true
	if equipped.has_magazine():
		return magazine_ammo >= equipped.magazine_size and chambered
	return chambered


## Add reserve ammunition. [param ammo_type] defaults to the equipped weapon's
## ammo type. When an inventory is linked the rounds go into its stack and the
## return value is what the inventory accepted. Returns the amount added.
func add_ammo(amount: int, ammo_type: StringName = &"") -> int:
	if amount <= 0:
		return 0
	var type: StringName = ammo_type
	if type == &"" and equipped != null:
		type = equipped.ammo_type
	if is_instance_valid(inventory) and type != &"":
		var added := inventory.add_ammo(type, amount)
		dirty = true
		return added
	reserve_ammo += amount
	dirty = true
	_emit_ammo()
	return amount


## Return the magazine (and chambered round) to reserve, e.g. before storing
## the weapon or switching ammunition. Returns the rounds moved. Cancels a
## reload in progress.
func unload() -> int:
	if equipped == null or not equipped.uses_ammo() or _firing or _reloading:
		return 0
	cancel_reload()
	var rounds := get_ready_ammo()
	if rounds <= 0:
		return 0
	_state_revision += 1
	magazine_ammo = 0
	chambered = false
	if is_instance_valid(inventory):
		var accepted := inventory.add_ammo(equipped.ammo_type, rounds)
		if accepted < rounds:
			# A full stack refuses the excess; keep it in the gun.
			magazine_ammo = rounds - accepted
			_rechamber()
		rounds = accepted
	else:
		_reserve_ammo_fallback += rounds
	_persist_item_state()
	dirty = true
	_emit_ammo()
	return rounds


## Rounds a shot of the equipped weapon consumes.
func ammo_per_shot() -> int:
	return maxi(equipped.ammo_per_shot, 1) if equipped else 1


func _rechamber() -> void:
	if not chambered and magazine_ammo > 0:
		magazine_ammo -= 1
		chambered = true


## Snapshot of everything needed to resolve and present a shot of
## [param definition], independent of later swaps or unequips. This is the
## shape of [member last_shot] and of the context
## [method WeaponController.resolve_shot_rays] consumes.
func describe_shot(definition: WeaponDefinition, action: CombatAction, damage_scale: float) -> Dictionary:
	# Perk stats: "weapon_spread" scales hip and ADS spread, "weapon_recoil"
	# scales recoil (0.8 = 20% tighter).
	var spread_mult := 1.0
	var recoil_mult := 1.0
	if is_instance_valid(parent_entity):
		spread_mult = PerkSystem.multiplier(parent_entity, &"weapon_spread")
		recoil_mult = PerkSystem.multiplier(parent_entity, &"weapon_recoil")
	return {"action": action, "weapon_id": definition.id, "damage_scale": damage_scale,
		"spread": definition.spread * spread_mult, "ads_spread": definition.ads_spread * spread_mult,
		"recoil": definition.recoil * recoil_mult,
		"pellets": maxi(definition.pellets_per_shot, 1),
		"projectile_offsets": definition.projectile_offsets.duplicate(),
		"falloff_start": definition.falloff_start, "falloff_end": definition.falloff_end,
		"falloff_min": definition.falloff_min_multiplier,
		"offender": str(parent_entity.name) if is_instance_valid(parent_entity) else "",
		"fire_animation": definition.fire_animation, "fire_sound": definition.fire_sound}


## Reload duration for [param definition] after the owner's
## [code]reload_speed[/code] perk multiplier (2.0 = twice as fast).
func get_reload_time(definition: WeaponDefinition) -> float:
	if definition == null:
		return 0.0
	var speed := PerkSystem.multiplier(parent_entity, &"reload_speed") if is_instance_valid(parent_entity) else 1.0
	return definition.reload_time / maxf(speed, 0.05)


## Seconds until the shot interval allows the next shot (0 when ready).
func get_shot_cooldown() -> float:
	return maxf(_shot_cooldown, 0.0)


## Whether a reload is in progress.
func is_reloading() -> bool:
	return _state == WeaponState.RELOADING


## Whether a shot can be released right now.
func can_fire() -> bool:
	if not _owner_available() or _firing or equipped == null or not equipped.validate().is_empty(): return false
	if _state != WeaponState.READY or _shot_cooldown > 0.0:
		return false
	if equipped.uses_condition() and condition <= 0.0:
		return false
	if equipped.uses_ammo() and not chambered:
		return false
	if not _can_pay_action(): return false
	return true


## Attempt to release a shot. Consumes the chambered round, chambers the next
## from the magazine, wears condition, and starts the shot cooldown. Emits
## [signal fired] on success. Returns a [enum FireResult].
func try_fire() -> FireResult:
	if equipped == null:
		return FireResult.NO_WEAPON
	if not _owner_available() or _firing or not equipped.validate().is_empty(): return FireResult.UNAVAILABLE
	if _state == WeaponState.EQUIPPING:
		return FireResult.EQUIPPING
	if _state == WeaponState.RELOADING:
		# Shell-by-shell reloads can be interrupted by a shot.
		if equipped.reload_per_round and chambered and _shot_cooldown <= 0.0:
			cancel_reload()
		else:
			return FireResult.RELOADING
	if _shot_cooldown > 0.0:
		return FireResult.COOLDOWN
	if equipped.uses_condition() and condition <= 0.0:
		return FireResult.BROKEN
	if equipped.uses_ammo() and (not chambered or get_ready_ammo() < ammo_per_shot()):
		dry_fired.emit()
		return FireResult.EMPTY
	if not _can_pay_action(): return FireResult.UNAVAILABLE

	if equipped.uses_ammo():
		# The chambered round plus (per_shot - 1) from the magazine.
		chambered = false
		magazine_ammo -= ammo_per_shot() - 1
		if equipped.has_magazine():
			_rechamber()
	# Commit all shot state before callbacks. A presentation callback may swap
	# or unequip the weapon, but the released shot keeps its original context.
	var definition := equipped
	var action := definition.attack_action.duplicate(true) as CombatAction
	_firing = true
	if definition.uses_condition(): condition = maxf(0, condition - definition.condition_wear_per_shot)
	# Bank at most one interval of overshoot so a long frame can owe one extra
	# shot but never a stream of them.
	_shot_cooldown = definition.shot_interval + maxf(minf(_shot_cooldown, 0.0), -definition.shot_interval)
	last_shot = describe_shot(definition, action, definition.condition_damage_scale(condition))
	_persist_item_state()
	dirty = true
	var released_condition := condition
	if is_instance_valid(parent_entity): action.pay_cost(parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent)
	if definition.uses_condition():
		condition_changed.emit(released_condition)
		if released_condition <= 0: jammed.emit()
	fired.emit(action)
	_firing = false
	if definition.uses_ammo() and definition == equipped:
		_emit_ammo()
	return FireResult.FIRED


## Begin a reload. Returns false if there is nothing to reload or no reserve.
func start_reload() -> bool:
	if not _owner_available() or _reloading or _firing: return false
	if equipped == null or not equipped.uses_ammo():
		return false
	if not equipped.validate().is_empty(): return false
	if _state != WeaponState.READY:
		return false
	if is_ammo_full():
		return false
	if get_reserve_ammo() <= 0:
		return false
	_state = WeaponState.RELOADING
	_reload_timer = get_reload_time(equipped)
	reload_started.emit()
	return true


## Interrupt an in-progress reload (e.g. to fire or swap).
func cancel_reload() -> void:
	if _state == WeaponState.RELOADING:
		_state_revision += 1
		_state = WeaponState.READY
		_reload_timer = 0.0


func _complete_reload() -> void:
	if _reloading: return
	if equipped == null or not _owner_available() or not equipped.validate().is_empty():
		_state = WeaponState.READY
		return
	# Inventory emits ammo_changed during removal. A lifecycle change cancels
	# this transfer and refunds the original inventory before touching a new gun.
	_reloading = true
	if equipped.reload_per_round and equipped.has_magazine():
		_complete_round()
		return
	if equipped.has_magazine():
		var need := equipped.magazine_size - magazine_ammo
		var take := mini(need, get_reserve_ammo())
		if take > 0:
			take = _take_reload_ammo(take)
			if take < 0:
				_reloading = false
				return
			magazine_ammo += take
		if not chambered and magazine_ammo > 0:
			magazine_ammo -= 1
			chambered = true
	else:
		if not chambered and get_reserve_ammo() > 0:
			var take := _take_reload_ammo(1)
			if take < 0:
				_reloading = false
				return
			chambered = take > 0
	_state = WeaponState.READY
	_reload_timer = 0.0
	_reloading = false
	_persist_item_state()
	dirty = true
	reload_finished.emit()
	_emit_ammo()


## One step of a per-round reload: chamber first, then fill the magazine one
## round per reload interval until full or out of reserve.
func _complete_round() -> void:
	var take := _take_reload_ammo(1) if get_reserve_ammo() > 0 else 0
	if take < 0:
		_reloading = false
		return
	if take > 0:
		if not chambered:
			chambered = true
		else:
			magazine_ammo += 1
	_persist_item_state()
	dirty = true
	_reloading = false
	if take > 0:
		round_loaded.emit()
		_emit_ammo()
	if take > 0 and not is_ammo_full() and get_reserve_ammo() > 0 and _state == WeaponState.RELOADING:
		_reload_timer += get_reload_time(equipped)
		return
	_state = WeaponState.READY
	_reload_timer = 0.0
	reload_finished.emit()


func _take_reload_ammo(amount:int) -> int:
	var revision := _state_revision
	var source := inventory
	var ammo_type := equipped.ammo_type
	if not is_instance_valid(source):
		var take := mini(amount, _reserve_ammo_fallback)
		_reserve_ammo_fallback -= take
		return take
	var taken := source.remove_ammo(ammo_type, amount)
	if revision != _state_revision:
		if is_instance_valid(source): source.add_ammo(ammo_type, taken)
		return -1
	return taken


## Repair condition by [param amount], clamped to the definition maximum.
func repair(amount: float) -> void:
	if equipped == null or not equipped.uses_condition() or not is_finite(amount) or amount <= 0.0:
		return
	condition = minf(condition + amount, equipped.max_condition)
	_persist_item_state()
	dirty = true
	condition_changed.emit(condition)


## Damage scale from the current condition (1.0 = unaffected).
func get_damage_scale() -> float:
	if equipped == null:
		return 1.0
	return equipped.condition_damage_scale(condition)


## Build the shot's [DamagePacket], scaled by condition. Returns null if there is
## no equipped weapon/action. The controller passes this to [HitPipeline].
func build_shot_packet(offender: String) -> DamagePacket:
	if equipped == null or equipped.attack_action == null:
		return null
	var packet := equipped.attack_action.build_damage_packet(offender, equipped.id)
	var scale := get_damage_scale()
	if not is_equal_approx(scale, 1.0):
		for key in packet.damage_effects:
			packet.damage_effects[key] *= scale
	return packet


func get_dependencies() -> Array[String]:
	return []


func save() -> Dictionary:
	_persist_item_state()
	dirty = false
	return {
		"equipped_id": str(equipped.id) if equipped else str(_pending_weapon_id),
		"equipped_item_ref": str(equipped_item_ref),
		"magazine_ammo": magazine_ammo,
		"chambered": chambered,
		"reserve_ammo": get_reserve_ammo(),
		"condition": condition,
	}


func load_data(data: Dictionary) -> void:
	_state_revision += 1
	magazine_ammo = maxi(0, int(data.get("magazine_ammo", 0)))
	chambered = bool(data.get("chambered", false))
	reserve_ammo = int(data.get("reserve_ammo", 0))
	condition = float(data.get("condition", 0.0))
	var id := StringName(str(data.get("equipped_id", "")))
	equipped_item_ref = StringName(str(data.get("equipped_item_ref", "")))
	_pending_weapon_id = id
	# Keep the live definition only if it still matches the saved id; otherwise
	# the host re-resolves the definition from _pending_weapon_id.
	if equipped != null and equipped.id != id:
		equipped = null
	_state = WeaponState.READY
	_reload_timer = 0.0
	_shot_cooldown = 0.0
	_equip_timer = 0.0
	_normalize_state()
	last_shot = {}
	state_restored.emit()
	_emit_ammo()
	dirty = false


## Weapon id restored from a save that the host should re-equip.
func get_pending_weapon_id() -> StringName:
	return _pending_weapon_id


## Re-resolve the saved weapon id against this entity's equipment/inventory
## items and restore its saved magazine, chamber and condition. Call this after
## [method load_data] and after the entity's [InventoryComponent] has loaded.
## Returns true when a matching weapon item was found (or the live definition
## already matches). Clears the pending id on success.
func try_restore_equipped() -> bool:
	if _pending_weapon_id == &"":
		return false
	if equipped != null and equipped.id == _pending_weapon_id:
		if equipped_item_ref != &"" and is_instance_valid(inventory) and not inventory.has_item(equipped_item_ref):
			unequip()
			return false
		_seed_legacy_reserve(_reserve_ammo_fallback)
		_pending_weapon_id = &""
		_state = WeaponState.READY
		_equip_timer = 0.0
		_shot_cooldown = 0.0
		_normalize_state()
		_persist_item_state()
		dirty = false
		return true
	var item_ref := _find_weapon_item(_pending_weapon_id)
	if item_ref == &"":
		return false
	# Equipping would overwrite the runtime state restored by load_data, so
	# stash it and put it back after the definition is resolved.
	var saved_magazine := magazine_ammo
	var saved_chambered := chambered
	var saved_reserve := _reserve_ammo_fallback
	var saved_condition := condition
	if not equip_from_item(item_ref, false):
		return false
	_seed_legacy_reserve(saved_reserve)
	magazine_ammo = saved_magazine
	chambered = saved_chambered
	reserve_ammo = saved_reserve
	condition = saved_condition
	_state = WeaponState.READY
	_equip_timer = 0.0
	_shot_cooldown = 0.0
	_pending_weapon_id = &""
	_normalize_state()
	_persist_item_state()
	dirty = false
	return true


func _owner_available() -> bool:
	if not is_instance_valid(parent_entity): return true # Standalone component.
	if equipped_item_ref != &"" and (not is_instance_valid(inventory) or not inventory.has_item(equipped_item_ref)): return false
	var vitals := parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent
	return vitals == null or not vitals.is_dead


func _can_pay_action() -> bool:
	var action := equipped.attack_action
	if action.stamina_cost <= 0 and action.mana_cost <= 0: return true
	var vitals := parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent if is_instance_valid(parent_entity) else null
	return action.can_afford(vitals)


func _normalize_state() -> void:
	if not is_finite(condition): condition = 0
	condition = maxf(0, condition)
	if equipped:
		magazine_ammo = clampi(magazine_ammo, 0, maxi(0, equipped.magazine_size))
		condition = minf(condition, maxf(0, equipped.max_condition))
		if not equipped.uses_ammo():
			magazine_ammo = 0
			chambered = false
	elif _pending_weapon_id == &"":
		magazine_ammo = 0
		chambered = false
		condition = 0


func _weapon_item_data(ref:StringName) -> WeaponDataComponent:
	if ref == &"" or not is_instance_valid(SKEntityManager.instance): return null
	var entity := SKEntityManager.instance.get_entity(ref)
	var item := entity.get_node_or_null("ItemComponent") as ItemComponent if entity else null
	return item.get_component("WeaponDataComponent") as WeaponDataComponent if item else null


func _persist_item_state() -> void:
	if equipped == null: return
	var item := _weapon_item_data(equipped_item_ref)
	if item:
		item.runtime_state = {"weapon_id": str(equipped.id), "magazine_ammo": magazine_ammo, "chambered": chambered, "condition": condition}


## Legacy saves stored reserve rounds only on the weapon. Seed the (empty)
## linked inventory stack once so those saves do not lose ammo. New saves already
## carry the stack, so an existing stack wins.
func _seed_legacy_reserve(saved_reserve: int) -> void:
	if saved_reserve <= 0 or inventory == null or equipped == null:
		return
	if not equipped.uses_ammo():
		return
	if inventory.count_ammo(equipped.ammo_type) > 0:
		return
	inventory.add_ammo(equipped.ammo_type, saved_reserve)


## Find an owned item (equipped or carried) whose WeaponDataComponent matches
## [param weapon_id]. Returns &"" when nothing matches.
func _find_weapon_item(weapon_id: StringName) -> StringName:
	if parent_entity == null:
		return &""
	var eq := parent_entity.get_node_or_null("EquipmentComponent") as EquipmentComponent
	if eq:
		for slot: StringName in eq.equipment_slot:
			var ref: Variant = eq.equipment_slot[slot]
			if ref != null and _item_is_weapon(StringName(ref), weapon_id):
				return StringName(ref)
	var inv := inventory
	if inv == null:
		inv = parent_entity.get_node_or_null("InventoryComponent") as InventoryComponent
	if inv:
		for ref: StringName in inv.inventory:
			if _item_is_weapon(ref, weapon_id):
				return ref
	return &""


func _item_is_weapon(item_ref: StringName, weapon_id: StringName) -> bool:
	var manager := SKEntityManager.instance
	if manager == null:
		return false
	var e := manager.get_entity(item_ref)
	if e == null:
		return false
	var ic := e.get_node_or_null("ItemComponent") as ItemComponent
	if ic == null:
		return false
	var wd := ic.get_component("WeaponDataComponent") as WeaponDataComponent
	return wd != null and wd.weapon_definition != null and wd.weapon_definition.id == weapon_id


func gather_debug_info() -> String:
	return """
[b]WeaponComponent[/b]
	Equipped: %s
	State: %s
	Ammo: %d ready (%d mag, chambered=%s) + %d reserve
	Condition: %.1f
""" % [
		equipped.id if equipped else &"(none)",
		WeaponState.keys()[_state],
		get_ready_ammo(), magazine_ammo, chambered, reserve_ammo,
		condition,
	]
