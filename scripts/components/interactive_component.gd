class_name InteractiveComponent
extends SKEntityComponent
## Handles interactions on an entity

## Emitted when this entity is interacted with.
signal interacted(id:String)

## Whether it can be interacted with.
@export var interactible:bool = true
## What tooltip to display when the cursor hovers over this. The RefID is used as the object name.
@export var interact_verb:String = "INTERACT"
## Optional conversation to start for a player interaction. Add its definition
## to the project's [member SKConfig.dialogues] or register it in game code.
@export var dialogue_id:StringName
## A callback (that returns String) that allows you to get a custom string for interact text rather than
## using the RefID.
## For example: If you dynamically created an NPC (eg. spawning is a Spider enemy), you could instead grab
## a translated version of your handmade NPCData's ID rather than trying to translate a randomly generated
## RefID.
var translation_callback:Callable
## Gets the translated RefID, or, if applicable, whatever is returned by [member translation_callback]
var interact_name:String:
	get:
		if not translation_callback.is_null():
			return translation_callback.call()
		else:
			return tr(parent_entity.name)


func _init() -> void:
	name = "InteractiveComponent"

## Interact with this as the player.
## Shorthand for [codeblock] interact("Player") [/codeblock].
func interact_by_player() -> void:
	interact("Player")

## Interact with this entity. Pass in the refID of the interactor.
func interact(refID:String) -> void:
	interacted.emit(refID)
	if dialogue_id.is_empty() or not interactible or DialogueSystem.is_in_dialogue() or not _is_player(refID):
		return
	if DialogueSystem.has_dialogue(dialogue_id):
		DialogueSystem.start_dialogue(dialogue_id)


func _is_player(ref_id:StringName) -> bool:
	if ref_id == &"Player":
		return true
	var manager := SKEntityManager.instance
	var actor := manager.entities.get(ref_id) as SKEntity if manager else null
	return is_instance_valid(actor) and actor.has_component("PlayerComponent")
