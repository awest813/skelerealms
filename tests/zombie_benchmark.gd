extends SceneTree
## Reproducible CPU microbenchmarks, not a rendered FPS or large-horde claim.
var game:Node3D
var result:Dictionary = {}
func _initialize() -> void: _run.call_deferred()
func _summary(values:Array[float]) -> Dictionary:
	values.sort()
	return {"samples":values.size(), "median_us":values[values.size() / 2], "p95_us":values[mini(values.size() - 1, ceili(values.size() * 0.95) - 1)]}
func _run() -> void:
	game = load("res://zombie.tscn").instantiate()
	game.ai_enabled = false
	root.add_child(game)
	while not game.ready_to_play or game.transitioning: await process_frame
	game.set_physics_process(false)
	game.body.set_physics_process(false)
	game.player.get_node("CombatantComponent").invincible = true
	var construction:Array[float] = []
	var polygons:int = 0
	var vertices:int = 0
	# Outside the tree: measure cell generation without registering overlapping
	# navigation regions on the live map. _ready is invoked explicitly here.
	for i in 40:
		var cell = load("res://zombie_cell.tscn").instantiate()
		cell.position = Vector3(112 if i % 2 else 16, 0, 16)
		var started:int = Time.get_ticks_usec()
		cell._ready()
		construction.append(float(Time.get_ticks_usec() - started))
		var mesh:NavigationMesh = cell.get_node("WalkableRegion").navigation_mesh
		polygons = maxi(polygons, mesh.get_polygon_count())
		vertices = maxi(vertices, mesh.get_vertices().size())
		cell.free()
	result.cell_construction = _summary(construction)
	result.max_navigation_polygons = polygons
	result.max_navigation_vertices = vertices
	for scenario in ["near", "far"]:
		game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -1 if scenario == "near" else 13)
		var positions:Array[Vector3] = []
		for i in 6: positions.append(game.enemies[i].position)
		var timings:Array[float] = []
		for batch in 24:
			await physics_frame
			var started:int = Time.get_ticks_usec()
			for iteration in 240:
				game._step_enemies(1.0 / 60)
				# Keep workload and distances stationary across every implementation.
				for i in 6:
					game.enemy_bodies[game.enemies[i].name].position = positions[i]
					game.enemies[i].position = positions[i]
			if batch >= 4: timings.append(float(Time.get_ticks_usec() - started) / 240.0)
		result["ai_" + scenario] = _summary(timings)
	var travel:Array[float] = []
	for i in 20:
		var started:int = Time.get_ticks_usec()
		await game.travel(1 - game.sector)
		travel.append(float(Time.get_ticks_usec() - started))
	result.streaming = _summary(travel)
	result.engine = Engine.get_version_info().string
	result.platform = OS.get_name()
	result.static_bytes = OS.get_static_memory_usage()
	result.note = "Headless, six active infected. AI CPU includes position reset overhead. Cell construction excludes server registration; streaming includes asynchronous synchronization."
	await game.streamer.stop_and_wait()
	game.free()
	await process_frame
	await physics_frame
	await physics_frame
	var output := FileAccess.open("res://benchmark.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(result, "\t"))
	output.close()
	print("ZOMBIE BENCHMARK: PASS")
	quit()
