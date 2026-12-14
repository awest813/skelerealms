class_name SKModsPanel
extends PanelContainer
## Displays the mod load report for the current game session.

const MENU_KEY := &"mods"

var service:SKUIService
var _tabs:TabBar
var _search:LineEdit
var _table:Tree
var _empty:Label


func _ready() -> void:
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "Mods"
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func(): service.close_menu(MENU_KEY))
	header.add_child(close)

	_tabs = TabBar.new()
	for caption in ["Load Order", "Record Changes", "Problems"]:
		_tabs.add_tab(caption)
	_tabs.tab_changed.connect(func(_tab:int): _refresh())
	content.add_child(_tabs)
	_search = LineEdit.new()
	_search.placeholder_text = "Filter this list"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_text:String): _refresh())
	content.add_child(_search)

	_table = Tree.new()
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.select_mode = Tree.SELECT_ROW
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_table)
	_empty = Label.new()
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_empty)

	visibility_changed.connect(_on_visibility_changed)
	ModLoader.load_report_changed.connect(_refresh_if_visible)
	_refresh()


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_refresh()
		_search.grab_focus()


func _input(event:InputEvent) -> void:
	if is_visible_in_tree() and service and event.is_action_pressed(&"ui_cancel") and service.is_top_menu(MENU_KEY):
		get_viewport().set_input_as_handled()
		service.close_menu(MENU_KEY)


func _refresh_if_visible() -> void:
	if is_visible_in_tree():
		_refresh()


func _refresh() -> void:
	var report := ModLoader.last_load_report
	var rows:Array[PackedStringArray] = []
	var headings:PackedStringArray
	var empty_text:String
	match _tabs.current_tab:
		1:
			headings = ["Record", "Mod", "Replaces", "Current Provider"]
			empty_text = "No record changes this session."
			for change:Dictionary in report.changes:
				var replaces := String(change.overrides)
				rows.append(PackedStringArray([change.record, change.mod, replaces if replaces else "New record",
					report.providers.get(change.record, "")]))
		2:
			headings = ["Mod or Pack", "Problem"]
			empty_text = "No mod loading problems."
			var ids:Array = report.blocked.keys()
			ids.sort()
			for id in ids:
				rows.append(PackedStringArray([id, report.blocked[id]]))
			for file:String in report.pack_errors:
				rows.append(PackedStringArray([file, "Could not mount this pack. Check the file and its game version."]))
		_:
			headings = ["#", "Mod", "ID", "Requires"]
			empty_text = "No mods loaded this session."
			for index in report.order.size():
				var manifest:ModManifest = report.order[index]
				rows.append(PackedStringArray([str(index + 1), manifest.mod_name if manifest.mod_name else manifest.mod_id,
					manifest.mod_id, ", ".join(manifest.dependencies) if not manifest.dependencies.is_empty() else "None"]))

	_table.clear()
	_table.columns = headings.size()
	for column in headings.size():
		_table.set_column_title(column, headings[column])
		_table.set_column_expand(column, headings[column] != "#")
		_table.set_column_custom_minimum_width(column, 36 if headings[column] == "#" else 92)
		_table.set_column_expand_ratio(column, 3 if _tabs.current_tab == 2 and column == 1 else 1)
	var root := _table.create_item()
	var query := _search.text.strip_edges().to_lower()
	for row in rows:
		if not query.is_empty() and not " ".join(row).to_lower().contains(query):
			continue
		var item := _table.create_item(root)
		for column in row.size():
			item.set_text(column, row[column])
			item.set_tooltip_text(column, row[column])
	var shown := root.get_child_count()
	_table.visible = shown > 0
	_empty.visible = shown == 0
	if _empty.visible:
		_empty.text = empty_text if rows.is_empty() else "No matches. Try another filter."
