class_name SKLTLeveledPool
extends SKLTWeightedPool
## Rolls weighted items unlocked by the authored level or the player's level.

enum LevelSource { AUTHORED, PLAYER }

@export var level_source:LevelSource = LevelSource.AUTHORED
## The roll level in Authored mode and fallback if no player level is available.
@export_range(1, 100, 1, "or_greater") var authored_level:int = 1
## Include only the highest available minimum-level tier.
@export var highest_tier_only := false


func resolve() -> SKLootTable.LootTableResult:
	return resolve_at_level(_roll_level())


func resolve_at_level(level:int) -> SKLootTable.LootTableResult:
	var entries := eligible_entries_at_level(get_children(), level, highest_tier_only)
	var total := 0.0
	for entry in entries:
		total += entry.weight
	if not is_finite(total):
		return SKLootTable.LootTableResult.new()
	return _roll_entries(entries)


static func eligible_entries_at_level(children:Array[Node], level:int, highest_tier_only:bool) -> Array[SKLTWeightedItem]:
	var entries:Array[SKLTWeightedItem] = []
	var highest := 1
	for child in children:
		var item := child as SKLTLeveledItem
		if not item or item.minimum_level < highest or item.minimum_level > maxi(level, 1):
			continue
		if not is_finite(item.weight) or item.weight <= 0.0:
			continue
		if highest_tier_only and item.minimum_level > highest:
			highest = item.minimum_level
			entries.clear()
		entries.append(item)
	return entries


func _roll_level() -> int:
	var manager := SKEntityManager.instance
	if level_source == LevelSource.PLAYER and is_instance_valid(manager):
		for entity in manager.entities.values():
			if is_instance_valid(entity) and entity.has_component("PlayerComponent"):
				var skills := entity.get_node_or_null(^"SkillsComponent") as SkillsComponent
				if skills:
					return maxi(skills.level, 1)
	return maxi(authored_level, 1)
