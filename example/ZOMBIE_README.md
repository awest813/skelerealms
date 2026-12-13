# Last Light — zombie survival integration

Recover medical samples from the quarantine block and field clinic, then return
to the evacuation beacon. Calling evacuation attracts one final infected wave.
Stay within three metres of the beacon for ten seconds while defending yourself.
Leaving its radius or travelling to the other sector cancels the countdown.
Repeated calls do not replenish the wave. Death requires restoring or restarting.

## Launch

Run the prepared project and pick this game on the title screen, or launch its scene directly:

From the repository root, using the pinned Godot 4.6.3 installation:

```powershell
./tools/prepare_example.ps1 -OutputPath '.local/zombie'
$env:APPDATA = Join-Path (Get-Location) '.local/zombie_userdata'
$engine = './.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe'
& $engine --headless --path .local/zombie --editor --import
& $engine --path .local/zombie res://zombie.tscn
```

Alternatively open the prepared project in the editor and run `zombie.tscn`
with F6. An exported example pack runs with:

```powershell
& $engine --main-pack path/to/skelerealms-examples.pck res://zombie.tscn
```

The PCK requires Godot; it is not a standalone executable. The independent
`last_light` save slot does not replace any other genre's saves.

## Controls and survival rules

| Control | Action |
|---|---|
| WASD / mouse | Move / look |
| Space / Shift / Ctrl | Jump / sprint / crouch |
| Left mouse | Fire once per pull, or swing the crowbar |
| Right mouse | Aim down sights with the carbine |
| 1 / 2 | Survivor carbine / silent crowbar |
| R | Reload from finite reserve ammunition |
| E | Collect a nearby cache/sample or call evacuation |
| H | Use a medkit: up to 45 health |
| J | Use an antidote: remove up to 60 infection |
| G | Throw a noisemaker up to eight metres ahead; world cover clips placement |
| Tab | Travel between the quarantine block and clinic |
| F5 / F9 | Save / restore the run |
| Enter | Restart the whole encounter |
| Escape | Pause menu; focus loss also pauses the scene and world clock |

- Each sector begins with six infected. Clear all six to collect its sample at
  the far end. The two supply caches each award 16 rounds, a medkit, antidote and
  noisemaker once per run. The carbine starts with 8+1 loaded and 36 reserve rounds.
- Gunshots attract living infected in the active sector within 28 metres.
  Noisemakers attract them within 24 metres. Hearing remembers a position for
  eight active seconds. Sight within 18 metres overrides the remembered sound;
  a noisemaker does not distract an infected that can already see you.
- Infected navigate around world cover and bite at close range with a
  1.2-second cooldown. Cover blocks sight and bite hits. A damaging bite adds
  12 infection; invincibility prevents both bite damage and infection.
- Infection rises by 0.2 per second after exposure. At 60 it damages health;
  at 100 it is fatal. Medkits heal health without curing infection. Antidotes
  lower infection, and are not consumed when there is no infection to treat.
- The crowbar consumes 12 stamina, has a 0.55-second cooldown, and emits no
  gunshot noise. Use it to conserve finite ammunition.
- The first evacuation call revives and relocates the six quarantine slots as
  one reinforcement wave. Their new deaths and the one-time wave flag persist.
  A run has 13 stable entities, at most six active infected puppets, and no
  unbounded spawn loop. Restart restores the initial population and supplies.

## Persistence and validation

Saves preserve actor positions/deaths, gun ammunition/condition, selected weapon,
supplies, infection, caches, samples, hearing memory, the reinforcement flag and
evacuation state. A fresh scene restores these states before mounting its sector.
Returning to an earlier save replaces later deaths and mission progress.
Bite cooldowns also survive saves and travel. Navigation routes are rebuilt from
the mounted sector, and gameplay waits for the old navigation region to retire.
Navigation meshes are compressed without changing their walkable footprint and
shared through a bounded geometry cache. See the
[performance measurements](../docs/architecture/performance.md) for CPU results
and their limits.

The full framework gate includes the zombie scene's integration tests and real
keyboard/mouse playback. Export verification runs the same playback from the
actual PCK. Release packaging requires separate 30-minute zombie, modern and
post-apocalyptic soaks for the current runtime:

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/verify_modern_soak.ps1 -Seconds 1800
./tools/verify_zombie_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequireZombieSoak
```

The unattended zombie soak heals the operator at phase boundaries and enables
invincibility during the reinforcement hold. It exercises pursuit, gunfire,
noisemakers, treatment, streaming, saves, cancellation, evacuation and rewind.
Actual harmful bites, infection, invincibility and world cover are separately
covered by integration tests. These harness controls are not gameplay rules.

This is a single-player Windows/Godot 4.6.3 graybox integration example. Navigation
is generated from the supplied flat sector geometry, with capsule clearance.
It does not provide crowd avoidance, arbitrary terrain navigation or siege AI.
Inactive-sector hordes are suspended. Hearing is radius-based without acoustic
occlusion. It does not supply finished art/audio, headshot regions, barricade
destruction, procedural endless waves, multiplayer or commercial-game balance.
