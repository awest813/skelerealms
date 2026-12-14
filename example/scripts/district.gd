extends Node3D
## Outdoor integration district. The root owns durable changes; cell nodes are disposable.

const Cell := preload("res://scripts/district_cell.gd")
const WORLD_ID := &"burnside_district"
const QUEST_ID := &"burnside_dispatch"
const CAMP_ID := &"burnside_0"
const SENTRY_ID := &"burnside_sentry"
const PACKET_ID := &"burnside_packet"
const SENTRY_SCENE := preload("res://entities/burnside_sentry.tscn")
const PACKET_SCENE := preload("res://entities/burnside_packet.tscn")
const START := Vector3(16, 3, 32)
@export_range(6, 32) var columns := 6
@export_range(1, 32) var rows := 1

@export var save_slot := "burnside_district"
var ready_to_play := false
var restoring := false
var manager:SKEntityManager
var sentry_disabled:bool:
	get: return _sentry_vitals().is_dead
var dispatch_recovered:bool:
	get: return manager.removed_entities.has(PACKET_ID)
var streamer:CellStreamer
var walker:CharacterBody3D
var scout:NavigationAgent3D
var map:SKMapManager
var camera:Camera3D
var automated := false
var drive := Vector2.ZERO
var fast := false
var _camp:Node3D
var _hud:Label
var _message := "Find the sentry and recover the dispatch."
var _pulse := CombatAction.new()

func _ready() -> void:
	add_to_group("savegame_other")
	GameInfo.world = WORLD_ID
	manager = SKEntityManager.new()
	add_child(manager)
	# A new district begins from its authored templates. Use the entity resolver
	# after explicit restore, when it has the chosen slot's snapshot.
	manager.add_entity(SENTRY_SCENE)
	manager.add_entity(PACKET_SCENE)
	map = SKMapManager.new()
	map.name = "BurnsideMap"
	map.persist_exploration = true
	add_child(map)
	_pulse.action_type = CombatAction.ActionType.RANGED
	_pulse.crit_chance = 0
	_pulse.hitscan_range = 7
	_pulse.base_damage.assign({&"pulse": 50.0})
	_register_quest()
	_make_player()
	_make_presentation()
	streamer = CellStreamer.new()
	streamer.origin_update_distance = 12
	streamer.origin_poll_interval = 0.05
	add_child(streamer)
	streamer.origin_updated.connect(func(_position:Vector3): _sync_camp())
	var space := WorldspaceDefinition.new()
	space.id = WORLD_ID
	space.cell_size = Cell.SIZE
	space.active_radius = 1
	space.preload_radius = 2
	for row in rows:
		for column in columns:
			var cell := CellDefinition.new()
			cell.id = cell_id(Vector2i(column, row))
			cell.grid_position = Vector2i(column, row)
			cell.scene_path = "res://district_cell.tscn"
			space.cells.append(cell)
	streamer.start(space)
	streamer._manager.max_cached_chunks = 5 if rows == 1 else 25
	await _mount_player_area()
	ready_to_play = true

func cell_id(coords:Vector2i) -> StringName:
	return StringName("burnside_%d" % coords.x if coords.y == 0 else "burnside_%d_%d" % [coords.x, coords.y])

func _register_quest() -> void:
	var definition := QuestDefinition.new()
	definition.id = QUEST_ID
	definition.quest_name = "Burnside Dispatch"
	var disable := QuestNodeDefinition.new()
	disable.id = &"disable_sentry"
	disable.description = "Disable the camp sentry."
	disable.target_id = SENTRY_ID
	disable.trigger_type = "kill"
	var recover := QuestNodeDefinition.new()
	recover.id = &"recover_dispatch"
	recover.description = "Recover the dispatch from the camp."
	recover.trigger_type = "pickup"
	recover.target_id = PACKET_ID
	recover.prerequisites = [disable.id]
	definition.nodes = [disable, recover]
	definition.start_node_ids = [disable.id]
	definition.completion_node_ids = [recover.id]
	QuestSystem.register_quest(definition)
	QuestSystem.activate_quest(QUEST_ID)

