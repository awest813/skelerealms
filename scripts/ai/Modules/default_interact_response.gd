extends AIModule


func initialize() -> void:
	if not _npc.interacted.is_connected(on_interact):
		_npc.interacted.connect(on_interact)
	if _npc._interactive_component:
		_npc._interactive_component.interact_verb = "TALK"


func on_interact(refID:StringName) -> void:
	_npc.start_dialogue.emit()
	_npc._busy = true


func get_type() -> String:
	return "DefaultInteractResponseModule"
