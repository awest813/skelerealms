@tool
extends Control

signal cell_selected(coords:Vector2i)
signal cell_step_requested(coords:Vector2i)
signal cell_open_requested(coords:Vector2i)
signal cell_menu_requested(coords:Vector2i, screen_position:Vector2i)
signal region_selected(start:Vector2i, corner:Vector2i)

const BUCKET_EDGE := 16
const MIN_COORD := -2147483648
const MAX_COORD := 2147483647
const EXTERIOR_COLOR := Color("#416677")
const INTERIOR_COLOR := Color("#555864")
const ENTRY_COLOR := Color("#806242")
const BACKGROUND_COLOR := Color("#1d252c")

var world:WorldspaceDefinition
var selection:Variant
var region_selection_enabled := true
## Keep the floating-point view center local to an integer-aligned grid anchor.
var _anchor := Vector2i.ZERO
var _center := Vector2(0.5, 0.5)
var _tile := 52.0
var _minimum := Vector2i.ZERO
var _maximum := Vector2i.ZERO
var _buckets:Dictionary[Vector2i, Array] = {}
var _filter_active := false
var _matching_cells:Dictionary[Vector2i, int] = {}
var _region_cells:Array[Vector2i] = []
var _move_sources:Array[Vector2i] = []
var _move_blocked:Array[Vector2i] = []
var _selection_start:Variant
var _selection_corner:Vector2i
var _dragging_region := false


func _ready() -> void:
	focus_entered.connect(queue_redraw)
	focus_exited.connect(_clear_region_selection)
	visibility_changed.connect(func():
		if not is_visible_in_tree():
			_clear_region_selection()
	)


func rebuild_layout() -> void:
	_clear_region_selection()
	_buckets.clear()
	if world:
		for cell in world.cells:
			if cell == null:
				continue
			var position := cell.grid_position
			if _buckets.is_empty():
				_minimum = position
				_maximum = position
			else:
				_minimum = _minimum.min(position)
				_maximum = _maximum.max(position)
			var bucket := _bucket(position)
			var entries:Array = _buckets.get_or_add(bucket, [])
			entries.append(cell)
	queue_redraw()


func frame_world() -> void:
	if _buckets.is_empty():
		_set_view_center(0.5, 0.5)
		_tile = 52.0
	else:
		frame_bounds(_minimum, _maximum)
	queue_redraw()


func frame_bounds(minimum:Vector2i, maximum:Vector2i) -> void:
	_set_view_center((float(minimum.x) + maximum.x + 1.0) * 0.5, (float(minimum.y) + maximum.y + 1.0) * 0.5)
	_tile = minf(_fit_bounds(minimum, maximum), 128.0)
	queue_redraw()


func focus_cell(coords:Vector2i) -> void:
	_set_view_center(coords.x + 0.5, coords.y + 0.5)
	_tile = maxf(_tile, 40.0)
	queue_redraw()


func reveal_cell(coords:Vector2i) -> void:
	var margin := minf(12.0, minf(size.x, size.y) * 0.25)
	var inset := Rect2(Vector2.ZERO, size).grow(-margin)
	if not inset.encloses(_rect(coords)):
		focus_cell(coords)


func set_cell_filter(active:bool, matches:Dictionary[Vector2i, int]) -> void:
	_filter_active = active
	_matching_cells = matches
	queue_redraw()


func set_region_preview(cells:Array[Vector2i]) -> void:
	_region_cells = cells
	queue_redraw()


func set_move_preview(sources:Array[Vector2i], destinations:Array[Vector2i], blocked:Array[Vector2i]) -> void:
	_move_sources = sources
	_region_cells = destinations
	_move_blocked = blocked
	queue_redraw()


