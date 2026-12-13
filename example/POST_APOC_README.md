# Dead Signal — post-apocalyptic FPS example

Recover a power cell from each of two raider-held sectors, then return to the
green extraction beacon at the Dustway starting point. Clear the two raiders
in a sector before taking its cyan power cell. Extraction completes the run.

This is a playable procedural graybox, using the same framework as the separate
[fantasy example](FANTASY_README.md). No fantasy scene or script is required by
Dead Signal. The default minimal example remains available.

## Launch

Run the prepared project and pick this game on the title screen, or launch its scene directly:

From the repository root with Godot 4.6.3 installed under `.local`:

```powershell
./tools/prepare_example.ps1 -OutputPath '.local/post_apoc'
$env:APPDATA = Join-Path (Get-Location) '.local/post_apoc_appdata'
$engine = './.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe'
& $engine --headless --path .local/post_apoc --editor --import
& $engine --path .local/post_apoc res://post_apoc.tscn
```

Alternatively open the prepared project in Godot, open `post_apoc.tscn` and
press F6. To run a data pack produced with the included Windows Data Pack preset:
`Godot --main-pack path/to/example.pck res://post_apoc.tscn`.

## Controls

| Control | Action |
|---|---|
| WASD / mouse | Move / look |
| Space / Shift / Ctrl | Jump / sprint / crouch |
| Left mouse | Fire once per pull, or swing crowbar |
| Right mouse | Aim down sights with the carbine |
| R | Reload from inventory reserve |
| 1 / 2 | Carbine / crowbar |
| E | Search a cache or fallen raider, collect a cell, talk to Ivo, or extract within 3 m |
| H | Consume a medkit to restore up to 45 health |
| J | Consume radiation treatment to remove up to 60 RAD |
| K / L | Eat food / drink water to restore up to 60% hunger / hydration |
| Tab | Travel between Dustway and Substation 07 |
| F5 / F9 | Save / restore the dedicated `dead_signal` slot |
| Enter | Restart with the initial actors, ammunition, supplies and objectives |
| Escape | Pause/resume menu with save, load, restart and quit; focus loss also pauses |

## Systems exercised

- Carbine: eight-round magazine plus chamber, inventory reserve, semi-auto
  trigger latch, reload time, condition wear, aiming, spread and recoil.
- Crowbar: short-range damage and stamina cost; switching leaves rifle ammo intact.
- Raiders: finite ammunition, reloads, physics movement, retreat at close range
  and real line-of-sight checks. Barricades stop their bullets and the player's.
- Scavenging: caches award 16 rounds, one medkit, food, water and 10 scrap once. Raider bodies
  are searchable containers (`LootDropComponent` in `KEEP_ON_BODY` mode): searching
  one takes its 15 scrap and remaining reserve ammunition, once.
- Radiation: leaking barrels, within four metres, add 9 RAD/second. At 35 RAD
  and above, exposure damages health even after leaving the zone until treated.
- Survival: hunger and thirst decay by 0.4% and 0.6% per in-game minute. Food
  and water restore 60%; at 5% or less, hunger/thirst cause health damage.
- Factions: raiders and the Wardens are covens. The Wardens judge you by
  reputation, shown on the HUD and above Ivo, the quartermaster beside the
  extraction beacon. Each raider killed earns +20 once.
  - At Friendly (25), Ivo trades 10 scrap for 12 rounds and a radiation
    treatment.
  - At Allied (60), talking to him enrols you as a Wardens Runner with a free
    medkit, and extraction promotes you to Warden.
  - Each hit on Ivo costs 40 reputation. Once the Wardens turn hostile, you are
    expelled and Ivo fights back. Raiders shoot because their faction is
    hostile, not because of a hard-coded rule.
- Persistence: positions, actor deaths, gun state, ammo, scrap, collected cells,
  caches, radiation, needs, supplies, Warden reputation and membership, sector and
  extraction completion survive save/load. Restart resets the factions.
- Streaming: scenery and active raider puppets are rebuilt on travel; six
  persistent actors (player, four raiders, Ivo) remain under `SKEntityManager`.

The scene owns mission state and small consumable counters. Inventory owns ammo
and scrap. Saves restore gun definitions without re-equipping a fresh magazine.
The scratch input/test slots are separate from player saves.

## Validation and limits

`./tools/verify_framework.ps1 -Repeats 3` runs the full framework suite, the
post-apocalyptic integration/production tests and actual keyboard/mouse playback. The
suite includes 100 streamed sector transitions, fresh-scene disk restoration,
cover interception, ammunition conservation, one-time rewards and extraction.

For the production lifecycle gate, run
`./tools/verify_post_apoc_soak.ps1 -Seconds 1800`. It uses a fresh isolated host,
records runtime hashes, runs live AI/combat/save/needs/restart cycles for 30
minutes, and checks clean termination and memory/node bounds. See the
[production profile](../docs/architecture/post_apoc_readiness.md).

Presentation and enemy tactics are prototype quality. Replace procedural meshes,
simple direct pursuit, immediate hitscan delivery and basic recoil with authored
levels, navigation, animation, audio and balanced encounters for a game release.
Large terrain worlds and other platforms require their own performance testing.
