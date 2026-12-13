# Clear Line — modern tactical integration example

Recover intel from a secured records annex, rescue its civilian, and escort them
to the street extraction beacon. The modern example has its own scene, actors,
weapon items and `clear_line` save slot. It does not load the fantasy or
post-apocalyptic encounter scripts.

## Launch

Run the prepared project and pick this game on the title screen, or launch its scene directly:

From the repository root, with Godot 4.6.3 installed under `.local`:

```powershell
./tools/prepare_example.ps1 -OutputPath '.local/modern'
$env:APPDATA = Join-Path (Get-Location) '.local/modern_userdata'
$engine = './.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe'
& $engine --headless --path .local/modern --editor --import
& $engine --path .local/modern res://modern.tscn
```

Alternatively open the prepared project in the editor, open `modern.tscn`, and
press F6. The original minimal example remains the default scene. A verified
example pack can run with:

```powershell
& $engine --main-pack path/to/skelerealms-examples.pck res://modern.tscn
```

Data packs require Godot; they are not standalone Windows executables.

## Mission and controls

1. Clear the street guards and use **Tab** to enter the records annex.
2. Clear both annex guards. Approach the blue civilian and press **E** to rescue
   them; approach the terminal at the far end and press **E** to secure intel.
3. Return to the street and escort the civilian to its green extraction beacon.
   Move slowly enough for the escort to catch up, then press **E** at the beacon.
   Killing the civilian fails the mission; restore a save or restart.

| Control | Action |
|---|---|
| WASD / mouse | Move / look |
| Space / Shift / Ctrl | Jump / sprint / crouch |
| Left mouse | Fire; hold for automatic fire, pull once for a burst or pistol shot |
| Right mouse | Aim down sights |
| 1 / 2 | Patrol carbine / service pistol |
| B | Toggle carbine automatic / three-round burst; cancels a held trigger |
| R | Reload the selected weapon from its own caliber's reserve |
| E | Aid station, intel terminal, civilian rescue or extraction within range |
| H | Consume a bandage, restoring up to 40 health |
| J | Consume an armor plate, restoring up to 50 armor (maximum 75) |
| Tab | Move between street and annex; a rescued civilian transitions with you |
| F5 / F9 | Save / restore `clear_line` |
| Enter | Restart the complete encounter |
| Escape | Pause menu: resume, save, load, restart, quit; focus loss also pauses |

The civilian follows through the active sector with collision movement. Travel
places a rescued civilian behind the operator in the destination sector;
extraction still requires the living escort to be within four metres of its
beacon. There is no remote extraction based only on a rescue flag.

## Framework integration

- The carbine and pistol are **two inventory items**, each with a
  `WeaponDataComponent`. They preserve loaded rounds and condition through swaps,
  transfers and saves. Initial capacities are 30+1 and 17+1; reserve calibers are
  independent (`556` and `9mm`). Re-equipping cannot create ammunition.
- `WeaponController` handles automatic/burst/semi firing, trigger latching, ADS,
  spread and recoil. `WeaponComponent` handles ammo, reloads and condition.
- The example's `ModernProtection` component absorbs 60% of ballistic damage
  while armor remains. Armor is finite, saved per actor, and capped on repair.
  This is game policy layered over the generic `HitPipeline`/damage components.
- Guards use finite magazines/reserves, collision movement and line-of-sight
  checks. World cover blocks bullets. The civilian has a real hurtbox, so the
  player must check their line of fire.
- Aid stations award ammunition, one bandage and one plate once per sector.
  No hunger, radiation or salvage economy is imposed on the modern scenario.
- Two scenery cells and their puppets stream independently from eight persistent
  entities: operator, four guards, civilian and two weapon items.
- Actor positions/deaths, armor, both guns, reserves, fire mode, supplies,
  stations, escort, intel, mission failure/completion and sector survive saves.
  Restore uses stable item IDs and resolves the equipped gun after items load.

## Validation and limits

The framework verifier includes the modern integration suite and real
keyboard/mouse playback. The suite covers 100 streamed transitions, armor,
cover, both loadouts, automatic/burst behavior, civilian failure and escort
extraction, restart, pauses and fresh-scene disk restoration.

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/verify_modern_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequireModernSoak
```

The modern soak runs live AI and automatic fire/reloads, burst/sidearm changes,
actual escort/extraction, both item states, armor/supplies, snapshots and a
deliberate civilian-death rewind. It heals the operator at phase boundaries and
protects the civilian during uncontrolled AI phases; friendly-fire failure is
tested separately. The runner records these bounded integration conditions,
memory/nodes, elapsed time and runtime hashes.

Presentation, immediate hitscan attacks and direct pursuit/escort are prototype
quality. Authored navigation, advanced tactics, animations, audio, accessibility,
large maps, balance and other platforms require consuming-game work and testing.
