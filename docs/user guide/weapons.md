# Weapons

Skelerealms includes a genre-agnostic weapon layer built on the combat stack. A
post-apocalyptic rifle, a modern pistol, a sci-fi energy weapon, a fantasy bow and
a melee focus all use the same classes and differ by data.

The framework owns weapon state, ammo accounting, hit delivery and the save
contract. The game owns feel: recoil patterns, animation and audio assets, specific
guns, muzzle flashes, tactics and balance.

For the internal layering and save contract, see
[Weapon framework](../architecture/weapon_framework.md).

## Classes

| Class | Role |
|---|---|
| `WeaponDefinition` | `Resource` data: attack action, ammo type, magazine, fire mode, handling, condition, presentation ids, tags. |
| `WeaponComponent` | `SKEntityComponent` runtime state: equip, magazine/chamber/reserve, reload, condition, save/load, restore. |
| `WeaponController` | Player input: trigger, fire modes, ADS, recoil, spread, `resolve_shot()`. |
| `WeaponPuppetBridge` | Scene glue: muzzle transform, shooter physics exclusions, hitscan, animation/audio signals. |
| `WeaponCombatModule` | NPC decision module: reload/fire, line-of-sight gating, suppression. |
| `WeaponDataComponent` | Item bridge: marks an inventory/equipment item as a weapon and carries its definition. |
| `LootDropComponent` | Drops a loot table and carried inventory once on death. |

## Shot path

```text
WeaponDefinition (data)
        |
        v
WeaponComponent (state)  --fired-->  WeaponController (player)
        |                                  |
        |                                  v
        |                          WeaponPuppetBridge (muzzle, exclusions,
        |                                  animation/audio, resolve_shot)
        |
        +----------------------> WeaponCombatModule (NPC decisions)
                                           |
                                           v
                                      HitPipeline (damage, block, parry,
                                      resistances, poise) -> DamageableComponent
```

Firing and hit delivery are separate. `try_fire()`/`pull_trigger()` consume state
and emit signals; the consumer resolves the shot with a physics space and muzzle
transform. This keeps weapons testable headless and independent of any puppet.

## Define a weapon

Create a `WeaponDefinition` resource (`.tres`) and fill in:

| Group | Field | Notes |
|---|---|---|
| Identity | `id` | Unique `StringName`, used by saves and item resolution. |
| | `display_name` | UI label. |
| | `weapon_class` | Free-form tag: `firearm`, `energy`, `bow`, `melee`, `spell_focus`, `thrown`, or your own. |
| Action | `attack_action` | `CombatAction` resource: damage, range, crit, tags. |
| Ammo | `ammo_type` | Ammo stack key, e.g. `556`, `9mm`, `cell`, `arrow`. Empty means no ammo. |
| | `magazine_size` | Rounds in the magazine, not counting the chambered round. `0` means single-shot. |
| | `reload_time` | Seconds per reload (per round with `reload_per_round`). The owner's `reload_speed` perk stat divides it. |
| | `ammo_per_shot` | Rounds a shot consumes (energy weapons, double-barrel volleys). A shot needs this many ready rounds. |
| | `reload_per_round` | Shell-by-shell loading (tube shotguns, revolvers): one round per `reload_time` until full or out; a shot with a round chambered interrupts it. |
| Fire mode | `fire_mode` | `SINGLE`, `SEMI_AUTO`, `FULL_AUTO`, `BURST`. |
| | `shot_interval` | Seconds between shots. Held automatic fire keeps this rate at any frame rate (several shots can release in one long frame). |
| | `burst_count` | Shots per burst. |
| Handling | `spread`, `ads_spread` | Degrees, hip and aimed. |
| | `recoil` | Game-side impulse; the controller accumulates it into spread. A shot's own kick only widens the shots after it. |
| Range | `falloff_start`, `falloff_end` | Damage falls off linearly between these distances. `falloff_end = 0` disables. |
| | `falloff_min_multiplier` | Damage multiplier at and beyond `falloff_end`. |
| | `pellets_per_shot` | Rays per shot (shotguns). Each pellet rolls its own spread and deals the action's full damage; one round is consumed per shot. |
| | `ads_time`, `equip_time` | Seconds. |
| | `ads_fov_multiplier` | Field of view while fully aimed, as a fraction of the base (default 0.7; scopes ~0.3). Read by `FPSPlayerPuppet`. |
| Condition | `max_condition` | `0` disables durability. |
| | `condition_wear_per_shot` | Condition lost per shot. |
| | `condition_min_damage_multiplier` | Damage scale at zero condition. |
| Presentation | `fire_animation`, `fire_sound` | Ids emitted as signals. |
| | `reload_animation`, `reload_sound` | Ids emitted on reload start. |
| | `empty_animation`, `empty_sound` | Ids emitted on dry fire. |
| Meta | `two_handed`, `attachment_slots`, `tags` | Game-side metadata. |

