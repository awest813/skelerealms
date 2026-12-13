extends Node
## Title-screen smoke: opens every game from the launcher, plays briefly,
## returns through the pause menu (or Esc for the district) and repeats the
## whole cycle twice so state leaking between games in one process shows up.

const Launcher := preload("res://scripts/launcher.gd")
var failures:Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _check(ok:bool, message:String) -> void:
	if not ok: failures.append(message)

func _frames(count:int) -> void:
	for i in count: await get_tree().process_frame

func _wait_scene(path:String) -> Node:
	for i in 600:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == path: return scene
	return null

func _wait_ready(scene:Node) -> bool:
	for i in 1200:
		await get_tree().process_frame
		if not is_instance_valid(scene): return false
		if not "ready_to_play" in scene or scene.ready_to_play: return true
	return false

func _run() -> void:
	# Survive scene changes: hang off the root, not the current scene.
	var tree := get_tree()
	var holder := get_parent()
	holder.remove_child(self)
	tree.root.add_child(self)
	holder.queue_free()
	for cycle in 2:
		for game in Launcher.GAMES:
			get_tree().change_scene_to_file(Launcher.LAUNCHER_PATH)
			var launcher := await _wait_scene(Launcher.LAUNCHER_PATH)
			_check(launcher != null, "Launcher did not open")
			if launcher == null: break
			_check(not get_tree().paused, "Tree still paused on the title screen")
			_check(launcher.launch(game[2]) == OK, "Could not open %s" % game[0])
			var scene := await _wait_scene(game[2])
			_check(scene != null, "%s did not load" % game[0])
			if scene == null: continue
			_check(await _wait_ready(scene), "%s never became ready" % game[0])
			await _frames(45)
			if "pause_menu" in scene and is_instance_valid(scene.pause_menu):
				scene.pause_menu.open()
				_check(scene.pause_menu.visible, "%s pause menu did not open" % game[0])
				scene.pause_menu.main_menu()
			else:
				var esc := InputEventKey.new()
				esc.physical_keycode = KEY_ESCAPE
				esc.pressed = true
				get_viewport().push_input(esc)
			var back := await _wait_scene(Launcher.LAUNCHER_PATH)
			_check(back != null, "%s did not return to the title screen" % game[0])
			await _frames(2)
			_check(not get_tree().paused and not GameInfo.paused, "%s left the game paused" % game[0])
	print("LAUNCHER SMOKE: %d failures" % failures.size())
	for failure in failures: print("  - ", failure)
	get_tree().quit(1 if failures.size() > 0 else 0)
