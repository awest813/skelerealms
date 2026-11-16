# Weapon framework (Milestone 2, genre-agnostic)

A reusable weapon layer built on the existing combat stack, designed so the
post-apoc, sci-fi, fantasy and modern templates all consume the **same**
interfaces and differ only by data. Nothing here is Cumberland- or genre-specific.

For the task-oriented integration guide, see
[Weapons](../user%20guide/weapons.md).

## Layering

```
WeaponDefinition (Resource, data)
        │  attack_action ──────────────► CombatAction (damage/timing/range/crit)
        ▼
WeaponComponent (SKEntityComponent, runtime state)
   equip · magazine + chambered ammo · reserve · reload state machine
   fire gating · condition/durability · save/load · restore-from-item
        │  fired(action) / build_shot_packet()
        ├───────────────► WeaponController (player input: trigger/fire-mode/ADS/recoil/spread)
        │                        │  shot_fired / resolve_shot
        │                        ▼
        │                 WeaponPuppetBridge (muzzle · physics exclusions ·
        │                        animation/audio presentation hooks)
        └───────────────► WeaponCombatModule (NPC AI: reload/fire decisions)
                                   │  LOS/cover raycast · suppression state
                                   │  request_shot / line_of_sight_blocked
                                   ▼
                          HitPipeline (i-frames · block · parry · resistances ·
                          regions · poise/stagger) → DamageableComponent
```

`InventoryComponent` owns quantity-based ammo stacks; `WeaponComponent` reads and
consumes them through `get_reserve_ammo()` when an inventory is linked.
`LootDropComponent` closes the loop: death drops the loot table and carried
inventory, and the dropped-flag is saved.

The framework owns **weapon state, ammo accounting, hit delivery and the save
contract**; the game owns **feel and content** (recoil patterns, animation and
audio assets, specific guns, tactics, currency pickups).

## Files

| Class | File | Role |
|---|---|---|
| `WeaponDefinition` | `scripts/weapons/weapon_definition.gd` | Data: class tag, attack action, ammo, fire mode, handling, condition, presentation ids, attachments. |
| `WeaponComponent` | `scripts/weapons/weapon_component.gd` | Runtime state: equip, magazine/chamber/reserve, reload, fire gating, condition, save/load, restore. |
| `WeaponController` | `scripts/weapons/weapon_controller.gd` | Player input: single/semi/auto/burst, ADS, recoil, spread, `resolve_shot()`. |
| `WeaponPuppetBridge` | `scripts/weapons/weapon_puppet_bridge.gd` | Scene glue: muzzle transform, shooter exclusions, `resolve_shot()`, animation/audio signals. |
| `WeaponCombatModule` | `scripts/ai/Modules/weapon_combat_module.gd` | NPC AI: reload when empty, fire when ready/in range, LOS/cover raycast, suppression. |
| `WeaponDataComponent` | `scripts/data/ItemDataComponents/weapon_data_component.gd` | Item bridge: an inventory/equipment item carrying a `WeaponDefinition`. |
| `LootDropComponent` | `scripts/components/loot_drop_component.gd` | Death drop: rolls an `SKLootTable`, drops the inventory, persists the dropped flag. |

`HitPipeline.resolve_hit` / `resolve_hitscan` gained an optional trailing
`damage_scale: float = 1.0` (backward compatible) so condition-scaled weapon
damage flows through the existing pipeline.

## Ammunition model

- `ammo_type == &""` → no ammo (melee, spell focus).
- `magazine_size > 0` → detachable magazine **plus one chambered round** (the
  "+1"). Firing consumes the chambered round and chambers the next from the mag.
  A tactical reload keeps the chambered round.
- `magazine_size == 0` with ammo → single-shot (bow, musket): chambers straight
  from the reserve on reload.

Reserve ammo is quantity-based:

```gdscript
inventory.add_ammo(&"556", 60)      # stack by ammo type
inventory.count_ammo(&"556")        # 60
weapon.add_ammo(30)                 # adds to the equipped weapon's ammo_type
weapon.get_reserve_ammo()           # reads the linked inventory stack
```

`WeaponComponent` auto-links a sibling `InventoryComponent` in `_ready()`, or
`link_inventory()` pins one explicitly. With no inventory it falls back to the
standalone `reserve_ammo` counter (useful for creatures and tests). `reserve_ammo`
is a property: reading it always returns the authoritative value for the linked
inventory, while assigning it updates the fallback only. Reloads remove rounds
from the stack, so UI, loot and weapons never disagree about carried ammo.

## Presentation hooks

