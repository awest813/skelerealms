# Migration and upgrades

Skelerealms has two migration surfaces:

1. **Plugin/project migrations** upgrade your project when the addon itself changes
   (project settings, defaults, resource schemas).
2. **Save migrations** upgrade a player's save file when the save schema changes.

See [Migration tooling](../architecture/migration_tooling.md) for the internals.

## Upgrading to 1.0

1. Update Godot to **4.4 or later**. Skelerealms 1.0 is built and tested on 4.4.1.
2. Replace `addons/skelerealms` with the 1.0 release and enable the plugin.
3. Let the plugin's migration registry run on editor start. It stores the installed
   version under `skelerealms/__installed_version` and applies any registered
   project migrations in order. Check the Output panel for migration errors.
4. Re-import the project (`godot --editor --import` or open it once in the editor)
   so global classes and `uid://` paths resolve.
5. Re-save resources that use `@export_file`; Godot 4.4 stores `uid://` paths and
   older resources may need a fresh save.
6. Load a development save and verify the systems your game uses. The current save
   schema version is `2`; `SaveSystem` applies registered migrations from the
   saved version up to the current one.

If your game added custom save data, keep its migration callbacks registered before
the first load:

```gdscript
SaveSystem.register_migration(2, func(data: Dictionary) -> Dictionary:
    # Upgrade your custom fields from schema 2 to 3.
    return data)
```

Plugin migrations do not touch save files, and save migrations do not rewrite
`ProjectSettings`.

## Upgrading from beta 0.8 to beta 0.9 (Godot 4.4)

This section is kept as a historical note for projects arriving from the beta
series. It is not required for a 1.0 install.

### Typed dictionaries

Core framework dictionaries use `Dictionary[KeyType, ValueType]` syntax, a Godot
4.4 feature. If you subclass or extend any of the following, update your overrides
to match the typed signatures:

- `SKConfig.skills` -> `Dictionary[StringName, int]`
- `SKConfig.attributes` -> `Dictionary[StringName, int]`
- `CombatantComponent.resistances` -> `Dictionary[StringName, float]`
- `CombatAction.base_damage` -> `Dictionary[StringName, float]`
- `PlayerComponent.damage_modifiers` -> `Dictionary[StringName, float]`

`@export var` declarations that pass dictionaries to these fields are now
type-checked by the editor.

### FileAccess return values

In Godot 4.4, `FileAccess.store_string()`, `store_line()` and related methods return
`Error` instead of `void`. The save system checks write and flush errors. Custom
save code should do the same.

### `@export_file` paths

Godot 4.4 changed `@export_file` to store `uid://` paths instead of `res://`
paths. Re-save affected resources in the editor; Godot resolves `uid://` paths
transparently at runtime.

### 3D physics interpolation

Godot 4.4 adds opt-in 3D physics interpolation. Enable it under *Project Settings >
Physics > 3D > `physics_interpolation`* for smoother NPC puppet movement when
positions are updated in `_physics_process`. It is not enabled by default.

### Jolt Physics

Skelerealms is compatible with both Godot Physics and Jolt; raycasts and collision
queries use the standard physics API.

## Historical: 0.5 to 0.6

This migration was manual and remains here for legacy projects.

### Instance data

A conversion button appears above `InstanceData`-derived classes in the editor. It
creates a roughly equivalent `SKEntity` and saves it under the same directory.
AI-related data and loot boxes are not preserved.

### GOAP

Rename GOAP behaviors to GOAP actions. Prerequisites and effects moved from
properties into functions you override.

### Loot tables and schedules

These must be rebuilt by hand. There is no automated conversion.