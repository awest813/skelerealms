# Modern integration profile — 1.3.0

Target: single-player Windows, Godot 4.6.3, GUT 9.6.1, PowerShell 7 and the supplied
example's physics settings. This profile extends the tested framework baseline
with [Clear Line](../../example/MODERN_README.md), a modern tactical graybox.
The fantasy and post-apocalyptic examples remain separate and available.

## Contracts exercised

| Concern | Evidence |
|---|---|
| Modern loadouts | Real inventory-backed carbine and pistol with independent ammo types, magazines/chambers and condition; swaps do not refill or repair. |
| Firing | Held automatic fire, three-shot bursts requiring a new pull, semi-auto pistol, reload conservation, ADS and input cancellation. |
| Protection | Example-local ballistic armor absorption, finite wear, plate limits, health treatment and saved armor for every actor. |
| Objectives | Clear guards, collect intel, rescue and physically escort a living civilian, enforce extraction proximity, fail on civilian death. |
| Persistence | Fresh-scene saves recover both item states, armor, mode, supplies, sector, escort and mission flags; rewind replaces civilian failure. |
| World lifecycle | Eight stable entity IDs survive 100 streamed transitions; scenery/guard/civilian puppets are disposable. |
| Input and distribution | Actual keyboard/mouse playback runs from both source and the exported pack. Original/fantasy/post-apocalyptic checks still run. |
| Long run | Separate 30-minute modern and post-apocalyptic soaks, clean exits, runtime fingerprints and bounded memory/nodes. |

The complete suite covers **732 tests / 4,844 assertions across 45 scripts**.
Current counts and exact commands are in [tests](../../tests/README.md).
Native editor lifecycle and packed-file checks are additional gates.

```powershell
./tools/verify_framework.ps1 -Repeats 3
./tools/verify_editor_plugin.ps1
./tools/verify_distribution.ps1
./tools/verify_post_apoc_soak.ps1 -Seconds 1800
./tools/verify_modern_soak.ps1 -Seconds 1800
./tools/package_addon.ps1 -RequireModernSoak
```

`-RequireModernSoak` also requires the current post-apocalyptic, editor,
distribution and framework reports. Its archive manifest embeds all reports.
The modern soak report and logs live under `.local/modern_soak_logs`; each run
gets a fresh host under `.local/modern_soak/run-*`. A runtime edit invalidates
either measured profile. To cancel an owned run, create
`.local/modern_soak_logs/cancel.request` and remove it before starting another.

The soak periodically restarts the mission to sustain combat and runs a scripted
death/rewind phase. It heals the operator at phase boundaries and protects the
civilian during uncontrolled AI phases. Those controls are test conditions,
not gameplay rules. Friendly-fire failure is covered by actual hitscan
regressions. Memory checks exclude first-minute warm-up, cap static growth at
32 MiB and allow 40 nodes for living/dead/escorting puppet combinations.

## Consuming-game responsibilities

Weapon/firearm contracts remain pinned Beta APIs, as described in the
[post-apocalyptic profile](post_apoc_readiness.md). Clear Line's armor policy,
mission state and procedural setting belong to the example layer; no modern-only
dependency is introduced into the generic framework. The shared example pause
menu accepts a title while preserving its previous default.

The profile does not certify an authored commercial game, advanced tactical or
civilian navigation, multiplayer, large terrain worlds, other engine versions,
consoles/mobile, art/audio, accessibility or encounter balance. Test those on the
actual consuming game. Data packs use the pinned Godot executable; standalone
platform executables require their own export/template and distribution checks.