`WeaponDefinition` carries genre-neutral ids — `fire_animation`, `fire_sound`,
`reload_animation`, `reload_sound`, `empty_animation`, `empty_sound`. Empty ids
skip the hook. `WeaponPuppetBridge` turns them into `animation_requested` and
`sound_requested` signals for `shot_fired`, dry fire and reload start, and
supplies the muzzle transform and collision exclusions used by `resolve_shot()`.
Audio buses, animation libraries and muzzle flash scenes stay in the game repo.

## NPC line of sight, cover and suppression

`WeaponCombatModule` raycasts from the NPC's chest to the target before firing
when `require_line_of_sight` is on. Walls and props on `los_collision_mask` block
the shot, no ammo is spent, and `line_of_sight_blocked(target_ref)` fires so the
game can seek cover or reposition. The NPC's and target's own collision bodies are
excluded automatically.

Suppression is a public float: `add_suppression(amount)` raises it (e.g. from
nearby bullets), it decays at `suppression_decay` per second even out of combat,
and at `suppression_hold_threshold` the NPC holds fire. Both are plain data, so a
game can tune or replace the behaviour without touching the framework.

## Death loot and save/restore

`LootDropComponent` rolls an `SKLootTable` (child or `loot_table_path`) once on
`VitalsComponent.dies`, spawns resolved item scenes at the corpse, and drops the
entity's `InventoryComponent` items. Currency results are emitted for the game to
turn into pickups; carried inventory currencies stay on the entity. `_dropped` is
saved, so a restored corpse never re-rolls loot.

`WeaponComponent.save()` writes the equipped id, magazine, chamber, reserve and
condition. After `load_data()`, call `try_restore_equipped()` once the entity's
inventory has loaded: it resolves the weapon from the entity's equipment slots or
inventory through `WeaponDataComponent`, restores the saved runtime state, clears
the pending id, and returns false when the matching item is gone. Legacy saves
that kept reserve rounds only on the weapon seed the inventory stack once (an
existing stack wins). Combined with the existing component save contract this
restores the whole loop: health, ammo stacks, weapon condition, equipped weapon
and loot-dropped state.

## How each genre plugs in (data only)

| Genre | Example `WeaponDefinition` |
|---|---|
| Post-apoc | `weapon_class=&"firearm"`, `ammo_type=&"556"`, mag 30, semi/auto, condition wear. |
| Modern | `weapon_class=&"firearm"`, `ammo_type=&"9mm"`, mag 15, semi, low spread, attachments. |
| Sci-fi | `weapon_class=&"energy"`, `ammo_type=&"cell"`, mag 20, auto, `damage_category=&"elemental"`. |
| Fantasy | `weapon_class=&"bow"`, `ammo_type=&"arrow"`, mag 0 (single-shot), or `&"melee"` with no ammo; spells via `attack_action.action_type=SPELL`. |

## Integration

**Player:** add a `WeaponComponent` to the player entity; equip via
`equip_weapon(def)` or `equip_from_item(item_ref)`. Add a `WeaponController`,
`setup(weapon_component)`, and map input to
`pull_trigger()/release_trigger()/set_aiming()`. Add a `WeaponPuppetBridge` with
the controller, a muzzle `Node3D` and the puppet body; call `resolve_shot()` on
`shot_fired` and bind `animation_requested`/`sound_requested` to the game's
animation and audio systems.

**NPC:** add a `WeaponComponent` + `WeaponCombatModule` (an `AIModule`). The module
reloads/fires during combat, gates on LOS, tracks suppression, and emits
`request_shot(action, target_ref)`; the puppet resolves aim and the hit. Squad
tactics, cover selection and suppression sources layer on top of those hooks.

**Item:** give the item an `ItemComponent` with `EquippableDataComponent` (slots)
and `WeaponDataComponent` (definition). `WeaponComponent.equip_from_item()` bridges
equipment → weapon; `try_restore_equipped()` bridges a save back to the item.

## Tests

`tests/test_weapons.gd` — **63 tests** covering definition helpers/validation,
equip and ammo model, fire gating (cooldown/empty/broken/equipping/reloading),
reload (from empty, tactical, single-shot, guards, cancel), condition wear/repair/
damage scaling, save/load and restore-from-item (including legacy reserve
migration and the reserve property), unequip save semantics, the item bridge,
controller fire modes (incl. single-round burst and component re-linking), ADS/
recoil/spread, the puppet bridge (muzzle, exclusions, presentation, hitscan),
inventory ammo stacks and transfer, NPC fire/reload/range decisions, LOS/cover
blocking, suppression hold/decay, loot drop on death (once) and its saved flag,
condition-scaled damage through `HitPipeline`, and a full combat-loop
save/restore.