func _make_player() -> void:
	walker = CharacterBody3D.new()
	walker.position = START
	walker.floor_snap_length = 0.6
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.6
	var collider := CollisionShape3D.new()
	collider.shape = capsule
	collider.position.y = 0.8
	walker.add_child(collider)
	_box(walker, Vector3(0, 0.8, 0), Vector3(0.7, 1.5, 0.7), Color("#f8c465"))
	add_child(walker)
	scout = NavigationAgent3D.new()
	walker.add_child(scout)
	# Top-down chase view keeps the extent of streamed geometry visible.
	camera = Camera3D.new()
	camera.position = Vector3(0, 26, 31)
	camera.rotation.x = -0.7
	camera.far = 190
	walker.add_child(camera)
	camera.current = true
	GameInfo.world_origin = walker

func _make_presentation() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#a6bec4")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#a6bec4")
	environment.environment.ambient_light_energy = 0.65
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, -32, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_color_override("font_outline_color", Color("#182322"))
	_hud.add_theme_constant_override("outline_size", 6)
	canvas.add_child(_hud)

func _physics_process(delta:float) -> void:
	if not ready_to_play or restoring:
		return
	var input := drive if automated else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var speed := 28.0 if (fast if automated else Input.is_physical_key_pressed(KEY_SHIFT)) else 5.0
	var target := Vector3(clampf(walker.position.x + input.x * speed * delta, 1, columns * Cell.SIZE - 1), 0,
		clampf(walker.position.z + input.y * speed * delta, 1, rows * Cell.SIZE - 1))
	var velocity := (target - Vector3(walker.position.x, 0, walker.position.z)) / delta
	velocity.y = walker.velocity.y - 18.0 * delta
	walker.velocity = velocity
	walker.move_and_slide()
	_discover_position()

func _discover_position() -> void:
	var coords := SKChunkUtils.world_to_chunk_coords(walker.position, Cell.SIZE)
	map.discover(WORLD_ID, cell_id(coords))

func _process(_delta:float) -> void:
	if not ready_to_play:
		return
	var waypoint:Variant = map.get_waypoint(WORLD_ID)
	var guidance := ""
	if waypoint is Vector3:
		var offset:Vector3 = waypoint - walker.position
		guidance = " · waypoint %.0f m (%s, %s)" % [
			Vector2(offset.x, offset.z).length(),
			"%.0f m %s" % [absf(offset.x), "east" if offset.x >= 0 else "west"],
			"%.0f m %s" % [absf(offset.z), "south" if offset.z >= 0 else "north"]]
	_hud.text = "BURNSIDE DISTRICT · %d / %d explored%s\nWASD move · Shift sprint · E interact · P toggle pin · F5 save · F9 load\n%s" % [
		map.discovered_count(WORLD_ID), columns * rows, guidance, _message]

func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play or restoring or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_E: interact()
		KEY_P:
			if map.get_waypoint(WORLD_ID) == null:
				map.set_waypoint(WORLD_ID, walker.position)
			else:
				map.clear_waypoint(WORLD_ID)
		KEY_F5: _message = "Saved." if SaveSystem.save(save_slot) else "Save failed."
		KEY_F9: _message = "Restoring district…" if SaveSystem.load_slot(save_slot) else "No readable save."
		KEY_ESCAPE:
			# No pause menu here: Esc returns to the title screen when one exists.
			if ResourceLoader.exists("res://launcher.tscn"):
				get_tree().change_scene_to_file("res://launcher.tscn")

