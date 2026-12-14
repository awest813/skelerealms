class_name SKSpawnTrackerManager
extends Node
## Manages persistence of [NPCSpawnPoint.spawn_tracker] across save/load cycles.
## Registers with the [code]savegame_other[/code] group so the save system
## automatically serializes and restores spawn state.


static var instance: SKSpawnTrackerManager


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and instance == self:
		instance = null


func _ready() -> void:
	name = "SpawnTrackerManager"
	instance = self
	add_to_group("savegame_other")


## Serialize the spawn tracker dictionary for the save system.
## Legacy integer keys are converted to strings for JSON.
func save() -> Dictionary:
	var data := {}
	for key in NPCSpawnPoint.spawn_tracker:
		data[str(key)] = NPCSpawnPoint.spawn_tracker[key]
	return {"spawn_tracker": data}


## Restore spawn tracker state from a save file.
func load_data(data: Dictionary) -> void:
	NPCSpawnPoint.spawn_tracker.clear()
	var tracker_data: Dictionary = data.get("spawn_tracker", {})
	for key in tracker_data:
		var text := str(key)
		if text.is_valid_int():
			NPCSpawnPoint.spawn_tracker[text.to_int()] = tracker_data[key]
		elif text.begins_with(NPCSpawnPoint.CELL_KEY_PREFIX) or text.begins_with(NPCSpawnPoint.WORLD_KEY_PREFIX):
			NPCSpawnPoint.spawn_tracker[text] = tracker_data[key]


## Reset spawn tracker to empty (new game or missing save entry).
func reset_data() -> void:
	NPCSpawnPoint.spawn_tracker.clear()


func _exit_tree() -> void:
	NPCSpawnPoint.spawn_tracker.clear()