func _draw() -> void:
	var panel := Rect2(Vector2.ZERO, size)
	draw_rect(panel, BACKGROUND_COLOR)
	if world == null:
		return
	var origin := _origin()
	if _tile >= 8.0:
		var start := ((-origin) / _tile).floor()
		var end := ((size - origin) / _tile).ceil()
		for x in range(int(start.x), int(end.x) + 1):
			var edge := origin.x + x * _tile
			draw_line(Vector2(edge, 0), Vector2(edge, size.y), Color("#34434d"))
		for z in range(int(start.y), int(end.y) + 1):
			var edge := origin.y + z * _tile
			draw_line(Vector2(0, edge), Vector2(size.x, edge), Color("#34434d"))
	var font := get_theme_default_font() if _tile >= 40.0 else null
	for cell in _draw_candidates(origin):
		if cell == null:
			continue
		var tile := Rect2(origin + _tile * _cell_offset(cell.grid_position), Vector2.ONE * _tile)
		if not panel.intersects(tile):
			continue
		var color := EXTERIOR_COLOR if not cell.interior else INTERIOR_COLOR
		if not world.entry_cell.is_empty() and cell.id == world.entry_cell:
			color = ENTRY_COLOR
		var matches := not _filter_active or _matching_cells.has(cell.grid_position)
		if not matches:
			color = color.lerp(BACKGROUND_COLOR, 0.68)
		if _tile < 1.0:
			draw_rect(Rect2(tile.get_center().floor(), Vector2.ONE), color)
		else:
			draw_rect(tile.grow(-minf(1.0, _tile * 0.05)), color)
		if font:
			var label := String(cell.id) if not cell.id.is_empty() else "(unnamed)"
			var label_color := Color("#edf2f3") if matches else Color("#8c969c")
			draw_string(font, tile.position + Vector2(5, 16), label,
				HORIZONTAL_ALIGNMENT_LEFT, _tile - 10, 12, label_color)
	for coords in _region_cells:
		var tile := _rect(coords)
		if panel.intersects(tile):
			draw_rect(tile.grow(-minf(1.0, _tile * 0.05)), Color("#337963"))
	for coords in _move_blocked:
		var tile := _rect(coords)
		if panel.intersects(tile):
			draw_rect(tile.grow(-minf(1.0, _tile * 0.05)), Color("#a2464f"))
	for coords in _move_sources:
		var tile := _rect(coords)
		if panel.intersects(tile):
			draw_rect(tile.grow(-minf(1.0, _tile * 0.05)), Color("#f4c479"), false, 2.0)
	if _selection_start is Vector2i:
		var minimum := _rect(_selection_corner.min(_selection_start))
		var maximum := _rect(_selection_corner.max(_selection_start))
		var region := Rect2(minimum.position, maximum.end - minimum.position)
		draw_rect(region, Color(0.96, 0.77, 0.47, 0.18))
		draw_rect(region, Color("#f4c479"), false, 2.0)
	if selection is Vector2i:
		draw_rect(_rect(selection), Color("#f4c479"), false, 2)
	if has_focus():
		draw_style_box(get_theme_stylebox(&"focus", &"Button"), panel)


func _draw_candidates(origin:Vector2) -> Array[CellDefinition]:
	var span := _tile * BUCKET_EDGE
	var first := -origin / span
	var last := (size - origin) / span
	var anchor_bucket := _bucket(_anchor)
	var min_x := floori(first.x) + anchor_bucket.x
	var min_z := floori(first.y) + anchor_bucket.y
	var max_x := ceili(last.x) + anchor_bucket.x
	var max_z := ceili(last.y) + anchor_bucket.y
	# At a wide zoom, scanning authored cells is cheaper than enumerating empty buckets.
	var width := max_x - min_x
	var height := max_z - min_z
	if width >= _buckets.size() or height >= _buckets.size() or width * height >= _buckets.size():
		return world.cells
	var cells:Array[CellDefinition] = []
	for x in range(min_x, max_x):
		for z in range(min_z, max_z):
			var bucket := Vector2i(x, z)
			if _buckets.has(bucket):
				cells.append_array(_buckets[bucket])
	return cells


func _gui_input(event:InputEvent) -> void:
	if not world:
		return
	if _dragging_region:
		if event is InputEventMouseMotion:
			if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
				_update_region_pointer(event.position)
			else:
				_clear_region_selection()
			accept_event()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_update_region_pointer(event.position)
			_complete_region_selection()
			accept_event()
			return
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
		_move_view(-event.relative / _tile)
		queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				var coords:Variant = _cell_at(event.position)
				if coords != null:
					_clear_region_selection()
					if region_selection_enabled and event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
						grab_focus()
						_selection_start = coords
						_selection_corner = coords
						_dragging_region = true
						queue_redraw()
					elif event.double_click:
						cell_open_requested.emit(coords)
					else:
						cell_selected.emit(coords)
			MOUSE_BUTTON_RIGHT:
				_clear_region_selection()
				var coords:Variant = _cell_at(event.position)
				if coords != null:
					_request_cell_menu(coords, event.position)
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var cursor:Vector2 = (event.position - size * 0.5) / _tile
				var minimum_tile := minf(0.05, _fit_tile()) if not _buckets.is_empty() else 0.05
				_tile = clampf(_tile * (1.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.18), minimum_tile, 128)
				_move_view(cursor - (event.position - size * 0.5) / _tile)
				queue_redraw()
			_: return
		accept_event()
	elif event is InputEventKey and event.pressed and selection is Vector2i:
		_handle_key(event)