`WeaponDefinition.validate()` returns a list of issues such as `missing_id`,
`missing_attack_action` or `negative_magazine_size`.

Example (GDScript, for tests or runtime generation):

```gdscript
var action := CombatAction.new()
action.id = &"rifle_shot"
action.action_type = CombatAction.ActionType.RANGED
action.base_damage = {&"ballistic": 18.0}
action.hitscan_range = 120.0

var rifle := WeaponDefinition.new()
rifle.id = &"service_rifle"
rifle.display_name = "Service Rifle"
rifle.weapon_class = &"firearm"
rifle.attack_action = action
rifle.ammo_type = &"556"
rifle.magazine_size = 30
rifle.reload_time = 2.2
rifle.fire_mode = WeaponDefinition.FireMode.SEMI_AUTO
rifle.shot_interval = 0.12
```

## Ammo model

`WeaponDefinition.ammo_type` selects an ammo stack. Stacks are owned by
`InventoryComponent`, not by individual weapons:

```gdscript
inventory.add_ammo(&"556", 120)     # add rounds
inventory.count_ammo(&"556")        # 120
inventory.has_ammo(&"556", 30)      # true
inventory.remove_ammo(&"556", 10)   # returns how many were removed
inventory.ammo_capacity = {&"556": 210}  # optional carry limit per type
inventory.ammo_space(&"556")        # rounds that still fit
```

With an `ammo_capacity` entry, `add_ammo` accepts only what fits and returns
the amount taken; `transfer_ammo_to` stays all-or-nothing.

The magazine model has three cases:

- **Magazine weapon** (`magazine_size > 0`): the magazine holds rounds and one
  round is chambered (the "+1"). Firing consumes the chambered round and chambers
  the next. A tactical reload keeps the chambered round.
- **Single-shot** (`magazine_size == 0`, ammo type set): reload chambers one round
  straight from the reserve. Bows, muskets and revolvers use this.
- **Ammo-less** (`ammo_type` empty): melee, spell focuses and thrown weapons ignore
  ammo state.

`WeaponComponent` auto-links a sibling `InventoryComponent` in `_ready()`. You can
pin one explicitly:

```gdscript
weapon.link_inventory(inventory)
```

When linked, `weapon.get_reserve_ammo()` reads the inventory stack. `reserve_ammo`
is a property that reads the same authoritative value; assigning it updates only the
standalone fallback used by creatures and tests. Reloads remove rounds from the
inventory stack, so UI, loot and weapons never disagree about carried ammo.

Useful methods:

| Method | Purpose |
|---|---|
| `equip_weapon(definition, loaded := true)` | Equip data. `loaded` fills the magazine and chambers a round. |
| `equip_from_item(item_ref, loaded := true)` | Equip the definition carried by an item's `WeaponDataComponent`. |
| `unequip()` | Clear the equipped weapon and pending save id. |
| `try_fire()` | Attempt a shot; returns `FireResult`. |
| `can_fire()` | Whether a shot is currently allowed. |
| `start_reload()`, `cancel_reload()` | Reload lifecycle. |
| `get_ready_ammo()`, `get_reserve_ammo()`, `get_total_ammo()` | Ammo queries. |
| `unload()` | Return the magazine and chambered round to the inventory (what does not fit stays in the gun). |
| `ammo_changed(ready, reserve)` | Signal for HUDs: fire, reload, unload, equip, load and pickups of the equipped type. |
| `round_loaded` | Signal for each round of a per-round reload. |
| `repair(amount)`, `get_damage_scale()` | Condition helpers. |

## Player setup

1. Add a `WeaponComponent` to the player entity.
2. Add a `WeaponController` node and a `WeaponPuppetBridge` node to the puppet.
3. Point the bridge at a muzzle `Node3D` and the puppet's collision body.
4. Map input to the controller, then resolve hits when the controller fires.

