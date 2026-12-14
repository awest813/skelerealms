@tool
extends ConfirmationDialog
## Resolves unsaved graph edits before closing or switching a record.

const GraphEditActions := preload("res://addons/skelerealms/tools/graph_edit_actions.gd")
const GraphRecoveryDraft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")

enum SaveResult { SAVED, WAITING_FOR_COPY, FAILED }

var _record:Resource
var _continue:Callable
var _save:Callable
var _waiting_for_copy := false
var _draft_menu:MenuButton
var _drafts:Array[Resource] = []
var _open_draft:Callable
var _histories:GraphEditActions
var _session_only := false
var _keep_button:Button


func _ready() -> void:
	title = "Unsaved Graph Changes"
	ok_button_text = "Save and Continue"
	cancel_button_text = "Keep Editing"
	_keep_button = add_button("Keep Draft and Continue", true, &"keep_draft")
	confirmed.connect(_save_and_continue)
	custom_action.connect(func(_action:StringName): _keep_draft())
	canceled.connect(cancel_navigation)


func install_draft_menu(toolbar:Container, open_draft:Callable, histories:GraphEditActions) -> void:
	_open_draft = open_draft
	_histories = histories
	_draft_menu = MenuButton.new()
	_draft_menu.text = "Drafts"
	_draft_menu.tooltip_text = "Reopen a kept graph draft."
	_draft_menu.hide()
	_draft_menu.get_popup().id_pressed.connect(_choose_draft)
	toolbar.add_child(_draft_menu)


func refresh_drafts(records:Array[Resource]) -> void:
	if _drafts == records:
		return
	_drafts = records
	_draft_menu.visible = not records.is_empty()
	var menu := _draft_menu.get_popup()
	menu.clear()
	for index in range(records.size()):
		var record := records[index]
		var title_text := String(record.get(&"id"))
		var location := record.resource_path
		if title_text.is_empty():
			title_text = "Untitled Graph"
		if not location.is_empty():
			title_text += " · " + location.get_file()
		menu.add_item(title_text, index)
		menu.set_item_tooltip(index, location)


func _choose_draft(index:int) -> void:
	if index >= 0 and index < _drafts.size():
		_open_draft.call(_drafts[index])


func navigate(record:Resource, dirty:bool, continuation:Callable, save:Callable) -> void:
	if _continue.is_valid():
		return
	if not dirty:
		continuation.call()
		return
	_record = record
	_continue = continuation
	_save = save
	_session_only = false
	_keep_button.text = "Keep Draft and Continue"
	var path := record.resource_path
	var standalone := not path.is_empty() and not path.contains("::")
	get_ok_button().disabled = not standalone
	dialog_text = "Save to the source file or keep a local recovery draft."
	if not GraphRecoveryDraft.supports(path):
		dialog_text = "You can keep this draft until Godot closes."
	reset_size()
	popup_centered_clamped(Vector2i(610, 145), 0.85)


func _save_and_continue() -> void:
	if not _continue.is_valid() or get_ok_button().disabled:
		return
	hide()
	match _save.call():
		SaveResult.SAVED:
			_finish()
		SaveResult.WAITING_FOR_COPY:
			_waiting_for_copy = true
		_:
			cancel_navigation()


func _keep_draft() -> void:
	if not visible or not _continue.is_valid():
		return
	var result := _histories.keep_draft(_record, _session_only)
	if result != OK:
		_session_only = true
		_keep_button.text = "Keep for This Session"
		dialog_text = "An earlier recovery draft already exists for this graph." if result == ERR_ALREADY_EXISTS \
			else "Could not write a recovery draft (%s)." % error_string(result)
		return
	hide()
	_finish()


## Returns true when a successful copy completed a pending save-and-continue.
func copy_saved() -> bool:
	if not _waiting_for_copy:
		return false
	_finish()
	return true


func cancel_navigation() -> void:
	_waiting_for_copy = false
	_continue = Callable()
	_save = Callable()
	_record = null


func _finish() -> void:
	var next := _continue
	cancel_navigation()
	next.call()
