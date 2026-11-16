# Weapon framework (Milestone 2, genre-agnostic)

A reusable weapon layer built on the existing combat stack, designed so the
post-apoc, sci-fi, fantasy and modern templates all consume the **same**
interfaces and differ only by data. Nothing here is Cumberland- or genre-specific.

## Layering

```
WeaponDefinition (Resource, data)
        │  attack_action ──────────────► CombatAction (damage/timing/range/crit)
        ▼
WeaponComponent (SKEntityComponent, runtime state)
   equip · magazine + chambered ammo · reserve · reload state machine
   fire gating · condition/durability · save/load
        │  fired(action) / build_shot_packet()
        ├───────────────► WeaponController (player input: trigger/fire-mode/ADS/recoil/spread)
        └───────────────► WeaponCombatModule (NPC AI: reload/fire decisions)
                                   │  resolve_shot() / request_shot
                                   ▼
                          HitPipeline (i-frames · block · parry · resistances ·
                          regions · poise/stagger) → DamageableComponent
```

The framework owns **weapon state and the damage interface**; the game owns
**feel and content** (recoil patterns, animations, audio, specific guns, tactics).

## Files

| Class | File | Role |
|---|---|---|
| `WeaponDefinition` | `scripts/weapons/weapon_definition.gd` | Data: class tag, attack action, ammo, fire mode, handling, condition, attachments. |
| `WeaponComponent` | `scripts/weapons/weapon_component.gd` | Runtime state: equip, magazine/chamber/reserve, reload, fire gating, condition, save/load. |
| `WeaponController` | `scripts/weapons/weapon_controller.gd` | Player input: single/semi/auto/burst, ADS, recoil, spread, `resolve_shot()`. |
| `WeaponCombatModule` | `scripts/ai/Modules/weapon_combat_module.gd` | NPC AI: reload when empty, fire when ready + in range, `request_shot` hook. |
| `WeaponDataComponent` | `scripts/data/ItemDataComponents/weapon_data_component.gd` | Item bridge: an inventory/equipment item carrying a `WeaponDefinition`. |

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

`reserve_ammo` is an abstract count for now; wiring it to quantity-based ammo
stacks in `InventoryComponent` is the next inventory increment.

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
`setup(weapon_component)`. Map input to `pull_trigger()/release_trigger()/set_aiming()`.
On `shot_fired`, call `resolve_shot(space_state, muzzle_pos, muzzle_dir, exclude)`
from the puppet's muzzle. Hook `shot_fired`/`reload_started`/`aim_changed` for
animation and audio.

**NPC:** add a `WeaponComponent` + `WeaponCombatModule` (an `AIModule`). The module
reloads/fires during combat and emits `request_shot(action, target_ref)`; the
puppet resolves aim/LOS and the hit. Cover, suppression and squad tactics layer on
top of that hook in the game.

**Item:** give the item an `ItemComponent` with `EquippableDataComponent` (slots)
and `WeaponDataComponent` (definition). `WeaponComponent.equip_from_item()` bridges
equipment → weapon.

## Tests

`tests/test_weapons.gd` — 41 tests covering definition helpers/validation, equip
and ammo model, fire gating (cooldown/empty/broken/equipping/reloading), reload
(from empty, tactical, single-shot, guards, cancel), condition wear/repair/damage
scaling, save/load, the item bridge, controller fire modes/ADS/recoil/spread, NPC
fire/reload/range/combat decisions, and condition-scaled damage through
`HitPipeline`.

## Next increments (toward the Milestone 2 exit criteria)

The exit criteria is a playable loop: *player + 3 NPCs fight, reload, take damage,
die, drop loot, and restore from a save.* Remaining work, in order:
1. Puppet muzzle/animation/audio hooks wired to `shot_fired`/`resolve_shot`.
2. Quantity-based ammo stacks in `InventoryComponent`, backing `reserve_ammo`.
3. NPC line-of-sight / cover / suppression on top of `request_shot`.
4. Loot drop on death + save/restore of weapon state across the loop.