```gdscript
@export var entity: SKEntity
@onready var weapon: WeaponComponent = entity.get_component("WeaponComponent")
@onready var controller: WeaponController = $WeaponController
@onready var bridge: WeaponPuppetBridge = $WeaponPuppetBridge

func _ready() -> void:
    controller.setup(weapon)
    bridge.setup(controller, $Muzzle, self)
    controller.shot_fired.connect(_on_shot_fired)

func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("fire"):
        controller.pull_trigger()
    elif event.is_action_released("fire"):
        controller.release_trigger()
    elif event.is_action_pressed("aim"):
        controller.set_aiming(true)
    elif event.is_action_released("aim"):
        controller.set_aiming(false)
    elif event.is_action_pressed("reload"):
        weapon.start_reload()

func _on_shot_fired(_action: CombatAction) -> void:
    bridge.resolve_shot(get_world_3d().direct_space_state)
```

The bridge emits presentation signals and feeds the muzzle transform plus shooter
RIDs into `WeaponController.resolve_shot()`. Do not call `resolve_shot()` inside
`try_fire()`: the shot is already consumed and the controller applies spread and
condition scaling at resolution time.

### Trigger feel

`WeaponController` exports:

| Export | Default | Purpose |
|---|---|---|
| `auto_reload` | `true` | A dry pull starts a reload. |
| `recoil_recovery_rate` | `6.0` | Recoil units recovered per second. |
| `max_recoil` | `10.0` | Cap on accumulated recoil spread (degrees). `0` disables. |
| `trigger_buffer_time` | `0.1` | A semi/single pull this close to the end of the shot interval fires as soon as it can instead of being dropped. `0` disables. |
| `interrupt_reload_to_fire` | `false` | Pulling during a reload with a round chambered cancels the reload and fires. |

Automatic and burst fire that runs dry clicks once (`dry_fire`), auto-reloads and
ends the hold; the player pulls again to resume. A burst never continues across a
reload. Set `controller.rng` to a seeded `RandomNumberGenerator` for deterministic
spread in replays and tests.

### Impacts

`resolve_shot()` stores one dictionary per ray in `controller.last_impacts` and
emits `shot_impacted(impact)` for each ray that struck something, target or wall:
`{result, hit, position, normal, collider, distance, pellet}`. Use it for decals,
impact particles and hit markers (`result == LANDED`). Range falloff and condition
scaling are applied per ray. `WeaponController.resolve_shot_rays()` is the static
form for custom shooters.

### What stops a shot

