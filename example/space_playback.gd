extends Node
var failures:int=0
func _ready() -> void:_run.call_deferred()
func _check(condition:bool,message:String) -> void:
	if not condition:failures+=1;push_error(message)
func _key(code:Key,pressed:bool=true) -> void:
	var event:=InputEventKey.new();event.keycode=code;event.physical_keycode=code;event.pressed=pressed
	Input.parse_input_event(event);Input.flush_buffered_events()
	await get_tree().physics_frame
func _tap(code:Key) -> void:
	await _key(code);await _key(code,false)
func _settle(game:Node) -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning:return
	_check(false,"Space scene did not settle")
func _run() -> void:
	get_viewport().size=Vector2i(1280,720)
	var game=load("res://space.tscn").instantiate();game.ai_enabled=false;game.save_slot="space_input_smoke";add_child(game)
	await _settle(game)
	var grid:GridContainer=game._overlay.get_child(0).get_child(2)
	grid.get_child(1).pressed.emit()
	_check(game.ship.loadout.fitted.engine=="interceptor_drive" and game.credits==270,"Hangar button must buy selected drive")
	await _tap(KEY_E)
	_check(not game.docked and not game._overlay.visible,"E must launch")
	var start:Vector3=game.body.position
	await _key(KEY_W);await _key(KEY_R)
	for frame in 30:await get_tree().physics_frame
	await _key(KEY_W,false);await _key(KEY_R,false)
	_check(game.body.position.distance_to(start)>1 and game.ship.velocity.y>0,"W/R must thrust actual ship")
	var motion:=InputEventMouseMotion.new();motion.relative=Vector2(20,10);Input.parse_input_event(motion);Input.flush_buffered_events()
	await get_tree().physics_frame
	_check(game.body.rotation.length()>0.01,"Mouse must steer")
	await _key(KEY_SPACE)
	for frame in 60:await get_tree().physics_frame
	await _key(KEY_SPACE,false)
	_check(game.ship.velocity.length()<1,"Space must brake")
	await _tap(KEY_M)
	_check(game._overlay.visible and game._overlay_kind=="chart","M must open chart")
	game._overlay.get_child(0).get_child(3).pressed.emit()
	_check(game.jump_destination==1,"Chart route button must charge connected jump")
	for frame in 170:await get_tree().physics_frame
	await _settle(game)
	_check(game.sector==1 and game.ship.fuel==76,"Arrival must charge interceptor fuel once")
	await _tap(KEY_Q)
	for frame in 70:await get_tree().physics_frame
	_check(game.lock_seconds==1,"Q must acquire unobstructed target")
	var missile:=InputEventMouseButton.new();missile.button_index=MOUSE_BUTTON_RIGHT;missile.pressed=true;missile.position=Vector2(640,360)
	Input.parse_input_event(missile);Input.flush_buffered_events();await get_tree().physics_frame
	_check(game.ship.missiles==5,"RMB must launch one missile")
	await _tap(KEY_F5)
	game.credits=999
	await _tap(KEY_F9);await _settle(game)
	_check(game.credits==270 and game.sector==1 and game.ship.missiles==5,"F9 must restore flight slot")
	await _key(KEY_ESCAPE)
	await get_tree().process_frame
	_check(get_tree().paused and GameInfo.paused,"Escape must pause scene and world clock")
	game.pause_menu.close();await game.streamer.stop_and_wait();game.queue_free()
	await get_tree().process_frame;await get_tree().physics_frame
	for suffix in [".dat",".dat.bak"]:DirAccess.remove_absolute("user://saves/space_input_smoke"+suffix)
	print("SPACE INPUT SMOKE: %d failures"%failures);get_tree().quit(0 if failures==0 else 1)
