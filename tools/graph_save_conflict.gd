@tool
extends ConfirmationDialog
## Saves the current graph to a separate resource when its source changed.

signal copy_saved(record:Resource)

var _source:Resource
var _original_path:String
var _picker:EditorFileDialog


func _ready() -> void:
	title = "Graph File Changed"
	ok_button_text = "Save Graph Copy…"
	dialog_hide_on_ok = false
	confirmed.connect(_choose_copy_path)


func open_for(source:Resource, original_path:String = "", choose_destination:bool = false) -> void:
	_close_picker()
	_source = source
	_original_path = source.resource_path if original_path.is_empty() else original_path
	title = "Graph File Changed"
	dialog_text = "The source file changed on disk. Save your graph as a separate resource to keep both versions."
	if not FileAccess.file_exists(_original_path):
		dialog_text = "The source file was moved or removed. Save your graph as a separate resource to keep your edits."
	if choose_destination:
		title = "Save Graph Draft as Copy"
		dialog_text = "Choose a new resource file for the recovered graph."
	reset_size()
	popup_centered_clamped(Vector2i(550, 150), 0.85)
	if choose_destination:
		_choose_copy_path()


func _choose_copy_path() -> void:
	_close_picker()
	var picker := EditorFileDialog.new()
	_picker = picker
	picker.title = "Save Graph Copy"
	picker.access = EditorFileDialog.ACCESS_RESOURCES
	picker.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	picker.filters = PackedStringArray(["*.tres, *.res ; Graph resources"])
	var folder := _original_path.get_base_dir()
	picker.current_dir = folder if DirAccess.dir_exists_absolute(folder) else "res://"
	picker.current_file = _original_path.get_file().get_basename() + "_copy.tres"
	picker.file_selected.connect(func(path:String):
		_close_picker()
		_save_copy(path))
	picker.canceled.connect(_close_picker)
	add_child(picker)
	picker.popup_centered_clamped(Vector2i(840, 560), 0.85)


func _close_picker() -> void:
	if is_instance_valid(_picker):
		_picker.hide()
		_picker.queue_free()
	_picker = null


func _save_copy(path:String) -> void:
	if not _source or not visible:
		return
	path = path.simplify_path()
	if not path.begins_with("res://") or path.get_extension().to_lower() not in ["tres", "res"] \
			or path.to_lower() == _original_path.simplify_path().to_lower() or FileAccess.file_exists(path):
		dialog_text = "Choose a new .tres or .res file for the graph copy."
		return
	var id := StringName(path.get_file().get_basename().to_snake_case())
	if id.is_empty() or id == _source.get(&"id"):
		dialog_text = "Choose a filename that gives the copy a different record ID."
		return
	var copy := _source.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	if not copy:
		dialog_text = "Could not duplicate the graph resource."
		return
	copy.set(&"id", id)
	var result := ResourceSaver.save(copy, path)
	if result != OK:
		dialog_text = "Could not save the graph copy (%s)." % error_string(result)
		return
	copy.take_over_path(path)
	EditorInterface.get_resource_filesystem().update_file(path)
	hide()
	copy_saved.emit(copy)
