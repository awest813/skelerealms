extends Node
## Real-time endurance loop. Resources are restored only at phase boundaries.
var duration:float=1800
var game:Node3D
var started:int
var cycles:int=0
var saves:int=0
var restarts:int=0
var extractions:int=0
var failures:Array[String]=[]
var samples:Array[Dictionary]=[]
func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--duration="):duration=maxf(1,float(arg.get_slice("=",1)))
	_run.call_deferred()
func _check(condition:bool,message:String) -> void:
	if not condition and failures.size()<100:failures.append(message)
func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning:return
	_check(false,"Space scene did not settle")
func _clear() -> void:
	for i in range((game.sector-1)*2,game.sector*2):game.enemies[i].get_node("StarshipComponent").apply_damage(10000)
func _same(left:Variant,right:Variant) -> bool:
	# JSON round trips preserve finite doubles to serialization precision.
	# Compare sub-microsecond timers numerically rather than by bit identity.
	if typeof(left) in [TYPE_INT,TYPE_FLOAT] and typeof(right) in [TYPE_INT,TYPE_FLOAT]:return absf(float(left)-float(right))<0.000001
	if left is Dictionary and right is Dictionary:
		if left.size()!=right.size():return false
		for key in left:
			if not right.has(key) or not _same(left[key],right[key]):return false
		return true
	if left is Array and right is Array:
		if left.size()!=right.size():return false
		for i in left.size():
			if not _same(left[i],right[i]):return false
		return true
	return left==right
func _snapshot() -> void:
	game.set_physics_process(false)
	var state:Dictionary=game.save().duplicate(true)
	_check(game.save_run(),"Space save failed")
	var ship_state:Dictionary=game.ship.save().duplicate(true)
	game.credits+=999;game.ship.fuel=1
	_check(game.load_run(),"Space restore failed");await _settle();saves+=1
	_check(_same(game.save(),state),"Contract or hangar state changed on restore")
	if not _same(game.ship.save(),ship_state):
		print("Ship before restore: ",ship_state," after: ",game.ship.save())
	_check(_same(game.ship.save(),ship_state),"Ship pools, fit, cooldown or motion changed on restore")
	_check(game._held.is_empty() and not game._fire_held,"Input survived restore")
	game.set_physics_process(true)
func _jump(destination:int) -> void:
	game.ship.velocity=Vector3.ZERO
	var fuel:float=game.ship.fuel;var cost:int=game.jump_cost(destination)
	_check(game.request_jump(destination),"Connected jump rejected")
	for frame in 240:
		await get_tree().physics_frame
		if game.sector==destination and not game.transitioning:break
	_check(game.sector==destination and game.ship.fuel==fuel-cost,"Jump arrival/fuel failed")
func _run() -> void:
	game=load("res://space.tscn").instantiate();game.save_slot="space_production_soak";add_child(game);await _settle()
	game.streamer._manager.max_cached_chunks=1
	started=Time.get_ticks_msec();_sample()
	while _elapsed()<duration and failures.is_empty():
		# Exercise ordinary combat between boundaries without allowing idle death
		# to stop the endurance harness before later persistence/contract phases.
		game.ship.hull=game.ship.stats.max_hull;game.ship.shield=game.ship.stats.max_shield;game.ship.energy=100
		match cycles%10:
			0:
				game.restart();await _settle();restarts+=1
				_check(game.fit_module("efficient_drive") and game.set_paint("amber"),"Hangar fit failed")
				game.interact();game._held[KEY_W]=true
				await get_tree().create_timer(0.5).timeout;game._reset_input();game.ship.velocity=Vector3.ZERO
				await _jump(1)
			1:
				game.camera.look_at(game.enemies[0].position,Vector3.UP);game.fire_primary();game.cycle_target()
				await get_tree().create_timer(1.2).timeout
				game.fire_missile()
			2:
				_clear();game.body.position=game.CENTERS[1]+Vector3(0,0,-240);game.ship.velocity=Vector3.ZERO
				_check(game.interact() and game.cargo,"Salvage failed");await _snapshot()
			3:await _jump(2)
			4:
				_clear();game.body.position=game.CENTERS[2]+Vector3(0,0,-200);game.ship.velocity=Vector3.ZERO
				_check(game.interact() and game.relay_online,"Relay failed");await _snapshot()
			5:await _jump(1)
			6:await _jump(0)
			7:
				game.body.position=game.CENTERS[0]+Vector3(0,0,28);game.ship.velocity=Vector3.ZERO
				_check(game.interact() and game.completed,"Contract dock failed");extractions+=1
				_check(game.service("fuel"),"Paid refuel failed");game.ship.hull-=10;_check(game.service("repair"),"Paid repair failed")
				await _snapshot()
			8:
				game.ship.apply_damage(10000);_check(game.load_run(),"Death rewind failed");await _settle();saves+=1
				_check(game.completed and not game.ship.dead,"Death rewind lost completed living ship")
			9:
				game.interact();_check(game.request_jump(1),"Post-contract jump rejected");game.ship.apply_damage(1)
				_check(game.jump_destination==-1,"Damage did not interrupt jump");await _snapshot()
		_check(game.manager.entities.size()==5 and game.enemy_bodies.size()<=2,"Ship registry grew")
		_check(game.streamer.loaded_cells()==[StringName("flight_%d"%game.sector)],"Wrong active sector")
		cycles+=1
		if cycles%10==0:_sample()
		await get_tree().create_timer(2).timeout
	_sample()
	var warmup:int=0
	for i in samples.size():
		if samples[i].seconds>=60:warmup=i;break
	if samples[-1].static_bytes-samples[warmup].static_bytes>32*1024*1024:failures.append("Memory growth exceeded 32 MiB")
	if samples[-1].nodes>samples[warmup].nodes+100:failures.append("Node growth exceeded sector variation")
	await game.streamer.stop_and_wait();game.queue_free();await get_tree().process_frame;await get_tree().physics_frame
	for suffix in [".dat",".dat.bak"]:DirAccess.remove_absolute("user://saves/space_production_soak"+suffix)
	_write(true)
	print("SPACE PRODUCTION SOAK: %d cycles, %.1f seconds, %d saves, %d restarts, %d contracts, %d failures"%[cycles,_elapsed(),saves,restarts,extractions,failures.size()])
	for failure in failures:push_error(failure)
	get_tree().quit(0 if failures.is_empty() else 1)
func _elapsed() -> float:return (Time.get_ticks_msec()-started)/1000.0
func _sample() -> void:
	samples.append({"seconds":_elapsed(),"cycles":cycles,"nodes":get_tree().get_node_count(),"objects":int(Performance.get_monitor(Performance.OBJECT_COUNT)),"static_bytes":OS.get_static_memory_usage(),"entities":game.manager.entities.size()});_write(false)
func _write(complete:bool) -> void:
	var report:=FileAccess.open("res://space-soak-report.json",FileAccess.WRITE)
	if report:report.store_string(JSON.stringify({"complete":complete,"requested_seconds":duration,"elapsed_seconds":_elapsed(),"cycles":cycles,"saves":saves,"restarts":restarts,"extractions":extractions,"failures":failures,"samples":samples,"engine":Engine.get_version_info(),"platform":OS.get_name(),"runtime_manifest_sha256":FileAccess.get_sha256("res://validation-runtime.json") if FileAccess.file_exists("res://validation-runtime.json") else ""},"\t"))
