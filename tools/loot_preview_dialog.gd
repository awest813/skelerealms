@tool
extends AcceptDialog

const Sampler := preload("res://addons/skelerealms/tools/loot_preview_sampler.gd")

var _table:SKLootTable
var _rolls:SpinBox
var _seed:SpinBox
var _level:SpinBox
var _level_settings:HBoxContainer
var _conditional:CheckBox
var _results:Tree
var _summary:Label


func _ready() -> void:
	title = "Preview Loot"
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(520, 250)
	add_child(content)
	var options := HBoxContainer.new()
	content.add_child(options)
	_rolls = _number_field(options, "Rolls", 1, Sampler.MAX_ROLLS, 200)
	_seed = _number_field(options, "Seed", 0, 2147483647, 1)
	var run := Button.new()
	run.text = "Run Preview"
	run.pressed.connect(_run_preview)
	options.add_child(run)
	_level_settings = HBoxContainer.new()
	content.add_child(_level_settings)
	_level = _number_field(_level_settings, "Test Level", 1, 1000, 1)
	_level.allow_greater = true
	_conditional = CheckBox.new()
	_conditional.text = "Include conditional lists"
	_conditional.tooltip_text = "Treat every conditional list as active for this preview."
	content.add_child(_conditional)
	_summary = Label.new()
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_summary)
	_results = Tree.new()
	_results.columns = 4
	_results.column_titles_visible = true
	_results.hide_root = true
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.set_column_title(0, "Result")
	_results.set_column_title(1, "Type")
	_results.set_column_title(2, "Rolls with Result")
	_results.set_column_title(3, "Avg. per Roll")
	_results.set_column_expand_ratio(0, 3)
	content.add_child(_results)


func open_table(table:SKLootTable) -> void:
	_table = table
	_level_settings.visible = table.find_children("*", "Node", true, false).any(func(node:Node): return node is SKLTLeveledPool)
	_run_preview()
	popup_centered_clamped(Vector2i(670, 390), 0.9)


func _number_field(container:Control, title_text:String, minimum:float, maximum:float, initial:float) -> SpinBox:
	var label := Label.new()
	label.text = title_text
	container.add_child(label)
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = 1.0
	field.value = initial
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.add_child(field)
	return field


func _run_preview() -> void:
	if not is_instance_valid(_table):
		return
	_rolls.apply()
	_seed.apply()
	_level.apply()
	var report := Sampler.new().sample(_table, int(_rolls.value), int(_seed.value), _conditional.button_pressed, int(_level.value))
	_results.clear()
	var root := _results.create_item()
	var count:int = report.rolls
	for row:Dictionary in report.rows:
		var item := _results.create_item(root)
		item.set_text(0, row.label)
		item.set_text(1, row.kind)
		item.set_text(2, "%.1f%%" % (float(row.hits) * 100.0 / count))
		item.set_text(3, "%.2f" % (float(row.total) / count))
		if not row.path.is_empty():
			item.set_tooltip_text(0, row.path)
	var notes := PackedStringArray(report.skipped)
	if count < report.requested:
		notes.append("Preview stopped at the work limit")
	if report.rows.is_empty():
		notes.append("No confirmed drops")
	_summary.text = "%d rolls" % count
	if _level_settings.visible:
		_summary.text += " at level %d" % int(_level.value)
	if not notes.is_empty():
		_summary.text += " · " + " · ".join(notes)
	_summary.tooltip_text = _summary.text
