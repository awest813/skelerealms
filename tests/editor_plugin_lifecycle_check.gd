@tool
extends EditorPlugin
## Installed only into a disposable editor host by verify_editor_plugin.ps1.

var failures:Array[String] = []
var checks:int = 0

func _enter_tree() -> void:
	_run.call_deferred()

func _check(condition:bool, message:String) -> void:
	checks += 1
	if not condition: failures.append(message)

func _frames() -> void:
	for frame in 8: await get_tree().process_frame

func _run() -> void:
	await _frames()
	var keys := ["skelerealms/actor_fade_distance", "skelerealms/seconds_per_minute", "skelerealms/savegame_indents", "skelerealms/entity_archetypes"]
	var original:Dictionary = {}
	for key in keys: original[key] = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(keys[0], 321.0)
	ProjectSettings.set_setting(keys[1], 12.5)
	ProjectSettings.set_setting(keys[2], false)
	var archetypes := PackedStringArray(["res://addons/skelerealms/item_entity_template.tscn"])
	ProjectSettings.set_setting(keys[3], archetypes)
	EditorInterface.set_plugin_enabled("skelerealms", false)
	await _frames()
	_check(ProjectSettings.get_setting(keys[0], 0) == 321.0, "Disabling erased the game's fade distance")
	_check(ProjectSettings.get_setting(keys[1], 0) == 12.5, "Disabling erased the game's clock configuration")
	_check(ProjectSettings.get_setting(keys[2], true) == false, "Disabling erased the game's save format preference")
	_check(ProjectSettings.get_setting(keys[3], PackedStringArray()) == archetypes, "Disabling erased authored archetypes")
	EditorInterface.set_plugin_enabled("skelerealms", true)
	await _frames()
	_check(ProjectSettings.get_setting(keys[0]) == 321.0, "Re-enabling overwrote the game's fade distance")
	_check(ProjectSettings.get_setting(keys[1]) == 12.5, "Re-enabling overwrote the game's clock configuration")
	_check(ProjectSettings.get_setting(keys[2]) == false, "Re-enabling overwrote the save format preference")
	_check(ProjectSettings.get_setting(keys[3]) == archetypes, "Re-enabling overwrote authored archetypes")
	_check(ProjectSettings.has_setting("autoload/SaveSystem"), "Re-enabling did not restore the save autoload")
	var config := ConfigFile.new()
	config.load("res://addons/skelerealms/plugin.cfg")
	_check(ProjectSettings.get_setting("skelerealms/__installed_version") == config.get_value("plugin", "version"), "Plugin version marker differs from its package")
	for key in original: ProjectSettings.set_setting(key, original[key])
	ProjectSettings.save()
	var report := FileAccess.open("res://editor-lifecycle-report.json", FileAccess.WRITE)
	if report: report.store_string(JSON.stringify({"passed": failures.is_empty(), "checks": checks, "failures": failures}, "\t"))
	for failure in failures: push_error(failure)
	print("EDITOR PLUGIN LIFECYCLE: %d checks, %d failures" % [checks, failures.size()])
	get_tree().quit(0 if failures.is_empty() else 1)