func interact() -> bool:
	if not ready_to_play or restoring or not is_instance_valid(_camp):
		return false
	var interaction_point := Vector3(32, Cell.height_at(32), 34)
	if walker.position.distance_to(interaction_point) > 4:
		return false
	if not sentry_disabled:
		var start := walker.position + Vector3.UP
		var target := manager.get_entity(SENTRY_ID).position + Vector3.UP
		var exclusions:Array[RID] = [walker.get_rid()]
		HitPipeline.resolve_hitscan(get_world_3d().direct_space_state, start, target - start, _pulse,
			"", &"burnside_pulse", exclusions)
		if not sentry_disabled:
			_message = "Sentry health %.0f. Press E to fire again." % _sentry_vitals().vitals.health
			return true
		QuestSystem.report_kill(SENTRY_ID)
		_message = "Sentry disabled. Press E to recover the dispatch."
	elif not dispatch_recovered:
		manager.remove_entity(PACKET_ID)
		QuestSystem.report_pickup(PACKET_ID)
		_message = "Dispatch recovered. Follow the road east, then return to the camp."
	else:
		return false
	_sync_camp(true)
	return true

func _sentry_vitals() -> VitalsComponent:
	return manager.get_entity(SENTRY_ID).get_node("VitalsComponent") as VitalsComponent

func _mount_player_area() -> void:
	streamer.origin_node = null
	await streamer.update_origin(walker.position)
	await get_tree().physics_frame
	_sync_camp()
	streamer.origin_node = walker

func _sync_camp(refresh:bool = false) -> void:
	# Cell scenes own the view and hurtbox. The entity registry owns gameplay state.
	var cell := streamer.get_mounted_cell(CAMP_ID)
	if is_instance_valid(_camp):
		if _camp.get_parent() == cell and not refresh:
			return
		_camp.free()
		_camp = null
	if cell == null:
		return
	_camp = Node3D.new()
	_camp.position = Vector3(0, Cell.height_at(32), 8)
	cell.add_child(_camp)
	_box(_camp, Vector3(0, 1.5, 2), Vector3(7, 3, 4), Color("#89745d"))
	if not sentry_disabled:
		var sentry_position := manager.get_entity(SENTRY_ID).position - _camp.global_position + Vector3.UP
		var sentry := _box(_camp, sentry_position, Vector3(0.7, 2, 0.7), Color("#b9473c"))
		sentry.name = "Sentry"
		var hurtbox := SKHurtbox.new()
		hurtbox.owner_entity_ref = SENTRY_ID
		hurtbox.collision_layer = 4
		hurtbox.collision_mask = 0
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.7, 2, 0.7)
		collision.shape = shape
		hurtbox.add_child(collision)
		sentry.add_child(hurtbox)
	if not dispatch_recovered:
		var packet_position := manager.get_entity(PACKET_ID).position - _camp.global_position
		var packet := _box(_camp, packet_position, Vector3(0.8, 0.7, 0.8), Color("#d6b050"))
		packet.name = "Dispatch"

func _box(parent:Node3D, position_value:Vector3, size:Vector3, color:Color) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	visual.mesh = mesh
	visual.position = position_value
	parent.add_child(visual)
	return visual

func save() -> Dictionary:
	return {"x": walker.position.x, "z": walker.position.z}

func load_data(data:Dictionary) -> void:
	restoring = true
	# Import the two flags written by the original district fixture.
	if data.get("sentry_disabled", false) == true:
		_sentry_vitals().set_health(0)
		if data.get("dispatch_recovered", false) == true and not dispatch_recovered:
			manager.get_entity(PACKET_ID)
			manager.remove_entity(PACKET_ID)
	var x := _coordinate(data.get("x"), START.x, columns * Cell.SIZE - 1)
	var z := _coordinate(data.get("z"), START.z, rows * Cell.SIZE - 1)
	walker.position = Vector3(x, Cell.height_at(x) + 0.2, z)
	walker.velocity = Vector3.ZERO
	await _mount_player_area()
	_sync_camp(true)
	_discover_position()
	_message = "Dispatch already recovered." if dispatch_recovered else "Find the sentry and recover the dispatch."
	restoring = false

func _coordinate(value:Variant, fallback:float, upper:float) -> float:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
		return fallback
	return clampf(float(value), 1, upper)

func reset_data() -> void:
	load_data({})

func _exit_tree() -> void:
	QuestSystem.unregister_quest(QUEST_ID)
	if GameInfo.world_origin == walker:
		GameInfo.world_origin = null
