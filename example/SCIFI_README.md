# Starward Relay — sci-fi / space-opera integration

Recover the cruiser Astra: disable engineering sentries, reset its damaged
reactor, secure the command deck's navigation chart, and return to the jump
console. This independent shipboard FPS example uses energy weapons, shields,
weapon heat and suit oxygen. It does not load another genre's encounter script.

## Launch

Run the prepared project and pick this game on the title screen, or launch its scene directly:

From the repository root with the pinned Godot 4.7.2 installation:

```powershell
./tools/prepare_example.ps1 -OutputPath '.local/scifi'
$env:APPDATA = Join-Path (Get-Location) '.local/scifi_userdata'
$engine = './.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'
& $engine --headless --path .local/scifi --editor --import
& $engine --path .local/scifi res://scifi.tscn
```

Or open the prepared project and run `scifi.tscn` with F6. An exported pack uses
`& $engine --main-pack path/to/examples.pck res://scifi.tscn`. The PCK requires
Godot; it is not a standalone executable. The `starward_relay` save slot is
independent of the other examples' slots.

## Controls

| Control | Action |
|---|---|
| WASD / mouse | Move / look |
| Space / Shift / Ctrl | Jump / sprint / crouch |
| Left mouse | Hold for pulse automatic fire; pull once per ion shot |
| Right mouse | Aim down sights |
| 1 / 2 | Pulse carbine / ion disruptor |
| R | Reload selected gun from its own reserve cells |
| E | Nearby ship stores, reactor reset, chart terminal or jump console |
| H | Medgel: up to 40 health |
| J | Oxygen canister: up to 60 oxygen |
| K | Coolant: remove up to 70 heat from the selected gun |
| Tab | Airlock transition between command and engineering |
| F5 / F9 | Save / restore the run |
| Enter | Restart the encounter |
| Escape | Pause menu; focus loss also freezes scene and world clock |

## Systems and mission rules

- The pulse carbine and ion disruptor are separate owned inventory items with
  separate cell types, magazines/chambers and condition. They start with 18+1
  pulse cells plus 54 reserve, and 6+1 ion cells plus 18 reserve. Swapping cannot
  refill either weapon or clear its heat.
- Each pulse shot adds 18 heat; each ion shot adds 45. At 100, the weapon stops
  automatic fire and rejects new shots. Cooling begins after 0.75 seconds without
  a shot, at 20 heat per second. A hot lock clears at 35; release and pull again
  to fire. Reloading does not bypass heat. Coolant is finite and cannot be spent
  on a cold weapon.
- Player shields hold 100, sentry shields 30. Combat damage consumes shields
  before health. Ion damage strips two shield units per damage point; overflow
  then damages health normally. After four seconds without a damaging hit,
  shields recharge at 12 per second. They neither heal health nor revive corpses.
- The marked engineering breach drains 10 oxygen per second while the reactor
  is offline. After oxygen reaches zero, exposure costs 8 health per second and
  bypasses shields. Safe compartments replenish oxygen at 25 per second.
- Disable both engineering sentries, approach the marked breach console and
  press E to restore the reactor and seal the breach. The bridge chart requires
  reactor power and both bridge sentries disabled. The jump console requires
  power, the chart and player proximity. Completing a jump ends this encounter;
  it does not simulate flight.
- Each sector's stores award 18 pulse cells, 6 ion cells and one of each supply,
  once per run. Sentries fire finite ammunition and navigate around world cover.
- Seven persistent entities survive streaming: player, four sentries and two
  weapon items. Ship scenery, navigation regions and sentry puppets are disposable.
  Navigation shares a bounded geometry cache without retaining old regions.

## Saves and validation

Fresh-scene restores recover both item states, heat and lock/cooling timers,
actor shields and recharge delays, health/deaths, oxygen, supplies, stores,
reactor/chart/jump state, sector and enemy fire timers. Input and navigation
routes are rebuilt. Full heat cannot restore with its lock disabled.

The integration suite covers real shields/damage/cover, continuous-fire heat
limits, cooling, suit exposure, objective gating, fresh-scene saves, actual
sentry navigation/fire, restart and 100 airlock transitions. Source and exported
pack checks dispatch real keyboard/mouse events.

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/verify_modern_soak.ps1 -Seconds 1800
./tools/verify_zombie_soak.ps1 -Seconds 1800
./tools/verify_scifi_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequireScifiSoak
```

The unattended sci-fi soak heals the operator at phase boundaries and sets its
shield to full before a deliberate shield-overflow check. AI remains enabled.
It runs heat/cooling, ion shots, suit exposure/treatment, reactor/chart/jump
completion, snapshots, death rewind and restarts. These harness controls are
test conditions, not game balance or survivability claims.
Encounter physics is suspended only during each snapshot/restore comparison so
legitimate cooling ticks cannot race the saved-instant assertion; it resumes
immediately afterward. The live phases retain normal simulation.

This is a single-player Windows/Godot 4.7.2 graybox framework integration. It
does not supply spaceflight, orbital mechanics, fleet combat, a galaxy economy,
zero-gravity traversal, multiplayer, crowd avoidance, finished art/audio,
accessibility or authored-game balance. Navigation is for the supplied flat
ship sectors. Test those additional requirements in the consuming game.
