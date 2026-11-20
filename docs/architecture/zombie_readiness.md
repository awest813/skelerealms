# Zombie integration profile — 1.4.2

Target: single-player Windows, Godot 4.6.3, GUT 9.6.1 and PowerShell 7.
[Last Light](../../example/ZOMBIE_README.md) layers zombie game policy over the
generic entity, combat, weapon, streaming and save systems. It does not load the
fantasy, post-apocalyptic or modern encounter scripts.

| Contract | Evidence |
|---|---|
| Population | Twelve initial infected, six per sector; 13 stable entities through 100 streamed transitions. One final wave reuses six slots once. |
| Perception | Gunshots and finite noisemakers alert living active-sector infected by distance; last-heard positions expire and direct sight overrides sound. |
| Contact combat | Navigation around cover, real world-collision movement, line-of-sight checks and short-range HitPipeline bites; cover and invincibility prevent infection. |
| Navigation lifecycle | Sector geometry supplies clearance-aware polygons; gameplay waits for destination/retirement synchronization. Actual infected traverse a barrier and paths return after save restoration. |
| Survival | Finite carbine rounds, stamina-funded silent melee, one-time caches, consumable medkits/antidotes, progressive and terminal infection. |
| Objectives | Six guards per sample, two samples per run, a reinforcement wave, ten seconds of proximity-gated evacuation and cancellation on departure/travel. |
| Restore | Fresh-scene ammunition, death, infection, supplies, samples, hearing memory, bite cooldowns and wave/countdown state; restart and earlier-save rewind. |
| Input/distribution | Keyboard/mouse playback from source and the exported pack; all earlier genre playback remains in the gate. |
| Endurance | Separate real-time 30-minute zombie, modern and post-apocalyptic reports; runtime fingerprints, bounded memory/nodes, clean native exits. |

The complete suite covers **759 tests / 5,010 assertions across 46 scripts**.
The zombie integration suite contributes 27 tests / 166 assertions. Native editor
lifecycle, pack contents and input playback are additional gates.
The suite checks all 6,272 reference navigation tiles and cached-query lifetime.
See the [performance measurements](performance.md) for the repeatable CPU
benchmark and the distinction between CPU savings and travel/FPS results.

`tools/package_addon.ps1 -RequireZombieSoak` requires current framework, editor,
distribution and all three endurance reports, embeds them in the manifest, and
verifies every archived entry against its staged source. The flag implies
`-RequireModernSoak` and `-RequirePostApocSoak`; neither a short measurement nor
a report from different runtime source qualifies.

Zombie reports/logs are in `.local/zombie_soak_logs`; disposable hosts are in
`.local/zombie_soak/run-*`. Keep gameplay source fixed during measurement.
To cancel an owned run, create `.local/zombie_soak_logs/cancel.request` and remove
it before the next run. Memory checks exclude the first minute, allow at most
32 MiB of final growth, and allow 80 nodes for living/dead six-puppet variation.

The soak heals at phase boundaries and protects the operator during the
unattended reinforcement hold. It does not establish difficulty or survivability
without player action. Actual damaging bites and infection are tested separately.

The supplied scenario uses navigation generated from flat obstacle footprints
and radius-based hearing, suspends off-sector hordes, and provides no crowd or
arbitrary-terrain navigation authoring, finished assets,
multiplayer, endless spawning or other-platform certification. Validate those
requirements in the consuming game. Firearm APIs retain their pinned Beta tier.
