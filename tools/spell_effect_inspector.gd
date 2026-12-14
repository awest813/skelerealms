@tool
extends EditorInspectorPlugin
## Pick a spell's effect IDs from the project's startup registry.


func _can_handle(object:Object) -> bool:
	return object is Spell


func _parse_property(_object:Object, _type:Variant.Type, name:String, _hint:PropertyHint,
		_hint_text:String, _usage:int, _wide:bool) -> bool:
	if name != "spell_effects":
		return false
	add_property_editor(name, EffectList.new())
	return true


class EffectList extends EditorProperty:
	var _effects:ItemList
	var _registered:OptionButton
	var _literal:LineEdit
	var _remove:Button
	var _up:Button
	var _down:Button
	var _status:Label
	var _config:SKConfig
	var _read_only := false


	func _init() -> void:
		name = &"SkelerealmsSpellEffects"
		var layout := VBoxContainer.new()
		add_child(layout)
		set_bottom_editor(layout)
		_effects = ItemList.new()
		_effects.custom_minimum_size.y = 70
		_effects.item_selected.connect(func(_index:int): _refresh_actions())
		layout.add_child(_effects)
		var actions := HBoxContainer.new()
		layout.add_child(actions)
		_registered = OptionButton.new()
		_registered.fit_to_longest_item = false
		_registered.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_registered.item_selected.connect(_select_registered)
		actions.add_child(_registered)
		add_focusable(_registered)
		_remove = Button.new()
		_remove.text = "Remove"
		_remove.pressed.connect(_remove_selected)
		actions.add_child(_remove)
		add_focusable(_remove)
		_up = Button.new()
		_up.text = "Up"
		_up.pressed.connect(_move_selected.bind(-1))
		actions.add_child(_up)
		add_focusable(_up)
		_down = Button.new()
		_down.text = "Down"
		_down.pressed.connect(_move_selected.bind(1))
		actions.add_child(_down)
		add_focusable(_down)
		_literal = LineEdit.new()
		_literal.placeholder_text = "Enter another effect ID and press Enter"
		_literal.text_submitted.connect(_add_literal)
		layout.add_child(_literal)
		add_focusable(_literal)
		_status = Label.new()
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		layout.add_child(_status)


	func _update_property() -> void:
		var spell := get_edited_object() as Spell
		if not spell:
			return
		var available := _registry_ids()
		var old_selection := _effects.get_selected_items()
		_effects.clear()
		var missing := 0
		for id in spell.spell_effects:
			var text := String(id)
			if available.get(id, 0) != 1:
				missing += 1
				text += " · Verify registration"
			_effects.add_item(text)
		if not old_selection.is_empty() and old_selection[0] < _effects.item_count:
			_effects.select(old_selection[0])
		_registered.clear()
		_registered.add_item("Add registered effect…")
		_registered.select(0)
		var names := available.keys()
		names.sort()
		for id in names:
			if available[id] == 1 and id not in spell.spell_effects:
				_registered.add_item(String(id))
		_status.text = ""
		if missing > 0:
			_status.text = "%d effect IDs need a unique registration. Check SKConfig or the game's startup scripts." % missing
		elif available.is_empty():
			_status.text = "Register a Status Effect from the Content Browser."
		_status.visible = not _status.text.is_empty()
		_refresh_actions()


	func _set_read_only(read_only:bool) -> void:
		_read_only = read_only
		_refresh_actions()


	func _refresh_actions() -> void:
		var selected := _effects.get_selected_items()
		_remove.disabled = _read_only or selected.is_empty()
		_up.disabled = _remove.disabled or selected[0] == 0
		_down.disabled = _remove.disabled or selected[0] + 1 >= _effects.item_count
		_registered.disabled = _read_only or _registered.item_count <= 1
		_literal.editable = not _read_only


	func _registry_ids() -> Dictionary[StringName, int]:
		var ids:Dictionary[StringName, int] = {}
		var path := String(ProjectSettings.get_setting("skelerealms/config_path", ""))
		var config := ResourceLoader.load(path) as SKConfig if not path.is_empty() and ResourceLoader.exists(path) else null
		if config != _config:
			if _config:
				_config.changed.disconnect(_update_property)
			_config = config
			if _config:
				_config.changed.connect(_update_property, CONNECT_DEFERRED)
		if _config:
			for effect in _config.status_effects:
				if effect and not effect.name.is_empty():
					ids[effect.name] = ids.get(effect.name, 0) + 1
		return ids


	func _select_registered(index:int) -> void:
		if index > 0 and index < _registered.item_count:
			_add_id(StringName(_registered.get_item_text(index)))


	func _add_literal(value:String) -> void:
		_add_id(StringName(value.strip_edges()), true)
		_literal.clear()


	func _add_id(id:StringName, allow_repeat:bool = false) -> void:
		var spell := get_edited_object() as Spell
		if _read_only or not spell or id.is_empty() or (not allow_repeat and id in spell.spell_effects):
			return
		var ids := spell.spell_effects.duplicate()
		ids.append(id)
		_change_effects(spell, ids, "Add Spell Effect")


	func _remove_selected() -> void:
		var selection := _effects.get_selected_items()
		var spell := get_edited_object() as Spell
		if _read_only or not spell or selection.is_empty() or selection[0] >= spell.spell_effects.size():
			return
		var ids := spell.spell_effects.duplicate()
		ids.remove_at(selection[0])
		_change_effects(spell, ids, "Remove Spell Effect")


	func _move_selected(direction:int) -> void:
		var selection := _effects.get_selected_items()
		var spell := get_edited_object() as Spell
		if _read_only or not spell or selection.is_empty() or selection[0] >= spell.spell_effects.size():
			return
		var index := int(selection[0])
		var destination := index + direction
		if destination < 0 or destination >= spell.spell_effects.size():
			return
		var ids := spell.spell_effects.duplicate()
		var id:StringName = ids.pop_at(index)
		ids.insert(destination, id)
		_effects.select(destination)
		_change_effects(spell, ids, "Reorder Spell Effects")


	func _change_effects(spell:Spell, ids:Array[StringName], action:String) -> void:
		var undo := EditorInterface.get_editor_undo_redo()
		undo.create_action(action, UndoRedo.MERGE_DISABLE, spell)
		undo.add_do_property(spell, &"spell_effects", ids)
		undo.add_undo_property(spell, &"spell_effects", spell.spell_effects)
		undo.add_do_method(spell, &"emit_changed")
		undo.add_undo_method(spell, &"emit_changed")
		undo.commit_action()
		_update_property()
