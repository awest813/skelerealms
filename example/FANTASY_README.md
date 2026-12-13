# The Ashen Ward — fantasy integration example

A small, playable graybox encounter using Skelerealms' combat, inventory,
weapon, streaming and save systems. Two wardens guard a shrine and crypt.
Defeat both, approach their gold markers and recover 50 gold.

From the repository root, with the pinned Godot 4.7.2 dependencies installed:

```powershell
$env:APPDATA = Join-Path (Get-Location) '.local/appdata'
./tools/prepare_example.ps1 -GutPath '.local/gut-9.6.1/Gut-9.6.1/addons/gut'
./.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --editor --path .local/example --import
./.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path .local/example res://fantasy.tscn
```

You can also open `.local/example/project.godot` in Godot, open
`fantasy.tscn`, and run the current scene with F6. The existing minimal example
remains the project's default scene.

| Control | Action |
|---|---|
| WASD, mouse | Move and look |
| Space, Shift, Ctrl | Jump, sprint, crouch (project input map) |
| 1 / 2 / 3 | Sword / bow / ember spell |
| Left mouse | Attack |
| Right mouse | Block while using the sword |
| R | Nock an arrow |
| E | Loot a defeated warden within three metres |
| Tab | Travel between the two rooms |
| F5 / F9 | Save / restore the dedicated `fantasy_arena` slot |
| Enter | Reset the encounter, resources and rewards |
| Escape, then left click | Release, then capture the mouse |

The sword has a three-metre reach, the bow uses quantity-based arrows and
single-shot reloads and physical, swept-collision arrows; ember consumes mana.
The enemy pursues in the central
arena and attacks at close range. Blocking reduces damage through
`CombatantComponent` and `HitPipeline`. Gold transfers use the inventory's
atomic money API, so a corpse cannot pay out twice.

Both rooms are streamed through `CellStreamer`. Persistent actor data stays
under `SKEntityManager` while scenery and combat visuals are replaced. Saves
include player/enemy vitals, positions, gold, arrows, bow condition/chamber,
selected attack and room. The example recreates its three stable actor IDs
before loading a save, including after restarting the application.

The procedural meshes, immediate attack timing, hitscan magic delivery and
simple pursuit AI are integration scaffolding. Replace these in a game with
animations, authored levels, navigation and combat feedback.
Custom channelled/area spells can use the separate `SpellHand` API described in
the [fantasy guide](../docs/user%20guide/fantasy_games.md).

Run the integration regressions through GUT:

```powershell
./tools/verify_framework.ps1 -Repeats 3
```

The suite covers attacks and costs, blocking, death/loot persistence, fresh-scene
save restoration, 500 changed actors and 1,000 streamed room transitions with
cache eviction. Run Godot instances sequentially against the prepared host.
The gate also runs `fantasy_playback.tscn`, which dispatches keyboard/mouse events
through the playable scene and checks movement, attacks, blocking, travel and
save restoration in a separate scratch save slot.
