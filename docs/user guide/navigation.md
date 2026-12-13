# Navigation

Skelerealms includes an experimental **granular navigation** layer for actors that
are outside the loaded scene. It is a low-resolution graph, not a replacement for
Godot's navmesh: on-screen movement still uses physics or `NavigationAgent3D`,
while off-screen NPCs follow nodes so they arrive where the player expects them.

> **Status:** the runtime classes and A* path calculator are implemented under
> `scripts/granular_navigation/`, but `NavMaster` is not registered as an autoload
> in the bundled example. Add it to the scene tree (or as an autoload in your game)
> to enable the system. Treat cross-scene navigation as experimental until your
> game has integration tests for it.

## Classes

| Class | Role |
|---|---|
| `NavMaster` | Owns all worlds, loads network resources on `GameInfo.game_started`, calculates A* paths across worlds, serializes connections for saves. |
| `NavWorld` | One world's KD-tree of nodes. |
| `NavNode` | A single graph node with connections and costs. `RefCounted`, not a scene node. |
| `NavPoint` | A lightweight `(world, position)` pair used as path endpoints. |
| `NavigatorComponent` | Entity component that requests a path from the entity to a `NavPoint`. |
| `PortalEdge` | Connects nodes across worlds through doors/portals. |
| `NavDebugDraw` | Debug overlay for worlds and nodes. |

The graph is deliberately cheap: nodes are `RefCounted` and stored in a KD-tree, so
thousands of off-screen actors do not require thousands of `Node3D`s.

## Enabling it

Add a `NavMaster` node to your game scene or autoloads. Its `_ready()` sets the
static `instance`, connects to `GameInfo.game_started`, registers itself for save
data and loads every network resource under `skelerealms/networks_path` (default
`res://networks`).

```gdscript
# Autoload or game bootstrap
var nav_master := NavMaster.new()
add_child(nav_master)
```

If you use the example project as a starting point, add the node yourself; the
current minimal example does not include one.

## Authoring networks

A network is a `Network` resource containing points, edges and portals. Author it
with the network editor utilities under `scripts/network/` (or construct the
resources in code), then save the `.tres` under `res://networks` or whatever
`skelerealms/networks_path` points to.

Rules of thumb:

- Place points on walkable ground at roughly body-width intervals.
- Connect points that share a walkable path; costs are in world units.
- Use portals for doors and world-to-world transitions.
- Keep a point near each spawn, door and schedule destination.
- Keep one node graph per world; `NavWorld` owns the KD-tree.

If a portal's destination world is not loaded yet, `NavMaster` defers the edge and
retries after later networks load. Pending edges are reported as warnings.

## Calculating a path

```gdscript
var start := NavPoint.new(entity.world, entity.position)
var destination := NavPoint.new(&"tavern", Vector3(12, 0, -4))
var path: Array[NavPoint] = NavMaster.instance.calculate_path(start, destination)

if path.is_empty():
    # No route: fall back to local movement or idle behaviour.
    pass
```

`NavigatorComponent` wraps the common case:

```gdscript
@onready var navigator: NavigatorComponent = entity.get_component("NavigatorComponent")
var path := navigator.calculate_path_to(destination)
```

Paths are arrays of `NavPoint`s. Follow them with your movement module; the
framework does not move puppets for you.

## Simulation distance

`skelerealms/granular_navigation_sim_distance` (default `1000.0`) controls how far
an actor may be from the player before granular simulation stops and the actor
simply idles. Lower it for performance, raise it for more persistent patrols.

## Limitations

- It is not a navmesh. It does not handle dynamic obstacles or local avoidance.
- Across worlds the A* heuristic is zero (Dijkstra), so cross-world searches
  expand more nodes. Within a world it is straight-line distance, which is only
  admissible when edge costs are at least the distance between their nodes;
  author cheaper-than-distance edges and routes may not be the shortest.
- Networks are inserted into each world's KD-tree in median order, so a road
  authored as a sorted line of points still builds a shallow tree.
  `nearest_point()` is an exact nearest-neighbour search.
- Too many actors pathing at once is expensive. Budget the number of off-screen
  simulated actors.
- The example host does not register `NavMaster`; integration is a game-side step.
- The on-screen movement layer is game-specific. This system only supplies the
  route.

## Tests

`tests/test_navigation_maps.gd` covers network loading, world mapping and mapping
edge cases. `tests/test_perf_optimizations.gd` covers the binary heap used by the A*
open set. Add integration coverage in your game for portal traversal and schedule
destinations.