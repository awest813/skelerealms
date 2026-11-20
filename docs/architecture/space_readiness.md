# Space travel and ship combat profile — 1.6.0

Target: single-player Windows / Godot 4.6.3 / GUT 9.6.1 / PowerShell 7.
[Starlane Frontier](../../example/SPACE_README.md) integrates optional persistent
ship components with the existing framework. It supplements the shipboard
[Starward Relay profile](scifi_readiness.md).

| Contract | Verification |
|---|---|
| Flight | Real six-axis thrust, boost energy, braking, world collision/impact damage and bounded sector coordinates |
| Combat | Cannon cooldown/energy, generic hit pipeline, shield overflow, finite missiles, physical guided impacts and solid-cover occlusion |
| Travel | Connected routes, fuel/velocity/hostile guards, delayed fuel commitment, interruption and streamed sector teardown |
| Fitting | Nine definitions, four slots, bounded power/mass, atomic purchases, owned refits, preserved damage, paint and paid services |
| Persistence | Fresh-scene modules/ownership/paint/credits/pools/motion/charge restore; death rewind and whole-contract restart |
| Contract | Once-only kills, salvage, relay and return docking; continued flight after completion |
| Lifecycle | Five stable actors and at most two active enemy puppets through 100 mounts; stars batched in a MultiMesh |
| Input/export | Keyboard/mouse and hangar/chart button playback against source and exported pack; soak harness excluded from export |
| Endurance | Real-time 30-minute space loop, current runtime fingerprint, native exit 0, no script errors/leaks, bounded memory/nodes |

The new scene has 23 regression tests / 149 assertions. A complete suite,
editor lifecycle, packed content/input verification and all five genre soaks
are required for `tools/package_addon.ps1 -RequireSpaceSoak`. That option implies
the earlier sci-fi, zombie, modern and post-apocalyptic gates. Short, failed or
stale reports cannot qualify. Exact evidence is recorded in local release
manifests; run the gates on the final source before labeling a new build validated.

The space harness restores operator resources at phase boundaries, then permits
ordinary AI damage during live phases. It deliberately clears surviving pirates
to advance mission phases, rather than claiming to measure player difficulty.
Physics is suspended briefly while comparing the saved instant. It resets the
run repeatedly and measures actual wall-clock time; it does not accelerate a
simulation to stand in for 30 minutes. Static growth after warmup is capped at
32 MiB; the 100-node allowance covers sector scenery, hangar UI and pirate bodies.

Logs are under `.local/space_soak_logs`, fresh hosts under
`.local/space_soak/run-*`. Keep runtime files fixed during measurement. A
`cancel.request` file in the logs directory cancels an owned run; remove it before
the next run. Runtime and source fingerprint checks prevent mixing evidence
from different code. Native leak/error diagnostics remain fatal.

The scope is three local sectors, arcade 6-axis flight, a single player ship,
small pirate encounters and dockside fitting. AI pursues/circles and fires with
line of sight; it does not plan asteroid avoidance or fleet manoeuvres. There
is no orbital/fleet/galaxy simulation, multiplayer, seamless planetary travel,
other-platform certification or finished commercial-game certification. Flight
feel, accessibility, controller support, difficulty and game-scale performance
still require validation in the consuming game. Space APIs are additive Beta
interfaces; pin the engine and addon for shipped saves.
