extends "res://scripts/main.gd"
## Integrates the optional addon controls into the existing playable world.

var _service:SKUIService
var _inventory_browser:SKInventoryBrowser
var _map_manager:SKMapManager
var _map_page:SKMapView
var _minimap:SKMinimap
var _conversation_camera:SKDialogueCamera
var _settlement:SKSettlement
var _status:Label
var _placed_at_start := false
var _floor_plan:Texture2D


func _ready() -> void:
	super._ready()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_service = SKUIService.new()
	add_child(_service)
	_map_manager = SKMapManager.new()
	_map_manager.name = "DemoMap"
	_map_manager.persist_exploration = true
	add_child(_map_manager)
	_map_manager.add_marker(&"guard", Vector3(4, 0, 0), &"poi", "Guard", &"demo_world")
	_map_manager.add_marker(&"bench", Vector3(2, 0, 3), &"poi", "Build site", &"demo_world")
	_map_manager.add_marker(&"door", Vector3(0, 0, 8), &"door", "Door to east room", &"demo_world")
	var plan := Image.create_empty(240, 200, false, Image.FORMAT_RGBA8)
	plan.fill(Color("#172734"))
	plan.fill_rect(Rect2i(20, 0, 200, 200), Color("#324554"))
	plan.fill_rect(Rect2i(116, 165, 8, 18), Color("#708894"))
	_floor_plan = ImageTexture.create_from_image(plan)
	_map_page = SKMapView.new()
	_map_page.manager = _map_manager
	_map_page.position = Vector2(35, 70)
	_map_page.size = Vector2(500, 360)
	_map_page.world_bounds = Rect2(-12, -10, 24, 20)
	_map_page.map_texture = _floor_plan
	_map_page.world_id = &"demo_world"
	_service.register_menu(&"map", _map_page)
	_inventory_browser = SKInventoryBrowser.new()
	_inventory_browser.position = Vector2(35, 70)
	_inventory_browser.size = Vector2(560, 365)
	_service.register_menu(&"inventory", _inventory_browser)
	_inventory_browser.bind_inventory(_inventory(&"player"), _inventory(&"guard"))
	var conversation := SKConversationPanel.new()
	conversation.service = _service
	_service.register_menu(conversation.menu_key, conversation)
	conversation.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	conversation.offset_left = 20
	conversation.offset_right = 485
	conversation.offset_top = -176
	conversation.offset_bottom = -20
	_conversation_camera = SKDialogueCamera.new()
	add_child(_conversation_camera)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	_minimap = SKMinimap.new()
	_minimap.manager = _map_manager
	_minimap.local_range = 24
	_minimap.world_bounds = _map_page.world_bounds
	_minimap.map_texture = _floor_plan
	overlay.add_child(_minimap)
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_minimap.offset_left = -172
	_minimap.offset_right = -12
	_minimap.offset_top = 12
	_minimap.offset_bottom = 172
	_status = Label.new()
	_status.position = Vector2(12, 12)
	_status.add_theme_constant_override("outline_size", 6)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	overlay.add_child(_status)
	_status.text = "I Inventory   M Map   T Talk   R Recruit / dismiss   H Follow / wait   B Build bench   C Storage   O Mods"
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -35, 0)
	light.light_energy = 1.3
	add_child(light)
	_setup_settlement()


func _setup_settlement() -> void:
	var kit := SKSettlementBlueprint.new()
	kit.id = &"workbench"
	kit.display_name = "Workbench"
	kit.scene = preload("res://settlement_bench.tscn")
	kit.currency = &"credits"
	kit.cost = 10
	_settlement = SKSettlement.new()
	_settlement.name = "DemoSettlement"
	_settlement.world_id = &"demo_world"
	_settlement.blueprints.assign([kit])
	var sockets := Node3D.new()
	_settlement.add_child(sockets)
	_settlement.sockets = sockets
	var bench := Marker3D.new()
	bench.name = "Bench"
	bench.position = Vector3(2, 0, 3)
	sockets.add_child(bench)
	_settlement.home = bench
	entity_manager.add_entity(preload("res://entities/demo_settlement_storage.tscn"))
	_settlement.storage = _inventory(&"demo_settlement_storage")
	add_child(_settlement)
	_inventory(&"player").add_money(30, &"credits")


