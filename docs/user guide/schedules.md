# Schedules 

Skelerealms comes with a schedule/NPC routines system. It's used by adding a `Schedule` node underneath an `NPCComponent`, and adding a number of `ScheduleEvent`s underneath.  

`ScheduleEvents` are nodes that can influence what an NPC does at different times of day, and are roughly equivalent to Creation Engine's "AI Packages" feature, but limited to the "routines" aspect of the feature. This class is meant to be inherited with your own functionality. For an example of how this is done, see the built-in `SandboxSchedule`. The `SandboxSchedule` is perhaps confusingly named, but it is used for NPCs idle behaviors during a set time - for example, milling about in their house during the evening. The "Sandbox" name is inherited from Creation Kit's name for the same idea.  

Most of the properties are documented or self-explanatory. For them to be considered, the current time of day must be between the times described in `from` and `to`. The timestamps can be adjusted to inform to what degree the timestamps must be matched, so NPCs can, for example, do a schedulke every day, or only on certain days. `ScheduleConditions` can also be added to only allow events to happen if certain conditions are met - for example, only having certain behavior happen when a quest is complete.  

Window rules:

- `from` is inclusive and `to` is exclusive. A window whose `to` is earlier than its `from` wraps (22:00 → 06:00 is overnight).
- Equal bounds (00:00 → 00:00) mean the whole cycle, not an empty window.
- When the clock leaves every window, the NPC's current event gets `on_event_ended()` (so a `SandboxSchedule` releases its idle point) and `schedule_updated(null)` fires once, not every minute.

### Routes and arrival

`NPCComponent.set_destination()` follows a granular route. Off-scene NPCs walk point to point at `_walk_speed` and step through doors instantly (each side of a door lives in a different world). In-scene NPCs skip ahead to a nearby door or destination and otherwise follow the route point by point. A puppet that spawns mid-route resumes toward the current point. `destination_reached` fires once when the last point is reached, and the target is cleared.
