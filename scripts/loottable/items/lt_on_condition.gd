class_name SKLTOnCondition
extends SKLootTableItem
## Rolls its child [SKLootTable] only when [member condition] is true.
##
## The condition is a Godot [Expression] evaluated against this node, so it
## can call the helpers below, for example:
## [codeblock]
## player_level() >= 10 and not has_perk("scrounger")
## quest_status("main_03") == "complete"
## roll() < 0.5
## [/codeblock]


@export_multiline var condition:String = ""
## The wrapped table (also found automatically as the first child).
var items:SKLootTable:
	get:
		return _sub_table()


func resolve() -> SKLootTable.LootTableResult:
	var table := _sub_table()
	if table == null or not _check_condition():
		return SKLootTable.LootTableResult.new()
	var o:SKLootTable.LootTableResult = SKLootTable.LootTableResult.new()
	table._collect()
	for i:SKLootTableItem in table.items:
		o.concat(i.resolve())
	return o


func _check_condition() -> bool:
	if condition.strip_edges() == "":
		return false
	var e:Expression = Expression.new()
	var err:int = e.parse(condition)
	if not err == OK:
		push_error("Loot table script error: %s" % e.get_error_text())
		return false
	var res = e.execute([], self)
	if e.has_execute_failed():
		push_error("Loot table script execution failed: %s" % condition)
		return false
	if res is bool:
		return res
	push_warning("Loot table condition should return a bool: %s" % condition)
	return bool(res) if res != null else false


func validate() -> Array[String]:
	var issues:Array[String] = []
	if _sub_table() == null: issues.append("needs an SKLootTable child")
	if condition.strip_edges() == "": issues.append("empty condition never rolls")
	elif Expression.new().parse(condition) != OK: issues.append("condition does not parse")
	return issues


# ── Helpers callable from conditions ─────────────────────────────────────


## The player entity, or null.
func player() -> SKEntity:
	var covens := _autoload(&"CovenSystem")
	return covens.find_player() as SKEntity if covens else null


## The player's character level (0 without one).
func player_level() -> int:
	var p := player()
	var skills := p.get_node_or_null(^"SkillsComponent") as SkillsComponent if p else null
	return skills.level if skills else 0


## The player's effective skill level.
func player_skill(skill:String) -> int:
	var p := player()
	var skills := p.get_node_or_null(^"SkillsComponent") as SkillsComponent if p else null
	return skills.get_effective_skill(StringName(skill)) if skills else 0


## Whether the player holds a perk.
func has_perk(perk_id:String) -> bool:
	var p := player()
	var perks := _autoload(&"PerkSystem")
	return p != null and perks != null and perks.entity_has_perk(p, StringName(perk_id))


## A quest's status string (see [method QuestSystem.get_quest_status]).
func quest_status(quest_id:String) -> String:
	var quests := _autoload(&"QuestSystem")
	return str(quests.get_quest_status(StringName(quest_id))) if quests else ""


## Loot-table random float in [0, 1), honouring [member SKLootTable.rng].
func roll() -> float:
	return SKLootTable.roll()


# Autoloads are looked up at run time rather than named: naming them here
# breaks the editor's deep reload of loot scenes (world audit).
static func _autoload(autoload_name:StringName) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath(String(autoload_name))) if tree and tree.root else null