`HitPipeline.resolve_hitscan()` (and `CombatProjectile`) ignore colliders that
should not absorb a bullet: areas that are neither hurtboxes nor damageable
(triggers, perception volumes, interaction zones), the shooter's own hurtboxes,
and physics bodies with no `damage()` method that own hurtboxes (so hurtboxes
inside a puppet's movement capsule are reachable). Walls and other bodies still
stop the ray. `resolve_hitscan()` also takes an optional `collision_mask`.

Muzzle convention: the bridge aims along the muzzle marker's local `-Z`. Point the
marker forward.

## NPC setup

Add a `WeaponComponent` and a `WeaponCombatModule` (an `AIModule`) to the NPC. The
module makes decisions; the game resolves the shot:

```gdscript
module.request_shot.connect(_on_npc_shot)
module.line_of_sight_blocked.connect(_on_npc_los_blocked)

func _on_npc_shot(action: CombatAction, target_ref: StringName) -> void:
    # Resolve from the NPC's muzzle toward target_ref through HitPipeline,
    # excluding the shooter (and the target, if desired).
    pass

func _on_npc_los_blocked(target_ref: StringName) -> void:
    # Optional: seek cover, reposition, or alert squad members.
    pass
```

Call `module.resolve_shot(space, muzzle, direction, exclusions)` from the
`request_shot` handler to resolve with the weapon's pellets, condition and falloff
plus NPC inaccuracy; it fills `module.last_impacts` like the player controller.
`FULL_AUTO` weapons fire `auto_burst_shots` per decision and `BURST` weapons their
`burst_count`, released at the weapon's `shot_interval`. A dead target, combat
ending or suppression cuts a burst short.

Module exports:

| Export | Default | Purpose |
|---|---|---|
| `decision_interval` | `0.3` | Seconds between decisions. |
| `engage_range` | `60.0` | Maximum engagement distance. |
| `require_line_of_sight` | `true` | Raycast before firing; blocked shots emit `line_of_sight_blocked`. |
| `los_from_height`, `los_to_height` | `1.5`, `1.2` | Ray heights above entity positions. |
| `los_collision_mask` | all layers | What counts as cover. |
| `suppression_decay` | `1.0` | Suppression lost per second, including outside combat. |
| `suppression_hold_threshold` | `1.0` | At or above this value the NPC holds fire. `0` disables the hold. |
| `auto_burst_shots` | `3` | Shots per decision for `FULL_AUTO` weapons. |
| `accuracy_spread_multiplier` | `1.5` | Multiplier on hip spread in `resolve_shot()`. |
| `suppression_spread` | `2.0` | Extra spread (degrees) per unit of suppression. |
| `shot_collision_mask` | all layers | Layers `resolve_shot()` rays can hit. |

Raise suppression from nearby fire or scripted events:

```gdscript
module.add_suppression(1.5)
```

The module reloads when empty, gates fire on line of sight, excludes the shooter's
and target's own collision bodies from the ray, and spends no ammo on a blocked shot.

## Item setup

To make a weapon an inventory and equipment item:

1. Create an item entity with an `ItemComponent`.
2. Add `EquippableDataComponent` and set `valid_slots` (for example `[&"hand"]`).
3. Add `WeaponDataComponent` as a child of `ItemComponent` and assign the
   `WeaponDefinition`.
4. Add the item to the entity's inventory/equipment as usual.

`WeaponComponent.equip_from_item(item_ref)` resolves the item and equips its
definition. `try_restore_equipped()` uses the same item data during save restore.

## Presentation hooks

The framework does not know about `AnimationPlayer`, audio buses or muzzle-flash
scenes. `WeaponDefinition` carries ids and `WeaponPuppetBridge` turns them into
signals:

| Signal | When |
|---|---|
| `animation_requested(animation)` | Shot fired, dry fire, or reload started when the id is non-empty. |
| `sound_requested(sound)` | Same events for sound ids. |
| `shot_resolved(result)` | After a hitscan resolution, including misses. |

Bind those signals to your animation state machine and audio player. Default
animation ids are `fire`, `reload` and `empty`; set them to empty to opt out. Sound
ids default to empty because every game has its own audio assets.

## Multi-projectile hitscan

Set `WeaponDefinition.projectile_offsets` to a `PackedVector2Array` to fire
several hitscan rays in one shot. Each vector gives the horizontal and
vertical slope around the aimed direction. `Vector2.ZERO` is a center ray.
For example, `Vector2(0.1, 0)` places a ray about one metre to the right at ten
metres forward. An empty array keeps the default single-ray behavior.

Set the attack's damage per projectile. Firing spends ammunition, applies
action costs and condition wear, and emits the shot signal once. The
controller applies aim spread once to the shared direction. Each ray
uses the normal collision, defense, and damage rules. The volley traces all
rays before applying damage. The returned result
reports the strongest outcome in this order: landed, blocked, parried,
invincible, missed. Definitions accept up to 64 finite offsets.

If you drive a `WeaponComponent` directly, pass the released `last_shot`
data to `HitPipeline.resolve_hitscan_pattern()`. The pattern is captured when
the weapon fires. A later change to the equipped definition cannot alter
that shot. Aeternum's shotgun uses this path for six rays per shell.

## Condition and damage

Condition scales damage between `1.0` at full condition and
`condition_min_damage_multiplier` at zero. `WeaponController.resolve_shot()` passes
the scale into `HitPipeline`; `build_shot_packet()` applies the same scale to a
packet you build yourself.

- Wear is applied per shot.
- At zero condition the weapon cannot fire and emits `jammed` on the shot that
  reaches zero.
- `repair(amount)` restores condition up to `max_condition`.
- Set `max_condition = 0.0` to disable durability entirely.

## Saving and restoring

`WeaponComponent.save()` writes the equipped id, magazine, chamber, reserve and
condition. `load_data()` restores the runtime state. The equipped definition itself
is resolved from the entity's items after the save is applied:

```gdscript
weapon.load_data(saved_weapon)

# After the entity's InventoryComponent and EquipmentComponent have loaded:
if not weapon.try_restore_equipped():
    # The saved weapon item is gone; the player is unarmed.
    pass
```

`try_restore_equipped()` searches equipment slots first, then the inventory, matches
`WeaponDataComponent.weapon_definition.id`, restores the saved runtime state and
clears the pending id. It returns `false` when no matching item exists.

Legacy saves that stored reserve ammo only on the weapon seed the linked inventory
stack once; an existing stack wins. Call restore after inventory load so a later
inventory load cannot clear the migration.

Unequipping clears the pending id, so saving after an intentional unequip does not
silently restore the weapon.

## Death loot

Add a `LootDropComponent` to an actor with a `VitalsComponent`:

- Put an `SKLootTable` under the component (or point `loot_table_path` at one).
- On death it rolls once, spawns resolved item entities at the corpse, and drops
  carried inventory items when `drop_inventory` is true.
- Currency results from the loot table are emitted through
  `loot_dropped(items, currencies)` for the game to turn into pickups. Carried
  inventory currencies stay on the entity.
- `_dropped` is saved, so a restored corpse never re-rolls loot.

## Genre examples

| Genre | Definition |
|---|---|
| Post-apocalyptic | `weapon_class=&"firearm"`, `ammo_type=&"556"`, mag 30, semi/auto, condition wear. |
| Modern | `weapon_class=&"firearm"`, `ammo_type=&"9mm"`, mag 17, semi, low spread, attachments. |
| Sci-fi | `weapon_class=&"energy"`, `ammo_type=&"cell"`, mag 20, auto, elemental damage tags. |
| Fantasy bow | `weapon_class=&"bow"`, `ammo_type=&"arrow"`, `magazine_size=0` (single-shot). |
| Fantasy melee | `weapon_class=&"melee"`, `ammo_type=&""`, `MELEE` action. |
| Spell focus | `weapon_class=&"spell_focus"`, no ammo, `SPELL` action. |

## Pitfalls

- **Validate authored data.** `equip_weapon()` rejects invalid actions, nonfinite
  handling values and negative costs/timers. `UNAVAILABLE` also rejects a dead
  owner, unaffordable action or recursive shot. A successful shot pays its action
  cost once. Existing `FireResult` numeric values are unchanged.
- **Per-item state.** Magazine, chamber and condition follow an inventory item
  through swaps, drops, trades and saves. Re-equipping the same item is
  idempotent. `loaded` initializes only a new item's ammunition; repeated equips
  no longer replenish or repair it. Reserve rounds stay in the owner's inventory.
- **Callbacks.** Shot context is captured before callbacks; swapping/unequipping
  during a callback cannot substitute the next weapon's damage. Reloads refund
  the original inventory if callbacks change the gun or its ownership. Prefer
  `queue_free()` when destroying scene objects from a callback.
- **Input lifecycle.** `reset_transient()` cancels trigger, ADS and recoil state.
  Relink/equip/unequip/load/death reset it automatically; call it on focus loss
  and game-managed pauses. Burst pulls remain latched until release.

- **Ownership.** `equip_from_item()` validates the linked inventory. Item-backed
  weapons remember `equipped_item_ref` and unequip when the item is removed.
  Direct `equip_weapon(definition)` remains appropriate for natural/data-only
  weapons. After load, restore the inventory before resolving an item-backed weapon.
- **Projectiles.** Custom controllers may use `CombatProjectile` for physical
  arrows/bolts instead of `resolve_shot()` hitscan delivery; see [combat](combat.md).
- **Resolve after firing.** Connect to `shot_fired`; do not resolve inside
  `WeaponComponent.try_fire()`.
- **Exclude the shooter.** `WeaponPuppetBridge.get_exclusions()` does this for the
  player bridge. Custom NPC resolution should exclude the shooter's RIDs.
- **One owner for ammo.** When an inventory is linked, use `add_ammo()`/inventory
  methods. Assigning `reserve_ammo` only updates the fallback counter.
- **Restore order.** Call `try_restore_equipped()` after items and inventories have
  loaded. `ItemComponent` persists `WeaponDataComponent.runtime_state` under its
  optional `weapon_runtime` key; old snapshots without it remain readable.
- **Muzzle orientation.** The bridge fires along the muzzle's `-Z`.
- **Burst count.** `burst_count` must be at least 1; `validate()` reports invalid
  definitions.
- **Controller reuse.** `WeaponController.setup()` disconnects the previous weapon
  component, but one controller should still drive one shooter at a time.

## Tests

`tests/test_weapons.gd` covers definitions, equip/ammo, reloads, condition,
controller fire modes, the puppet bridge, inventory ammo stacks, NPC LOS and
suppression, death loot and the full save/restore loop. See
[tests/README.md](../../tests/README.md) for commands and current counts.
`tests/test_post_apoc_production.gd` adds callback/lifecycle, per-item persistence,
malformed-data, ammo rollback, survival, drop-physics and legacy-loot regressions.
