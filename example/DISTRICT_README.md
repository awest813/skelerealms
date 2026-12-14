# Burnside District

Burnside is the first outdoor streaming workload for Cumberland. Its six 64 m
cells form a 384 m road with sloped terrain, terrain collision, a continuous
navigation mesh and batched foliage with two distance bands.

```powershell
./tools/prepare_example.ps1
./.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --path .local/example --editor --import
./.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path .local/example res://district.tscn
```

Use WASD to follow the road. Shift increases traversal speed from 5 to 28 m/s.
Approach the camp near the start and press E to fire an aimed pulse at the sentry.
Two hits disable it. Press E again to recover the dispatch. F5 saves the district
and F9 restores it. The sentry's vitals and the consumed dispatch record are saved
by the entity manager. Camp meshes and the hurtbox are rebuilt when the cell mounts.
Quest progress uses the framework quest graph. The sentry is a stationary target.
Crossing into a cell records its discovery. P places or clears a waypoint at
your location. The HUD gives its distance and direction, and both discovery and
the waypoint persist with the district save.

Run `./tools/verify_district.ps1` to verify the road seam, terrain collision,
camp eviction, quest persistence and return trip. A second Godot process loads
the save at the far end and travels back to check the camp again. Use
`-Rendered` from a desktop to also collect frame intervals, draw calls and
Godot memory monitors at 1280×720. Reports live under
`.local/district_verification`. The percentile samples cover active traversal.
Godot's reported video memory includes backing allocations and its static memory
monitor differs from process peak resident memory.

Add `-Scale` to run a separate headless route across a 16×12, 192-cell grid.
It drives diagonally at 28 m/s, returns to the starting cell, and checks
terrain contacts, mounted scene coverage, load errors and cache bounds.

This workload uses procedural test geometry, a single walkable road, decorative
foliage and fast character traversal as a proxy for vehicle speed. The 192-cell
variant repeats the geometry across the grid. Imported terrain, crowded AI,
physical vehicles and target-hardware performance budgets are separate milestones.
