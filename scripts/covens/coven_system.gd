extends Node
## Tracks all [Coven]s in the game.


var covens:Dictionary[StringName, Coven] = {}
var regex:RegEx
## Pristine opinions captured when a coven is registered, for reset/new game.
var _default_opinions:Dictionary[StringName, Dictionary] = {}


func _ready() -> void:
	add_to_group("savegame_gameinfo")
	GameInfo.game_started.connect(func():
		regex = RegEx.new()
		regex.compile("([^\\/\n\\r]+)\\.t?res")
		_cache_covens(ProjectSettings.get_setting("skelerealms/covens_path"))
		)


## Gets a [Coven] if it exists.
func get_coven(coven:StringName) -> Coven:
	return covens[coven] if covens.has(coven) else null


## Caches all covens in the project.
func _cache_covens(path:String) -> void:
	var dir = DirAccess.open(path)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if '.remap' in file_name:
				file_name = file_name.trim_suffix('.remap')
			if dir.current_is_dir(): # if is directory, cache subdirectory
				_cache_covens("%s/%s" % [path, file_name])
			else: # if filename, cache
				var result = regex.search(file_name)
				if result:
					add_coven(load("%s/%s" % [path, file_name]) as Coven)
			file_name = dir.get_next()
		dir.list_dir_end()
	else:
		push_warning("CovenSystem: Could not open directory '%s'." % path)


## Add coven to system.
func add_coven(c:Coven) -> void:
	covens[c.coven_id] = c
	_default_opinions[c.coven_id] = c.other_coven_opinions.duplicate(true)


## Remove coven from system.
func remove_coven(id:StringName) -> void:
	covens.erase(id)


## Change the opinion a coven (of) has of another coven (what) by amount.
func change_opinion(of:StringName, what:StringName, amount:int) -> void:
	var c = get_coven(of)
	if not c:
		return
	if c.other_coven_opinions.has(what):
		c.other_coven_opinions[what] = c.other_coven_opinions[what] + amount
	else:
		c.other_coven_opinions[what] = amount


func save() -> Dictionary:
	var data := {}
	for id: StringName in covens:
		data[str(id)] = covens[id].other_coven_opinions.duplicate(true)
	return {"opinions": data}


func load_data(data: Dictionary) -> void:
	var saved: Variant = data.get("opinions", {})
	if not saved is Dictionary:
		return
	for key: Variant in saved:
		var coven := get_coven(StringName(str(key)))
		if coven == null or not saved[key] is Dictionary:
			continue
		coven.other_coven_opinions.clear()
		for other: Variant in saved[key]:
			coven.other_coven_opinions[StringName(str(other))] = int(saved[key][other])


func reset_data() -> void:
	for id: StringName in covens:
		covens[id].other_coven_opinions.clear()
		if _default_opinions.has(id):
			covens[id].other_coven_opinions.assign(_default_opinions[id])


func _exit_tree() -> void:
	covens.clear()
	_default_opinions.clear()
