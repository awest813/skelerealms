@tool
extends PanelContainer


const TRACK_COUNT = 3
const Span = preload("span.gd")
const BOX_CONTROL = preload("schedule_box_control.tscn")
const SNAP_DIST = 12

@onready var timeline:Control = %Markers
@onready var _canvas:Control = %Canvas
@onready var _event_types:OptionButton = $VBoxContainer/HBoxContainer/OptionButton
@onready var _add_event:Button = $VBoxContainer/HBoxContainer/Button
@onready var _heading:Label = $VBoxContainer/HBoxContainer/Heading
var undo:EditorUndoRedoManager
var _schedule:Schedule
var tracks:Array[Dictionary] = [] # Dictionaries are Control:Span
var track_index:Dictionary[Control, int] = {}
var editing:Array[ScheduleEvent]
var _track_layout_queued := false

signal update_event_array(arr:Array[ScheduleEvent])


func _ready() -> void:
	tracks.resize(3)
	for i:int in range(TRACK_COUNT):
		tracks[i] = {}
	_event_types.clear()
	var inherited:Array = find_classes_that_inherit(&"ScheduleEvent")
	for d:Dictionary in inherited:
		_event_types.add_item(d.class)
		_event_types.set_item_metadata(_event_types.item_count - 1, d.path)
	if _event_types.item_count:
		_event_types.select(0)
	_add_event.pressed.connect(_on_add_event)
	_update_controls()
	_canvas.custom_minimum_size.x = day_width() + timeline.HOUR_SEPARATION


func open_schedule(schedule:Schedule) -> void:
	if is_instance_valid(_schedule):
		_schedule.child_order_changed.disconnect(_refresh_schedule)
		_schedule.tree_exited.disconnect(_clear_schedule)
	_schedule = schedule
	_schedule.child_order_changed.connect(_refresh_schedule, CONNECT_DEFERRED)
	_schedule.tree_exited.connect(_clear_schedule)
	_refresh_schedule()


func _clear_schedule() -> void:
	if is_instance_valid(_schedule):
		_schedule.child_order_changed.disconnect(_refresh_schedule)
		_schedule.tree_exited.disconnect(_clear_schedule)
	_schedule = null
	_refresh_schedule()


func _refresh_schedule() -> void:
	var events:Array[ScheduleEvent] = []
	if is_instance_valid(_schedule):
		for child in _schedule.get_children():
			if child is ScheduleEvent:
				events.append(child)
	edit(events)
	_update_controls()


func _update_controls() -> void:
	_heading.text = String(_schedule.name) if is_instance_valid(_schedule) else "Open a Schedule node from the Inspector"
	_add_event.disabled = (undo != null and not _editable_root()) or _event_types.item_count == 0
	_event_types.disabled = _add_event.disabled
	if is_instance_valid(_schedule) and not _editable_root():
		_heading.text += " (read-only instance)"


func _editable_root() -> Node:
	if not undo or not is_instance_valid(_schedule):
		return null
	var root := EditorInterface.get_edited_scene_root()
	if root and (root == _schedule or _schedule.owner == root):
		return root
	return null


func can_edit_event(event:ScheduleEvent) -> bool:
	if not undo:
		return true
	var root := _editable_root()
	return root != null and is_instance_valid(event) and event.owner == root


