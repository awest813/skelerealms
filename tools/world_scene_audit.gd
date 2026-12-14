@tool
extends RefCounted
## Reads authored world content, including scene inheritance and instance overrides.

const DOOR_SCRIPT_PATH := "res://addons/skelerealms/scripts/world_objects/door.gd"
const SPAWN_SCRIPT_PATH := "res://addons/skelerealms/scripts/points/spawn_point.gd"
const ENTITY_SCRIPT_PATH := "res://addons/skelerealms/scripts/entities/entity.gd"
const LOOT_ROOT := "res://addons/skelerealms/scripts/loottable/"
const LOOT_ITEM := LOOT_ROOT + "skloottableitem.gd"
const LOOT_TABLE := LOOT_ROOT + "skloottable.gd"
const LOOT_ENTRIES := LOOT_ROOT + "items/"
const TerrainEdges := preload("res://addons/skelerealms/tools/terrain_edge_check.gd")
const Grid := preload("res://addons/skelerealms/tools/world_editor_grid.gd")
const CellNavigation := preload("res://addons/skelerealms/tools/cell_navigation.gd")
const ITEM_FIELDS := {
	"lt_item.gd": "data", "lt_weighted_item.gd": "data", "lt_itemchance.gd": "item",
	"lt_item_entity.gd": "item", "lt_itementry.gd": "item",
	"lt_leveled_item.gd": "data",
}
const PROPERTIES := [
	&"script", &"destination_instance", &"persistence_id", &"templates",
	&"data", &"item", &"weight", &"picks", &"chance", &"currency", &"condition",
	&"enabled", &"navigation_layers", &"navigation_mesh",
	&"authored_level", &"minimum_level",
]


static func inspect_scene(path:String, world_index:Dictionary, terrain_tiles:Variant = null,
		arrival_layouts:Dictionary = {}) -> Array[Dictionary]:
	var issues:Array[Dictionary] = []
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	if not scene:
		return issues
	if terrain_tiles != null:
		var tile := TerrainEdges.inspect_state(scene.get_state())
		if not tile.is_empty():
			terrain_tiles[path] = tile
	var nodes:Dictionary[String, Dictionary] = {}
	var children:Dictionary[String, Array] = {}
	var spawn_ids:Dictionary[StringName, String] = {}
	var duplicate_ids:Dictionary[StringName, bool] = {}
	_collect_properties(scene.get_state(), ".", nodes, children)
	for node_path in nodes:
		var properties := nodes[node_path]
		if properties.get("node_type") == &"NavigationRegion3D":
			_check_navigation(node_path, properties, issues)
		var script := properties.get("script") as Script
		if not script:
			continue
		if _inherits_script(script, DOOR_SCRIPT_PATH):
			var destination := properties.get("destination_instance") as DoorInstance
			var issue := WorldValidator.door_destination_issue(destination, world_index)
			if issue.is_empty() and not arrival_layouts.is_empty():
				var matches:PackedStringArray = world_index[String(destination.world)]
				if matches.size() == 1:
					issue = _check_arrival_cell(destination, arrival_layouts.get(matches[0], {}))
			if not issue.is_empty():
				issue.node = node_path
				issue.subject = "Door"
				issues.append(issue)
		elif _inherits_script(script, SPAWN_SCRIPT_PATH):
			_check_spawn_templates(node_path, script, properties, issues)
			var id := StringName(properties.get("persistence_id", &""))
			if id.is_empty():
				continue
			if not spawn_ids.has(id):
				spawn_ids[id] = node_path
				continue
			var detail := "Multiple spawn points in this scene use persistence ID '%s'." % id
			if not duplicate_ids.has(id):
				_add_spawn_issue(issues, spawn_ids[id], "spawn_duplicate_id", detail)
				duplicate_ids[id] = true
			_add_spawn_issue(issues, node_path, "spawn_duplicate_id", detail)
		elif script.resource_path.begins_with(LOOT_ROOT):
			_check_loot(node_path, script.resource_path, properties, children.get(node_path, []), nodes, issues)
	return issues


static func _check_navigation(node_path:String, properties:Dictionary, issues:Array[Dictionary]) -> void:
	# Disabled regions can be deliberate. Only inspect authored, active regions.
	if not properties.get("enabled", true):
		return
	var issue := {node = node_path, subject = "Navigation Region"}
	var mesh := properties.get("navigation_mesh") as NavigationMesh
	if int(properties.get("navigation_layers", 1)) == 0:
		issue.type = "nav_no_layers"
		issue.detail = "Assign a navigation layer used by the agents that should walk here."
	elif not mesh:
		issue.type = "nav_missing_mesh"
		issue.detail = "Assign a NavigationMesh and use Bake & Check Navigation to generate walkable surfaces."
	elif mesh.get_polygon_count() == 0:
		issue.type = "nav_empty_mesh"
		issue.detail = "The saved NavigationMesh has no walkable polygons. Bake the cell and save the scene."
	else:
		var islands := CellNavigation.count_islands(mesh)
		if islands <= 1:
			return
		issue.type = "nav_disconnected_mesh"
		issue.detail = "The baked mesh contains %d disconnected islands. Check that every intended route is walkable, including routes that use navigation links." % islands
	issues.append(issue)


