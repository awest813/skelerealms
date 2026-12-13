extends Node3D
## Outdoor integration district. The root owns durable changes; cell nodes are disposable.

const Cell := preload("res://scripts/district_cell.gd")
const WORLD_ID := &"burnside_district"
const QUEST_ID := &"burnside_dispatch"
const CAMP_ID := &"burnside_0"
const START := Vector3(16, 3, 32)
const CELL_COUNT := 6

@export var save_slot := "burnside_district"
var ready_to_play := false
var restoring := false
var sentry_disabled := false
var dispatch_recovered := false
var streamer:CellStreamer
var walker:CharacterBody3D
var scout:NavigationAgent3D
var camera:Camera3D
var automated := false
var drive := Vector2.ZERO
var fast := false
var _camp:Node3D
var _hud:Label
var _message := "Find the sentry and recover the dispatch."

func _ready() -> void:
	add_to_group("savegame_other")
	GameInfo.world = WORLD_ID
	# SaveSystem coordinates restoration through the active entity registry,
	# even in a scene whose current durable objects are world-level records.
	add_child(SKEntityManager.new())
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
	for index in CELL_COUNT:
		var cell := CellDefinition.new()
		cell.id = StringName("burnside_%d" % index)
		cell.grid_position = Vector2i(index, 0)
		cell.scene_path = "res://district_cell.tscn"
		space.cells.append(cell)
	streamer.start(space)
	streamer._manager.max_cached_chunks = 5
	await _mount_player_area()
	ready_to_play = true

func _register_quest() -> void:
	var definition := QuestDefinition.new()
	definition.id = QUEST_ID
	definition.quest_name = "Burnside Dispatch"
	var disable := QuestNodeDefinition.new()
	disable.id = &"disable_sentry"
	disable.description = "Disable the camp sentry."
	disable.target_id = &"burnside_sentry"
	var recover := QuestNodeDefinition.new()
	recover.id = &"recover_dispatch"
	recover.description = "Recover the dispatch from the camp."
	recover.trigger_type = "pickup"
	recover.target_id = &"burnside_packet"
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
	var target := Vector3(clampf(walker.position.x + input.x * speed * delta, 1, CELL_COUNT * Cell.SIZE - 1), 0,
		clampf(walker.position.z + input.y * speed * delta, 1, Cell.SIZE - 1))
	var velocity := (target - Vector3(walker.position.x, 0, walker.position.z)) / delta
	velocity.y = walker.velocity.y - 18.0 * delta
	walker.velocity = velocity
	walker.move_and_slide()

func _process(_delta:float) -> void:
	if not ready_to_play:
		return
	_hud.text = "BURNSIDE DISTRICT · %d / %d cells mounted\nWASD move · Shift fast travel test · E interact · F5 save · F9 load · Esc menu\n%s" % [
		streamer.loaded_cells().size(), CELL_COUNT, _message]

func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play or restoring or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_E: interact()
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
		sentry_disabled = true
		QuestSystem.report_custom(&"burnside_sentry")
		_message = "Sentry disabled. Press E to recover the dispatch."
	elif not dispatch_recovered:
		dispatch_recovered = true
		QuestSystem.report_pickup(&"burnside_packet")
		_message = "Dispatch recovered. Follow the road east, then return to the camp."
	else:
		return false
	_sync_camp(true)
	return true

func _mount_player_area() -> void:
	streamer.origin_node = null
	await streamer.update_origin(walker.position)
	await get_tree().physics_frame
	_sync_camp()
	streamer.origin_node = walker

func _sync_camp(refresh:bool = false) -> void:
	# Cell scenes have no persistent gameplay authority. Build the camp view from saved flags.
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
		var sentry := _box(_camp, Vector3(-1.5, 1, -4), Vector3(0.7, 2, 0.7), Color("#b9473c"))
		sentry.name = "Sentry"
	if not dispatch_recovered:
		var packet := _box(_camp, Vector3(1.5, 0.35, -4), Vector3(0.8, 0.7, 0.8), Color("#d6b050"))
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
	return {"x": walker.position.x, "z": walker.position.z,
		"sentry_disabled": sentry_disabled, "dispatch_recovered": dispatch_recovered}

func load_data(data:Dictionary) -> void:
	restoring = true
	sentry_disabled = data.get("sentry_disabled", false) == true
	dispatch_recovered = sentry_disabled and data.get("dispatch_recovered", false) == true
	var x := _coordinate(data.get("x"), START.x, CELL_COUNT * Cell.SIZE - 1)
	var z := _coordinate(data.get("z"), START.z, Cell.SIZE - 1)
	walker.position = Vector3(x, Cell.height_at(x) + 0.2, z)
	walker.velocity = Vector3.ZERO
	await _mount_player_area()
	_sync_camp(true)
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
