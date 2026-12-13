# Persistent status effects

Attach `EffectsComponent` to an entity and register reusable `StatusEffect`
definitions through `SkeleRealmsGlobal.register_effect(id, definition)` or
`SKConfig.status_effects`. Each application receives a deep resource copy, so
two actors never share mutable effect state.

```gdscript
var effects := actor.get_node("EffectsComponent") as EffectsComponent
effects.add_effect(&"regeneration")
effects.remove_effect(&"poisoned")
```

The registry ID is the persistent identifier. It can differ from the resource's
`name`. Tags index active effects for incompatibility and negation rules. Removing
an effect unregisters it before calling `on_end_effect()`, allowing safe removal
or reapplication from callbacks. Effects removed by another effect are not ticked
again later in the same frame.

`add_effect` returns whether the effect is active afterwards (false when an
incompatibility blocked it). Applying an effect that is already active calls its
`on_reapply(host)` hook instead of adding a second copy. The host emits
`effect_added`, `effect_reapplied` and `effect_removed`, and offers
`get_effect`, `get_effects_with_tag`, `remove_effects_with_tag` (e.g. a cure
potion) and `clear_effects`. `EffectsComponent` passes through `has_effect`,
`has_effect_with_tag` and `remove_effects_with_tag`.

## Timed effects

`TimedStatusEffect` supplies `duration`, `remaining`, expiry and saved timer state.
Override `on_effect_tick()` for game behavior:

```gdscript
extends TimedStatusEffect

@export var health_per_second:float = 3.0

func on_effect_tick(delta:float, host:StatusEffectHost) -> void:
    host.send_message(&"change_health", [health_per_second * delta])
```

Re-applying a timed effect follows `reapply_mode`: `Refresh` (default) resets
the timer to the full `duration`, `Extend` adds another `duration` up to
`max_duration`, and `Ignore` leaves the timer alone.

With `EffectsComponent`, this message reaches the actor's `VitalsComponent`.
The final tick is capped to the effect's remaining duration, preventing a long
frame from applying extra healing/damage. Nonpositive or nonfinite authored
durations expire safely. Timer state loaded with an invalid value becomes zero.

Time advances while the host processes. For effects that must expire while an
entity is evicted from memory, implement an absolute game-time deadline in
`save_state()` and reconcile it in `on_restore_effect()` using your game's clock.

## Save and restore contract

`EffectsComponent.save()` stores a versioned dictionary of registry IDs and
per-instance state. Old saves with an empty component dictionary mean no effects.
Unknown registry IDs, such as content from a removed mod, are skipped. Invalid
host envelopes leave the existing host unchanged. Set `persistent = false` on
effects that should be omitted from saves.

The lifecycle hooks serve different purposes:

| Hook | Purpose |
|---|---|
| `on_start_effect(host)` | First application; apply gameplay changes and start presentation |
| `on_update(delta, host)` | Active processing |
| `on_end_effect(host)` | Normal expiry/removal; reverse temporary gameplay changes |
| `save_state()` / `load_state(data)` | Serialize only runtime state, using JSON-safe values |
| `on_restore_effect(host)` | Restore transient presentation after loading; do not apply already-saved stat changes again |
| `on_discard_effect(host)` | Release presentation on host unload/replacement; do not reverse persisted component state |

Restoration does **not** repeat `on_start_effect()` or call `on_end_effect()` on
the replaced snapshot. This prevents doubled buffs and accidental reversal of
stats loaded from another component. Make save hooks pure; apply new gameplay
effects through normal game events, rather than from serialization callbacks.

When extending `TimedStatusEffect`, call `super` from overridden timer lifecycle
and save/load methods. For example:

```gdscript
func save_state() -> Dictionary:
    var data := super.save_state()
    data["stacks"] = stacks
    return data

func load_state(data:Dictionary) -> void:
    super.load_state(data)
    stacks = clampi(int(data.get("stacks", 1)), 1, 10)
```

The legacy `SpellTargetComponent` / `SpellTargetObject` adapters remain available.
New entity content should use `EffectsComponent` directly. See
[fantasy integration](fantasy_games.md) and [save system](save_system.md).
