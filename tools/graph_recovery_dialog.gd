@tool
extends ConfirmationDialog
## Restores a kept graph or routes a stale draft through Save Graph Copy.

signal restore_requested(draft:Resource)
signal copy_requested(draft:Resource, source:String)
signal checkpoint_finished(record:Resource, result:Error)

const GraphEditActions := preload("res://addons/skelerealms/tools/graph_edit_actions.gd")
const GraphRecoveryDraft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")
const CHECKPOINT_DELAY := 0.8

var _record:Resource
var _histories:GraphEditActions
var _copy_source := ""
var _copy_revision := ""
var _offered_revision := ""
var _checkpoint_timer:Timer
var _checkpoint_record:Resource


func _ready() -> void:
	title = "Recover Graph Draft"
	cancel_button_text = "Later"
	dialog_hide_on_ok = false
	add_button("Discard Draft", true, &"discard")
	confirmed.connect(_recover)
	custom_action.connect(func(_action:StringName): _discard())
	_checkpoint_timer = Timer.new()
	_checkpoint_timer.one_shot = true
	_checkpoint_timer.wait_time = CHECKPOINT_DELAY
	_checkpoint_timer.timeout.connect(flush_pending_checkpoint)
	add_child(_checkpoint_timer)


func configure(histories:GraphEditActions) -> void:
	_histories = histories


func schedule_checkpoint(record:Resource, dirty:bool) -> void:
	if record != _checkpoint_record:
		flush_pending_checkpoint()
	if not record or not GraphRecoveryDraft.supports(record.resource_path):
		return
	if dirty:
		_checkpoint_record = record
		_checkpoint_timer.start()
	else:
		cancel_checkpoint()
		_histories.clear_checkpoint(record)


func cancel_checkpoint() -> void:
	_checkpoint_timer.stop()
	_checkpoint_record = null


func flush_pending_checkpoint() -> void:
	var record := _checkpoint_record
	cancel_checkpoint()
	flush_checkpoint(record)


func flush_checkpoint(record:Resource) -> void:
	if record and GraphRecoveryDraft.supports(record.resource_path) and _histories.is_dirty(record):
		checkpoint_finished.emit(record, _histories.checkpoint(record))


func offer(record:Resource) -> void:
	_record = record
	var draft := _histories.saved_draft(record)
	if draft.is_empty():
		return
	_offered_revision = draft.revision
	_describe(draft.stale)
	reset_size()
	popup_centered_clamped(Vector2i(650, 145), 0.85)


func _describe(stale:bool) -> void:
	dialog_text = "A local recovery draft is available for this graph."
	get_ok_button().text = "Restore Draft"
	if stale:
		dialog_text = "The source changed after the draft was created. Save the draft as a new graph."
		get_ok_button().text = "Save Draft as New Graph…"


func _recover() -> void:
	if not _record:
		return
	var draft := _histories.saved_draft(_record)
	if draft.is_empty():
		hide()
		return
	if draft.revision != _offered_revision:
		_offered_revision = draft.revision
		_describe(draft.stale)
		return
	if draft.stale and get_ok_button().text == "Restore Draft":
		_describe(true)
		return
	hide()
	if draft.stale:
		_copy_source = _record.resource_path
		_copy_revision = draft.revision
		copy_requested.emit(draft.graph, _copy_source)
	else:
		_histories.claim_recovery(_record, draft.revision)
		restore_requested.emit(draft.graph)


func _discard() -> void:
	if not _record:
		return
	var result := _histories.discard_recovery(_record.resource_path, _offered_revision)
	if result == OK:
		hide()
	else:
		dialog_text = "Could not discard the local draft (%s)." % error_string(result)


func copy_saved() -> bool:
	if _copy_source.is_empty():
		return false
	_histories.discard_recovery(_copy_source, _copy_revision)
	cancel_copy()
	return true


func cancel_copy() -> void:
	_copy_source = ""
	_copy_revision = ""