func _on_add_event() -> void:
	var root := _editable_root()
	if (undo and not root) or _event_types.selected < 0:
		return
	var event_type := load(_event_types.get_selected_metadata()) as Script
	var event:ScheduleEvent = event_type.new()
	event.name = _event_types.get_item_text(_event_types.selected)
	event.from = Timestamp.new()
	event.to = Timestamp.new()
	event.from.compare = 3
	event.to.compare = 3
	event.to.hour = 1
	if not undo:
		editing.append(event)
		add_box(event)
		update_event_array.emit(editing)
		return
	undo.create_action("Add Schedule Event", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_method(_schedule, &"add_child", event, true)
	undo.add_do_property(event, &"owner", root)
	undo.add_do_reference(event)
	undo.add_undo_method(_schedule, &"remove_child", event)
	undo.commit_action()


func _remove_event(event:ScheduleEvent, box:Control) -> void:
	if not can_edit_event(event):
		return
	if not undo:
		editing.erase(event)
		var control := box.get_child(0) as Control
		if track_index.has(control):
			tracks[track_index[control]].erase(control)
			track_index.erase(control)
		%Container.remove_child(box)
		box.queue_free()
		queue_track_layout()
		update_event_array.emit(editing)
		return
	undo.create_action("Remove Schedule Event", UndoRedo.MERGE_DISABLE, _editable_root())
	undo.add_do_method(_schedule, &"remove_child", event)
	undo.add_undo_method(_schedule, &"add_child", event, true)
	undo.add_undo_property(event, &"owner", event.owner)
	undo.add_undo_method(_schedule, &"move_child", event, event.get_index())
	undo.add_undo_reference(event)
	undo.commit_action()


func update_event(event:ScheduleEvent, properties:Dictionary, action:String) -> void:
	if not can_edit_event(event):
		return
	if not undo:
		for property in properties:
			event.set(property, properties[property])
		_sync_event_box(event)
		return
	undo.create_action(action, UndoRedo.MERGE_DISABLE, _editable_root())
	for property in properties:
		undo.add_do_property(event, property, properties[property])
		undo.add_undo_property(event, property, event.get(property))
	undo.add_do_method(self, &"_sync_event_box", event)
	undo.add_undo_method(self, &"_sync_event_box", event)
	undo.commit_action()


func _sync_event_box(event:ScheduleEvent) -> void:
	for child in %Container.get_children():
		var box:Control = child.get_child(0)
		if box.editing == event:
			box.edit(event, self)
			return


func queue_track_layout() -> void:
	if not _track_layout_queued:
		_track_layout_queued = true
		_update_tracks.call_deferred()


func _update_tracks() -> void:
	_track_layout_queued = false
	_update_boxes()
	_squash()
	_promote()
	var last_track:int = 0
	for index in track_index.values():
		last_track = maxi(last_track, index)
	_canvas.custom_minimum_size.y = 64 + 140 * (last_track + 1)


func _update_boxes() -> void:
	var boxes:Array = %Container.get_children().map(func(n:Node) -> Control: return n.get_child(0))
	for b:Control in boxes:
		if not is_instance_valid(b):
			continue
		if track_index.has(b):
			tracks[track_index[b]][b].sync(b.get_rect())
		else:
			tracks[0][b] = Span.new(b.get_rect())
			track_index[b] = 0
			b.switch_track(0)
	_purge_dead_tracking()


## Drop tracking entries for freed boxes. A freed Control must never be
## used as a Dictionary key — not even for has/erase — because hashing it
## errors. Dead entries are therefore dropped by rebuilding the tables
## around the live keys instead of erasing in place.
func _purge_dead_tracking() -> void:
	var live_index: Dictionary[Control, int] = {}
	for key: Variant in track_index.keys():
		if is_instance_valid(key):
			live_index[key] = track_index[key]
	track_index = live_index
	for t:int in range(tracks.size()):
		var live_spans := {}
		for key: Variant in tracks[t].keys():
			if is_instance_valid(key):
				live_spans[key] = tracks[t][key]
		tracks[t] = live_spans


func _squash() -> void:
	# stupid way of doing it but i think it will be ok?
	# For every track, check against items on bottom track. If no collisions, move it downwards
	# TODO: Handle Overlaps on bottom level?
	var did_move:int
	for track in range(tracks.size() - 1, 0, -1):
		var cd:Dictionary = tracks[track]
		var bd:Dictionary = tracks[track - 1]
		var to_move:Array = []
		var bdkeys:Array = bd.keys()
		bdkeys.sort_custom(func(a:Control, b:Control) -> bool: 
			return bd[a].center > bd[b].center
			)
		for event in cd:
			var valid:bool = true
			
			for obstacle in bdkeys:
				# if any obstacle on track below blocks this, stop looking
				if cd[event].overlaps(bd[obstacle]):
					valid = false
					break
			if valid:
				to_move.append(event)
		# Finalize movement
		for e in to_move:
			e.switch_track(track - 1)
			track_index[e] = track - 1
			bd[e] = cd[e]
			cd.erase(e)
		did_move = max(did_move, to_move.size())
	# If we moved any, squash again. If not, then we are done quashing
	if did_move > 0:
		_squash()


func _promote() -> void:
	# and "least efficient algorithm" award goes to...
	# For every item in each track, check against other items in track to see if it needs to move
	# If it collides with anything, move it.
	var did_move:int
	for track in range(tracks.size() - 1):
		var cd:Dictionary = tracks[track]
		var ad:Dictionary = tracks[track + 1]
		var to_move:Array = []
		var cdkeys:Array = cd.keys()
		cdkeys.sort_custom(func(a:Control, b:Control) -> bool:
			return cd[a].center > cd[b].center
			)
		for event in cdkeys:
			var valid:bool = false

			for obstacle in cdkeys:
				if obstacle == event:
					continue
				if to_move.has(obstacle): # ignore ones we are already moving
					continue
				# if any overlap, we will move upwards
				if cd[event].overlaps(cd[obstacle]):
					valid = true
					break
			if valid:
				to_move.append(event)
		# Finalize movement
		for e in to_move:
			e.switch_track(track + 1)
			track_index[e] = track + 1
			ad[e] = cd[e]
			cd.erase(e)
		did_move = max(did_move, to_move.size())

	did_move = maxi(did_move, _promote_overflow())
	if did_move > 0:
		_promote()


## Overflow: items still colliding on the top track get a fresh track.
## Without this, more simultaneous events than tracks silently overlapped.
## Returns the number of items moved. Terminates: the new track starts
## empty, so moved items can never collide there.
func _promote_overflow() -> int:
	var top_i:int = tracks.size() - 1
	var top:Dictionary = tracks[top_i]
	var top_keys:Array = top.keys()
	top_keys.sort_custom(func(a:Control, b:Control) -> bool:
		return top[a].center > top[b].center
		)
	var overflow:Array = []
	for event in top_keys:
		if overflow.has(event):
			continue
		for obstacle in top_keys:
			if obstacle == event:
				continue
			if overflow.has(obstacle): # ignore ones we are already moving
				continue
			if top[event].overlaps(top[obstacle]):
				overflow.append(event)
				break
	if overflow.is_empty():
		return 0
	tracks.append({})
	for e in overflow:
		e.switch_track(top_i + 1)
		track_index[e] = top_i + 1
		tracks[top_i + 1][e] = top[e]
		top.erase(e)
	return overflow.size()


func get_time_from_position(pos:int) -> Dictionary:
	var minutes_per_hour := int(ProjectSettings.get_setting("skelerealms/minutes_per_hour"))
	var minutes := roundi(float(pos) * minutes_per_hour / timeline.HOUR_SEPARATION)
	return {
		&"hour": floori(float(minutes) / minutes_per_hour),
		&"minute": posmod(minutes, minutes_per_hour)
	}


func position_from_time(d:Dictionary) -> int:
	var i:int = d.hour * timeline.HOUR_SEPARATION
	i += floori((d.minute / (ProjectSettings.get_setting("skelerealms/minutes_per_hour") as float)) * timeline.HOUR_SEPARATION)
	return i


func day_width() -> int:
	return timeline.HOUR_SEPARATION * int(ProjectSettings.get_setting("skelerealms/hours_per_day"))


func snap_to_minute(pos:int) -> int:
	# One in-game minute in pixels, mirroring snap_to_hour.
	var minutes_per_hour:float = ProjectSettings.get_setting("skelerealms/minutes_per_hour")
	var minute_width:float = float(timeline.HOUR_SEPARATION) / minutes_per_hour
	var nearest:int = int(roundf(pos / minute_width) * minute_width)
	if abs(nearest - pos) <= SNAP_DIST:
		return nearest
	return pos


func snap_to_hour(pos:int) -> int:
	# Float division: integer division truncated the lower half of every
	# hour, so positions like 250 never snapped to 256.
	var nearest_hour:int = roundi(float(pos) / timeline.HOUR_SEPARATION) * timeline.HOUR_SEPARATION
	var dist:int = abs(nearest_hour - pos)
	if dist <= SNAP_DIST:
		return nearest_hour
	else:
		return pos


func edit(s:Array[ScheduleEvent]) -> void:
	editing = s
	# Drop previous-session tracking state along with the old boxes.
	track_index.clear()
	for i:int in range(tracks.size()):
		tracks[i] = {}
	for c:Node in %Container.get_children():
		%Container.remove_child(c)
		c.queue_free()
	for e:ScheduleEvent in s:
		add_box(e)
	queue_track_layout()


func add_box(e:ScheduleEvent) -> void:
	var b:Control = BOX_CONTROL.instantiate()
	var box:Control = b.get_child(0)
	box.delete_requested.connect(_remove_event.bind(e, b))
	box.resized.connect(queue_track_layout)
	%Container.add_child(b)
	box.edit(e, self)


static func find_classes_that_inherit(what:StringName) -> Array:
	return ProjectSettings.get_global_class_list()\
		.filter(func(d:Dictionary)->bool: return d.base == what)