static func _check_arrival_cell(destination:DoorInstance, layout:Dictionary) -> Dictionary:
	if layout.is_empty():
		return {}
	var local:Vector3 = layout.inverse * destination.position
	var column := floorf(local.x / layout.size)
	var row := floorf(local.z / layout.size)
	var where := "outside the supported grid"
	var arrival:Dictionary = {}
	if is_finite(column) and is_finite(row) and column >= Grid.MIN_COORD and column <= Grid.MAX_COORD and row >= Grid.MIN_COORD and row <= Grid.MAX_COORD:
		var coords := SKChunkUtils.world_to_chunk_coords(local, layout.size)
		var grid:Dictionary = layout.grid
		var cell := grid.get(coords) as CellDefinition
		# An overlapping coordinate already has a layout finding.
		if grid.has(coords) and not cell:
			return {}
		if cell and not cell.interior and not cell.scene_path.strip_edges().is_empty():
			return {}
		where = "at cell (%d, %d)" % [coords.x, coords.y]
		arrival = {path = layout.path, coords = coords}
	return {type = "door_unstreamed_cell", arrival = arrival, detail = "Arrival in '%s' %s has no assigned exterior cell.\n%s\nRecapture the arrival from its destination cell." % [
		destination.world, where, layout.path,
	]}


static func _check_spawn_templates(node_path:String, script:Script, properties:Dictionary, issues:Array[Dictionary]) -> void:
	# A subclass may supply its own templates. Check its explicitly saved overrides.
	if script.resource_path != SPAWN_SCRIPT_PATH and not properties.has("templates"):
		return
	var options:Array = properties.get("templates", [])
	if options.is_empty():
		_add_spawn_issue(issues, node_path, "spawn_without_templates", "Assign at least one entity template.")
		return
	var has_valid_template := false
	var can_select := false
	for index in options.size():
		var option := options[index] as NPCTemplateOption
		if not option or not option.template:
			_add_spawn_issue(issues, node_path, "spawn_missing_template", "Option %d has no entity scene." % (index + 1))
			continue
		if not is_entity_scene(option.template):
			_add_spawn_issue(issues, node_path, "spawn_invalid_template", "Option %d needs a scene with an SKEntity root." % (index + 1))
			continue
		if not is_finite(option.chance) or option.chance < 0.0 or option.chance > 1.0:
			_add_spawn_issue(issues, node_path, "spawn_invalid_chance", "Set option %d to a chance between 0%% and 100%%." % (index + 1))
			continue
		has_valid_template = true
		can_select = can_select or option.chance > 0.0
	if has_valid_template and not can_select:
		_add_spawn_issue(issues, node_path, "spawn_never_selects", "Give a valid option a positive selection chance.")


static func _add_spawn_issue(issues:Array[Dictionary], node_path:String, type:String, detail:String) -> void:
	issues.append({node = node_path, type = type, detail = detail, subject = "Spawn Point"})


static func _check_loot(node_path:String, script_path:String, properties:Dictionary, children:Array,
		nodes:Dictionary[String, Dictionary], issues:Array[Dictionary]) -> void:
	var values_issue := _loot_values_issue(script_path, properties)
	if not values_issue.is_empty():
		_add_loot_issue(issues, node_path, values_issue.type, values_issue.detail)
	match script_path.trim_prefix(LOOT_ROOT):
		"skloottable.gd":
			for child_path:String in children:
				if _inherits_script(nodes[child_path].get("script") as Script, LOOT_ITEM):
					return
			_add_loot_issue(issues, node_path, "loot_empty", "Add at least one loot entry to this table.")
		"items/lt_on_condition.gd", "items/lt_xofitems.gd":
			if children.is_empty() or not _inherits_script(nodes[children[0]].get("script") as Script, LOOT_TABLE):
				_add_loot_issue(issues, node_path, "loot_missing_nested_table", "The first child must be a loot table.")
		"items/lt_weighted_pool.gd", "items/lt_leveled_pool.gd":
			var leveled := script_path.ends_with("/lt_leveled_pool.gd")
			var accepted := "lt_leveled_item.gd" if leveled else "lt_weighted_item.gd"
			var total := 0.0
			for child_path:String in children:
				var child := nodes[child_path]
				if _inherits_script(child.get("script") as Script, LOOT_ENTRIES + accepted):
					var weight:float = child.get("weight", 1.0)
					if weight > 0.0 and (not leveled or int(child.get("minimum_level", 1)) >= 1):
						total += weight
			if not is_finite(total) or total <= 0.0:
				_add_loot_issue(issues, node_path, "loot_unusable_pool", "Give the pool finite positive weights.")


