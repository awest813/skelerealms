# Mods

Skelerealms has a manifest-driven mod system that lets you add covens, quests, and dialogues without modifying the base game files.

## Overview

A **mod** is a folder containing a `ModManifest` resource (`.tres` or `.res`). At game start, `ModLoader` discovers manifests under `skelerealms/mods_path` (default `res://mods`) and applies them in dependency order.

## Export and install a content pack

1. Save a `ModManifest` under `res://mods/<mod_id>/`. Use the same identifier
   for **Mod ID** and the directory name. Keep the pack’s own Godot resources
   and scenes inside that directory.
2. Enter any required pack IDs in **Dependencies** and keep their source
   manifests in the project while preparing the export.
3. In **Content Browser**, select the manifest and click **Inspect & Export
   Mod**. The review shows dependency order, records added or overridden, and
   export blockers. The exporter bundles the manifest and its data-resource
   dependencies from its own directory. References to base-game files and
   declared dependencies are supplied by the game or installed packs.
4. Export to a new `.pck` file. Install it and its required packs in the
   game's `user://mods` directory. A project can override that location with
   `skelerealms/mod_packs_path`.

At game start, the loader mounts local PCK or ZIP packs without replacing
paths already mounted. It loads prerequisite manifests first, sorts eligible
mods by ID, and reports unavailable or cyclic dependencies. A later manifest
can override an earlier quest, dialogue, or faction with the same record ID.
`ModLoader.last_load_report` exposes the applied order and record history for
the session, including packs loaded through `load_mod()`.

## Viewing mods in game

Connect your pause menu’s **Mods** button to `SKUIManager.open_mods()`. The
built-in screen shows the applied load order, each pack’s dependencies, the
override history and current provider for each record, and problems found
while loading. Each tab can be filtered by text. The engine features demo
opens the same screen with **O**.

## Creating a Mod Manifest

Create a `ModManifest` resource in your mod folder and fill in its properties:

| Property | Type | Description |
|---|---|---|
| `mod_id` | `StringName` | Unique, nonempty identifier. Duplicate IDs discovered during the same load are blocked. |
| mod_name | String | Display name shown in the Mods screen and debug output. |
| `dependencies` | `Array[StringName]` | IDs of packs that must load first. |
| `covens` | `Array[Coven]` | New `Coven` resources to register with `CovenSystem`. |
| `coven_opinion_overrides` | `Array[CovenOpinionOverride]` | Opinion deltas applied between existing and/or new covens. |
| `quests` | `Array[QuestDefinition]` | New quest definitions registered with `QuestSystem`. |
| `dialogues` | `Array[DialogueDefinition]` | New dialogue trees registered with `DialogueSystem`. |

### Example Folder Layout

```
res://mods/
  my_mod/
    my_mod_manifest.tres       ← ModManifest resource
    quests/
      rescue_the_cat.tres      ← QuestDefinition
    dialogues/
      innkeeper_greeting.tres  ← DialogueDefinition
    covens/
      thieves_guild.tres       ← Coven resource
```

In `my_mod_manifest.tres`:
- `mod_id = &"my_mod"`
- `mod_name = "My Mod"`
- `quests = [preload("quests/rescue_the_cat.tres")]`
- `dialogues = [preload("dialogues/innkeeper_greeting.tres")]`
- `covens = [preload("covens/thieves_guild.tres")]`

## Opinion Overrides

`CovenOpinionOverride` lets your mod adjust how existing covens feel about each other (or about new covens your mod adds):

| Property | Type | Description |
|---|---|---|
| `coven_id` | `StringName` | The coven whose opinion is being changed. |
| `target_coven_id` | `StringName` | The coven being opined about. |
| `delta` | `int` | How much to add (positive) or subtract (negative) from the current opinion. |

## Changing the Mods Path

The default scan directory is `res://mods`. Change it via **Project Settings → Skelerealms → Mods Path** or by calling:

```gdscript
ProjectSettings.set_setting("skelerealms/mods_path", "res://my_mods_folder")
```

Subdirectories are scanned recursively, so you can organise mods in subfolders.

## Loading a Mod Programmatically

You can also load a mod at runtime without placing it in the mods directory:

```gdscript
var manifest: ModManifest = preload("res://dlc/expansion_one.tres")
ModLoader.load_mod(manifest)
```

`load_mod` is idempotent — calling it twice with the same `mod_id` has no effect.

## Signals

| Signal | Description |
|---|---|
| `mod_loaded(mod_id, mod_name)` | Emitted after a mod has been fully applied. |
| `load_report_changed` | Emitted after a pack scan or a successful programmatic load. |

```gdscript
ModLoader.mod_loaded.connect(func(id, name): print("Loaded mod: ", name))
```

## Checking Loaded Mods

```gdscript
var loaded: Array[StringName] = ModLoader.loaded_mods
if loaded.has(&"my_mod"):
    print("my_mod is active")
```
