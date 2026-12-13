# Inventory, maps, conversations, settlements and followers

These optional systems are part of the Skelerealms addon. They share the normal
entity registry and SaveSystem. Run `res://engine_features.tscn` in a prepared
example host to try them together.

| Control | Demo action |
| --- | --- |
| I | Inspect the player's inventory. A nearby recruited guard can receive gear. |
| M | Open the local map. Left click places a waypoint, right click clears it. |
| O | Review the session’s mods, record overrides, and load problems. |
| T | Talk to the nearby guard with a zoomed conversation camera. |
| R / H | Recruit or dismiss the nearby guard, or switch between following and waiting. |
| B / C | Build the workbench near its site, or open its storage after construction. |
| F5 / F9 | Save and reload. |
| Esc | Close the current panel or end the conversation. |

## Inventory and containers

Attach `SKInventoryBrowser` to a UI scene or register it with the UI service.
Call `bind_inventory(source, destination)` with InventoryComponents. The menu
filters item names, shows ammo and balances, and uses the item's equipment slots.
It supports equip, unequip, drop, and transfers. For two-way browsing, swap the
source and destination. To enforce game-specific rules, pass a transfer callable
that takes the selected RefID and returns success.

`InventoryComponent.item_capacity` counts item references. The default -1 keeps
older inventories unlimited. Ammo and currency use their existing separate pools.
Companion carry limits also apply to incoming gear. Existing items are retained
when a capacity is lowered. Use `transfer_item_to` for storage and trading.

## World map and minimap

Give `SKMapView` and `SKMinimap` the same `SKMapManager` and an active player
Node3D. Set `world_bounds` in metres on the X/Z plane and optionally supply a
matching overhead texture. Marker coordinates, player direction and waypoints
share that projection. The minimap follows the player and ignores mouse input.
An empty `world_id` tracks GameInfo's current world.

Enable `persist_exploration` on a uniquely named map manager to save discovery
and one waypoint per world. Scene marker registration stays separate. For
discovery, call `discover(world, location)` when the player reaches an authored
point or crosses a cell boundary. Waypoint clicks set X/Z with Y at zero. Resolve
height or navigation in the game before using the position for traversal.

## Conversation framing

Place `SKDialogueCamera` in the viewport with the player camera. Start a
DialogueSystem session, then call `focus(speaker_puppet)`. Set `eye_offset` for
the model, or pass a head marker and use a zero offset. The camera blends its aim
and field of view toward the speaker. Call `focus` again when dialogue changes
speakers. Ending dialogue, restoring a save, unloading the target, or changing
worlds releases the framed camera.

`SKConversationPanel` is an optional stock dialogue menu. Set its `service` and
register it under its `menu_key` to pause the game while showing choices.

## Settlement construction and follower homes

Give each `SKSettlement` a unique node name, world ID, a socket container with
named Marker3D children, and `SKSettlementBlueprint` resources. A blueprint names
the scene, optional currency and cost, and any socket restrictions. Call
`build(socket_id, blueprint_id, payer)` to occupy an empty socket. Occupied or
invalid sockets do not debit the wallet. `dismantle` frees the socket. Saving
records blueprint IDs by socket, and restore recreates buildings without a
second payment.

Assign an InventoryComponent on a persistent entity to `storage`. Use
`transfer_storage(owner, item_id, deposit)` for deposits and withdrawals. Assign
an authored `home` marker and use `assign_companion_home` to give a follower a
dismissal destination.

Attach `CompanionComponent` to an NPC entity and `CompanionFollowModule` to its
NPCComponent. Use CompanionSystem to recruit, follow, wait, dismiss, or transfer
gear. Recruitable NPCs can carry an InventoryComponent. Recruited followers stay
in the roster during entity-cache cleanup. Following uses a trailing distance,
yields to combat, and uses nearby navigation when available for catch-up after
travel. Recruited followers keep their order and assigned home in their entity save.

The stock settlement uses authored sockets. Free placement, building damage,
settler jobs and settlement economy can be layered on the same save and
inventory contracts.

## Discovery layers

Register authored X/Z rectangles with `register_discovery_region(world, id,
bounds)` before loading saves. Reveal a region by ID with `discover()` or
reveal the regions under the player with `discover_at_position()`. Use
small rectangles for routes you want to reveal in sections.

For worlds with registered regions, the stock map and minimap draw terrain
and markers only on revealed ground. They hide the player arrow outside
that ground, and the minimap uses its fixed overview bounds until it can
follow the player again. When a game requires a navigation device, set
`show_player_position`, `show_waypoint`, and `allow_waypoints` as appropriate
for each view. The minimap is read-only by default.

The map manager rejects new waypoints outside revealed ground and drops
invalid saved pins on restore. Exploration saves store discovery IDs and
the waypoint. Region rectangles are authored scene data. Worlds with no
registered regions keep their existing unrestricted map behavior.