static func _loot_values_issue(script_path:String, properties:Dictionary) -> Dictionary:
	if script_path.begins_with(LOOT_ENTRIES) and ITEM_FIELDS.has(script_path.get_file()):
		var scene := properties.get(ITEM_FIELDS[script_path.get_file()]) as PackedScene
		if not scene:
			return {type = "loot_missing_item", detail = "Assign an item entity scene."}
		if not is_entity_scene(scene):
			return {type = "loot_invalid_item", detail = "The item scene must have an SKEntity root."}
	match script_path.trim_prefix(LOOT_ROOT):
		"items/lt_itemchance.gd":
			var chance:float = properties.get("chance", 1.0)
			if not is_finite(chance) or chance < 0.0 or chance > 1.0:
				return {type = "loot_invalid_chance", detail = "Set the chance between 0% and 100%."}
		"items/lt_weighted_item.gd", "items/lt_leveled_item.gd":
			var weight:float = properties.get("weight", 1.0)
			if not is_finite(weight) or weight < 0.0:
				return {type = "loot_invalid_weight", detail = "Set a finite weight of zero or higher."}
			if int(properties.get("minimum_level", 1)) < 1:
				return {type = "loot_invalid_level", detail = "Set the item's minimum level to at least 1."}
		"items/lt_weighted_pool.gd", "items/lt_leveled_pool.gd":
			if int(properties.get("picks", 1)) < 1:
				return {type = "loot_invalid_picks", detail = "Set the pool to pick at least one item."}
			if int(properties.get("authored_level", 1)) < 1:
				return {type = "loot_invalid_level", detail = "Set the list's authored level to at least 1."}
		"items/lt_loottablecurrency.gd":
			if String(properties.get("currency", "")).strip_edges().is_empty():
				return {type = "loot_missing_currency", detail = "Enter the currency ID."}
		"items/lt_on_condition.gd":
			var condition: String = properties.get("condition", "")
			var expression := Expression.new()
			if not condition.is_empty() and expression.parse(condition) != OK:
				return {type = "loot_invalid_condition", detail = expression.get_error_text()}
	return {}


static func _add_loot_issue(issues:Array[Dictionary], node_path:String, type:String, detail:String) -> void:
	issues.append({node = node_path, type = type, detail = detail, subject = "Loot Node"})


static func _collect_properties(state:SceneState, prefix:String, nodes:Dictionary[String, Dictionary],
		children:Dictionary[String, Array]) -> void:
	var base := state.get_base_scene_state()
	if base:
		_collect_properties(base, prefix, nodes, children)
	for node_index in state.get_node_count():
		var relative := String(state.get_node_path(node_index)).trim_prefix("./")
		var node_path := prefix if relative.is_empty() or relative == "." else prefix.path_join(relative).trim_prefix("./")
		if not nodes.has(node_path) and node_path != ".":
			var parent := node_path.get_base_dir()
			var siblings:Array = children.get_or_add("." if parent.is_empty() else parent, [])
			var index := state.get_node_index(node_index)
			if index >= 0 and index < siblings.size():
				siblings.insert(index, node_path)
			else:
				siblings.append(node_path)
		var properties:Dictionary = nodes.get_or_add(node_path, {})
		if node_index > 0:
			var instance := state.get_node_instance(node_index)
			if instance:
				_collect_properties(instance.get_state(), node_path, nodes, children)
		var node_type := state.get_node_type(node_index)
		if not node_type.is_empty():
			properties.node_type = node_type
		for property_index in state.get_node_property_count(node_index):
			var key := state.get_node_property_name(node_index, property_index)
			if key in PROPERTIES:
				properties[key] = state.get_node_property_value(node_index, property_index)


static func is_entity_scene(scene:PackedScene) -> bool:
	if not scene:
		return false
	var state := scene.get_state()
	while state and state.get_node_count() > 0:
		for index in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"script":
				return _inherits_script(state.get_node_property_value(0, index) as Script, ENTITY_SCRIPT_PATH)
		state = state.get_base_scene_state()
	return false


static func _inherits_script(script:Script, base_path:String) -> bool:
	while script:
		if script.resource_path == base_path:
			return true
		script = script.get_base_script()
	return false
