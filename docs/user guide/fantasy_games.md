# Building a fantasy RPG

Skelerealms supplies reusable RPG systems. Your game supplies the setting,
spells, enemies, animations, art and balance. Start with the [quick start](quick_start.md),
then build a small playable village and dungeon before expanding the world.

The bundled [Ashen Ward example](../../example/FANTASY_README.md) provides a
playable starting point: sword, bow, ember spell, blocking, pursuing enemies,
loot, two streamed rooms and disk save/load. Run `res://fantasy.tscn` in the
prepared example host. Its automated tests cover 1,000 room transitions and
500 changed actors; extend those checks to your game's content and scale.

## Melee, bows and magic

| Gameplay | Framework starting point | Game responsibilities |
|---|---|---|
| Sword, axe or claws | `CombatAction`, `CombatStateMachine`, `SKHitbox`, `SKHurtbox`, `HitPipeline` | Animations, attack windows, reach and balance |
| Bow | `WeaponDefinition` with `ammo_type` set to your arrow ID and `magazine_size = 0`; `CombatProjectile` for flight | Draw/charge input, arrow visuals, speed/gravity and presentation |
| Staff or wand | Ammo-free `WeaponDefinition` for ordinary combat actions; `SpellHand` for custom magic | Spell behavior, costs, targeting and presentation |
| Buffs, curses and potions | `EffectsComponent`, `StatusEffectHost` | Registered effect definitions, durations and stacking rules |
| Enemy behavior | `NPCComponent` and replaceable AI modules | Combat styles, attack selection and encounters |

The bow ammunition model is reusable, but the weapon controller's ranged
delivery is hitscan. Use `CombatProjectile` when a shot needs travel time; the
Ashen Ward bow demonstrates physical arrows. See [combat](combat.md),
[weapons](weapons.md) and [persistent status effects](status_effects.md).

## Author spells and status effects

In **Content Browser**, choose **New Record → Status Effect**. The new
effect changes health, moxie, or will at a rate per second for its
**Duration**. Positive amounts restore the vital. Negative amounts
drain it. Save the effect and click **Register Effect** in the browser to
add its name to the project's startup registry.

Choose **New Record → Spell**. In the Inspector, use **Spell Effects**
to add registered effects. Enter an ID directly for effects registered
by game scripts. **Self** applies the effects to the caster. **Aimed**
applies them to the first body hit within **Reach**. An attempted cast
spends **Will Cost** before an aimed hit is resolved.

Load the saved spell into a `SpellHand` with `load_spell()`. Set the hand's
`entity` to the caster and connect the cast input to `cast_spell()`. Actors
receiving effects need an `EffectsComponent`. Use a `VitalsComponent` for
will costs and vital changes.

## Custom spell lifecycle

Place a `SpellHand` beneath the actor's hand, staff socket or other `Node3D`.
Set its `entity` to the casting actor's persistent `SKEntity` when your spell
needs access to components. Connect your own input to `cast_spell()`,
`hold_spell(delta)` and `release_spell()`.

`load_spell(resource)` duplicates the resource for that hand and calls `reset()`.
`cast_spell()` calls `reset()` again before `on_spell_cast()`. The hand forwards
`_process` and `_physics_process` to the spell's `process` and `physics_process`
callbacks while loaded. Held callbacks still require game input; loading a
spell does not press or release a trigger. Avoid forwarding frame callbacks a
second time from your controller.

Replacing or unloading a spell detaches its old `_caster`. It does not call
`on_spell_released()` automatically; release an active cast and clean up its
game-owned effects before swapping. Spells own their cost, cooldown and spawned
object cleanup. `SpellHand` does not automatically save an active cast.

For a custom `Spell` subclass, ray and area helpers return physics query
results:

```gdscript
extends Spell

func on_spell_cast() -> void:
    var hand := _caster
    if not is_instance_valid(hand):
        return
    var hit := await _raycast(
        hand.global_position, -hand.global_basis.z, 20.0, true
    )
    if hit.is_empty():
        return
    # Resolve the collider to your target, check costs, and deliver the
    # CombatAction through HitPipeline or apply a registered status effect.
```

Both helpers wait for a physics frame and return empty results if the caster
is unloaded or freed during that wait. Ray direction is normalized so `distance`
is the world-space range. Area queries have a maximum of 32 collision results;
multiple colliders can belong to the same actor, so deduplicate by entity RefID
before applying an area spell once per actor. These helpers use Godot's default
body query settings; custom collision masks or area-only hurtboxes require a
game-specific physics query.

With `ignore_self = true`, actor collision RIDs are excluded **before** the
physics query. The default actor root is the nearest `CollisionObject3D`
ancestor of the hand. Set `SpellHand.collision_root` explicitly if the hand and
actor bodies are siblings beneath a shared `Node3D`. A standalone hand without
a collision ancestor needs that explicit root to exclude actor collisions.

Use `EffectsComponent` directly in new entity designs. The legacy
`SpellTargetComponent` and `SpellTargetObject` adapters remain available for
existing content; the spell helper routes effects to their respective APIs.
Targets without the optional effects component safely ignore effects.

## First playable acceptance checks

1. Equip a sword you own, block a melee attack, and kill and loot an enemy.
2. Use a bow until arrows run out; verify reload, inventory and save restoration.
3. Cast a targeted spell and an area spell without hitting your own collision
   bodies; test a second caster using the same resource.
4. Talk to an NPC, accept a quest, trade and craft, and verify the outcomes after
   saving and loading.
5. Leave and return to a streamed dungeon or cell; preserve removed loot, dead
   actors and quest changes according to your respawn rules.

These are game integration checks, not claims that a fantasy game is supplied
or certified. Terrain, navigation seams, sustained performance, input feel and
player-facing screens still need verification in the consuming game.
