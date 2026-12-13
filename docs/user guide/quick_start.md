# Quick start

This page gets Skelerealms running in a throwaway host or in your own project.
For the conceptual model, read [Entities and components](../concepts/entities.md)
after setup.

## Requirements

- **Godot 4.7.2 on Windows** for the production validation profile.
- **GUT 9.6.1** if you want to run the framework test suite.
- The included host-preparation script is PowerShell. On other platforms, mirror
  its copy steps or use the template repository.

## Option 1: run the bundled example

The repository ships a minimal example project. Do not open `example/project.godot`
directly: the framework lives one level above it, so the example is prepared into a
disposable host under `.local/example`.

From the repository root:

```powershell
./tools/prepare_example.ps1 -GutPath "<path-to-GUT>/addons/gut"
godot --headless --path .local/example --editor --import
godot --path .local/example
```

The first command copies the example and framework into `.local/example`, rewrites
test import paths and (when `-GutPath` is supplied) installs GUT. The second
imports resources and registers global classes; run it again whenever you add a new
`class_name`.

Controls:

| Input | Action |
|---|---|
| `WASD` | Move |
| `E` | Interact |
| `F5` | Quick-save |
| `F9` | Quick-load |

Run the tests:

```powershell
./tools/verify_framework.ps1 -Repeats 2
```

See [tests/README.md](../../tests/README.md) for the full inventory and the
diagnostic gate, pinned dependency paths and true process exit codes.

## Option 2: start from the template

Use the starter repository:
<https://github.com/SlashScreen/skelerealms-template>

It is intended for a separate game repository and already has the addon layout,
project settings and test host ready.

## Option 3: add Skelerealms to an existing project

1. **Add the addon.** Copy or submodule this repository into
   `addons/skelerealms` so that `addons/skelerealms/plugin.cfg` exists.
2. **Run setup with Godot closed.** In PowerShell 7, from the directory
   containing your game's `project.godot`, run:

   ```powershell
   & ./addons/skelerealms/tools/install_addon.ps1 -ProjectPath .
   ```

   Setup registers the framework autoloads and enables **Skelerealms** in
   `project.godot` before the first import. It preserves your existing plugins
   and singleton settings. Run it again with Godot closed to re-enable
   Skelerealms after disabling it.
3. **Check project settings.** The defaults under `skelerealms/*` point at
   `res://worlds`, `res://entities`, `res://covens`, `res://networks` and
   `res://mods`. Create those folders or repoint the settings. The full key list is
   in [ROADMAP.md](../../ROADMAP.md).
4. **Provide an `SKConfig`.** Set `skelerealms/config_path` to your config resource
   (default `res://sk_config.res`). The example project includes one at
   `example/sk_config.tres`.
5. **Create a world and an entity.** Start from the entity templates in the
   repository root (`player_entity_template.tscn`, `npc_entity_template.tscn`,
   `item_entity_template.tscn`) or the editor tools described in
   [Tools](tools.md).
6. **Import and run.** Use `godot --editor --import` once, then run the project.
   New global classes only resolve after an import.

## Verify the installation

- The project opens without script parse errors.
- The autoloads appear in *Project Settings > Autoload*.
- `SkeleRealmsGlobal` and `SaveSystem` can be referenced from a script.
- If you installed GUT, the full suite passes:

```powershell
godot --headless --verbose --path .local/example `
  -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
```

## Next steps

- [Components](components.md) and [Entities](entities.md) - author your first actor.
- [NPCs](npcs.md) and [AI modules](ai_modules.md) - give it behaviour.
- [Combat](combat.md) and [Weapons](weapons.md) - give it a fight.
- [Save system](save_system.md) - persist it across sessions.
- [Documentation home](../intro.md) - complete index.

## Troubleshooting

**`Parse Error: ... does not have a set type` after adding a class.**
Run `godot --headless --path .local/example --editor --import` so global classes are
registered, then rerun tests.

**Tests pass but the shell reports exit code 1.**
PowerShell treats Godot's stderr as an error stream. Read the real code with the
console executable via `Start-Process -PassThru` (see `tests/README.md`).

**Spurious crashes or save-file conflicts while testing.**
Close other Godot instances. Concurrent runs against `.local/example` share the
`.godot` cache and `user://` directory.

**Prepared example is stale after source edits.**
Re-run `tools/prepare_example.ps1`; it rebuilds `.local/example` from the current
source tree.