func _process(delta:float) -> void:
	if not get_tree().paused:
		super._process(delta)
	_map_page.player = GameInfo.world_origin
	_minimap.player = GameInfo.world_origin
	var texture := _floor_plan if GameInfo.world == &"demo_world" else null
	_map_page.map_texture = texture
	_minimap.map_texture = texture
	_map_page.world_id = GameInfo.world
	_settlement.visible = GameInfo.world == _settlement.world_id


func _try_trigger_guard_greeting() -> void:
	pass


func _on_world_ready() -> void:
	super._on_world_ready()
	if _placed_at_start:
		return
	_placed_at_start = true
	var player := entity_manager.get_entity(&"player")
	player.position = Vector3(1.2, 0.15, 1.8)
	_restore_player_pose()


func _inventory(ref:StringName) -> InventoryComponent:
	return entity_manager.get_entity(ref).get_node("InventoryComponent") as InventoryComponent


func _near_guard() -> bool:
	var guard := entity_manager.get_entity(&"guard")
	return guard.world == GameInfo.world and is_instance_valid(GameInfo.world_origin) and guard.position.distance_to(GameInfo.world_origin.global_position) < 5


func _unhandled_key_input(event:InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE and _service.is_menu_open():
		if DialogueSystem.is_in_dialogue():
			DialogueSystem.end_dialogue()
		else:
			_service.close_top_menu()
		return
	if _service.is_menu_open() or GameInfo.is_loading:
		return
	match event.physical_keycode:
		KEY_I:
			var companion := CompanionSystem.get_companion(&"guard")
			var pack := _inventory(&"guard") if companion and companion.recruited and _near_guard() else null
			var player_inventory := _inventory(&"player")
			_inventory_browser.bind_inventory(player_inventory, pack, func(item:StringName):
				return CompanionSystem.transfer_gear(&"guard", player_inventory, item, true))
			_service.open_menu(&"inventory")
		KEY_C:
			if _settlement.visible and _settlement.building_at(&"Bench") != &"" and is_instance_valid(GameInfo.world_origin) and GameInfo.world_origin.global_position.distance_to(_settlement.home.global_position) < 5:
				_inventory_browser.bind_inventory(_settlement.storage, _inventory(&"player"))
				_service.open_menu(&"inventory")
		KEY_M: _service.open_menu(&"map")
		KEY_O: _service.open_mods()
		KEY_T:
			if _near_guard():
				var guard := entity_manager.get_entity(&"guard")
				var spawner := guard.get_node("PuppetSpawnerComponent") as PuppetSpawnerComponent
				if DialogueSystem.start_dialogue(_dialogue_id):
					_conversation_camera.focus(spawner.puppet as Node3D)
		KEY_R:
			if _near_guard():
				if CompanionSystem.get_party().has(&"guard"):
					CompanionSystem.dismiss(&"guard")
					_status.text = "Guard dismissed."
				elif CompanionSystem.recruit(&"guard"):
					_settlement.assign_companion_home(&"guard")
					_status.text = "Guard recruited. H switches between follow and wait."
		KEY_H:
			var companion := CompanionSystem.get_companion(&"guard")
			if companion and companion.recruited:
				CompanionSystem.set_following(&"guard", not companion.following)
				_status.text = "Guard following." if companion.following else "Guard waiting."
		KEY_B:
			if _settlement.visible and is_instance_valid(GameInfo.world_origin) and GameInfo.world_origin.global_position.distance_to(_settlement.home.global_position) < 5:
				_status.text = "Bench built." if _settlement.build(&"Bench", &"workbench", _inventory(&"player")) else "Bench already built or funds unavailable."
