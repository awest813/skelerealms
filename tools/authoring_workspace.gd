@tool
extends TabContainer
## Shared entry point for Skelerealms authoring tools inside the Godot editor.

signal reveal_requested


func add_page(page: Control, title: String) -> void:
	add_child(page)
	set_tab_title(get_tab_idx_from_control(page), title)


func reveal(page: Control) -> void:
	if page.get_parent() != self:
		return
	current_tab = get_tab_idx_from_control(page)
	reveal_requested.emit()
