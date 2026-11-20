# Zombie performance measurements — 1.4.2

The supplied six-infected Windows/Godot 4.6.3 scenario now uses a smaller
navigation graph, reuses geometry, and avoids redundant physics/path work.
These are measured CPU and geometry improvements, not a rendered FPS or
large-horde capacity claim.

## Initial before/after comparison

Three independent native processes per revision, same engine, headless workload
and harness. Values below are medians of the three run medians, rounded.

| Measurement | 1.4.1 implementation | Optimized implementation |
|---|---:|---:|
| Warm cell construction CPU | 1,983 µs | 541 µs |
| Six-infected update, nearby target | 70.55 µs | 47.33 µs |
| Six-infected update, target beyond sight range | 44.13 µs | 28.72 µs |
| Maximum navigation polygons per supplied sector | 1,878 | 66 |
| Maximum navigation vertices per supplied sector | 3,249 | 132 |
| Godot static allocator snapshot | 48,476,591 bytes | 46,106,916 bytes |
| Sector travel wall time, including synchronization | 34.49 ms | 34.50 ms |

Warm construction CPU fell about 73%, AI callback CPU about 33–35%, and polygon
count about 96.5%. Sector travel wall time did not materially improve: it still
includes the asynchronous physics/navigation synchronization interval. Reducing
CPU work is useful headroom, but does not imply the same percentage FPS gain.

## What changed

- Navigation retains the exact original 56×56 walkability mask and clearance.
  Polygons are cut only at occupancy transitions, with shared row/column cuts
  to prevent T-junctions. Tests compare all 6,272 tile centres across both maps
  and require an actual infected body to navigate around cover.
- A two-entry cache shares immutable navigation meshes for identical local
  obstacle footprints. Each mounted cell owns its own region node. Changing
  geometry changes the cache key; cached meshes never keep a retired region
  mounted in the navigation server.
- Infected beyond the existing 18-metre sight limit no longer issue a raycast
  that cannot affect sight. Nearby infected still check sight every update.
- Sight-query objects are reused only during their puppet's lifetime. Mount,
  death and restore rebuild or remove the cached RIDs. Unchanged navigation
  targets no longer restart the same path request every 0.35 seconds; changed
  targets keep the existing update interval.

## Reproduce and interpret

Run from a full repository checkout with the pinned engine under `.local`:

```powershell
./tools/benchmark_zombie.ps1 -Label before -Repeats 3
# Apply the change being measured, then run the same command with -Label after.
./tools/benchmark_zombie.ps1 -Label after -Repeats 3
```

Each invocation writes source-fingerprinted JSON and native logs under its own
`.local/benchmark_zombie/run-*` directory and rejects unexpected diagnostics or
source changes. Keep other heavy work idle for comparisons. Preserve both
reports; the tool does not overwrite earlier measurements.

The construction benchmark builds cells outside the tree, after initial scene
startup; most samples exercise warmed meshes, and the first clinic cache miss
is included. AI batches include position-reset overhead to keep workload and
distances stationary. They do not simulate a moving crowd. Streaming timings
await the real server synchronization. Static bytes are a Godot allocator
snapshot, not peak resident memory or VRAM. These tests do not measure GPU
rendering, tail frame times in an authored level, or hundreds of active actors.

The same full gameplay, exported input, editor lifecycle and 30-minute genre
gates remain required for production packaging. Run game-specific frame-time,
GPU and large-world budgets on the consuming game's hardware and content.