func _handle_key(event:InputEventKey) -> void:
	if _selection_start is Vector2i and event.keycode == KEY_ESCAPE:
		_clear_region_selection()
		accept_event()
		return
	var direction := Vector2i.ZERO
	match event.keycode:
		KEY_LEFT: direction = Vector2i.LEFT
		KEY_RIGHT: direction = Vector2i.RIGHT
		KEY_UP: direction = Vector2i.UP
		KEY_DOWN: direction = Vector2i.DOWN
	if direction != Vector2i.ZERO and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
		if _dragging_region:
			return
		var current:Vector2i = _selection_corner if event.shift_pressed and _selection_start is Vector2i else selection
		var column:int = current.x + direction.x
		var row:int = current.y + direction.y
		if column >= MIN_COORD and column <= MAX_COORD and row >= MIN_COORD and row <= MAX_COORD:
			var coords := Vector2i(column, row)
			if event.shift_pressed:
				if _selection_start == null:
					_selection_start = selection
				_selection_corner = coords
				reveal_cell(coords)
				queue_redraw()
			else:
				_clear_region_selection()
				cell_step_requested.emit(coords)
		accept_event()
	elif not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			if _selection_start is Vector2i:
				_complete_region_selection()
			else:
				cell_open_requested.emit(selection)
			accept_event()
		if event.keycode == KEY_MENU or (event.keycode == KEY_F10 and event.shift_pressed):
			var point := _rect(selection).get_center().clamp(Vector2.ZERO, size)
			_request_cell_menu(selection, point)
			accept_event()


func _update_region_pointer(point:Vector2) -> void:
	var coords:Variant = _cell_at(point.clamp(Vector2.ZERO, (size - Vector2.ONE).max(Vector2.ZERO)))
	if coords is Vector2i and coords != _selection_corner:
		_selection_corner = coords
		queue_redraw()


func _complete_region_selection() -> void:
	var start:Vector2i = _selection_start
	var corner := _selection_corner
	_clear_region_selection()
	region_selected.emit(start, corner)


func _clear_region_selection() -> void:
	_selection_start = null
	_dragging_region = false
	queue_redraw()


func _request_cell_menu(coords:Vector2i, point:Vector2) -> void:
	cell_menu_requested.emit(coords, Vector2i(get_screen_transform() * point))


func _origin() -> Vector2:
	return size * 0.5 - _center * _tile


func _fit_tile() -> float:
	return _fit_bounds(_minimum, _maximum)


func _fit_bounds(minimum:Vector2i, maximum:Vector2i) -> float:
	var available := (size - Vector2(36, 36)).max(Vector2(100, 100))
	var width := float(maximum.x) - minimum.x + 1.0
	var height := float(maximum.y) - minimum.y + 1.0
	return minf(available.x / width, available.y / height)


func _move_view(offset:Vector2) -> void:
	_set_view_center(float(_anchor.x) + _center.x + offset.x, float(_anchor.y) + _center.y + offset.y)


func _set_view_center(column:float, row:float) -> void:
	column = clampf(column, MIN_COORD + 0.5, MAX_COORD + 0.5)
	row = clampf(row, MIN_COORD + 0.5, MAX_COORD + 0.5)
	_anchor = Vector2i(floori(column / BUCKET_EDGE) * BUCKET_EDGE, floori(row / BUCKET_EDGE) * BUCKET_EDGE)
	_center = Vector2(column - _anchor.x, row - _anchor.y)


func _cell_at(point:Vector2) -> Variant:
	var offset := (point - _origin()) / _tile
	var column := _anchor.x + floori(offset.x)
	var row := _anchor.y + floori(offset.y)
	if column < MIN_COORD or column > MAX_COORD or row < MIN_COORD or row > MAX_COORD:
		return null
	return Vector2i(column, row)


func _cell_offset(coords:Vector2i) -> Vector2:
	return Vector2(int(coords.x) - int(_anchor.x), int(coords.y) - int(_anchor.y))


static func parse_coordinates(x_text:String, z_text:String) -> Variant:
	var x := x_text.strip_edges()
	var z := z_text.strip_edges()
	if x.length() > 11 or z.length() > 11 or not x.is_valid_int() or not z.is_valid_int():
		return null
	var column := x.to_int()
	var row := z.to_int()
	return Vector2i(column, row) if coordinates_in_bounds(column, row) else null


static func coordinates_in_bounds(column:int, row:int) -> bool:
	return column >= MIN_COORD and column <= MAX_COORD and row >= MIN_COORD and row <= MAX_COORD


static func _bucket(coords:Vector2i) -> Vector2i:
	return Vector2i(floori(float(coords.x) / BUCKET_EDGE), floori(float(coords.y) / BUCKET_EDGE))


func _rect(coords:Vector2i) -> Rect2:
	return Rect2(_origin() + _tile * _cell_offset(coords), Vector2.ONE * _tile)
