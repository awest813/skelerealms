class_name SKSettlementBlueprint
extends Resource
## A buildable kit. Put its scene origin at the placement socket.

@export var id:StringName
@export var display_name:String
@export var scene:PackedScene
@export var currency:StringName
@export_range(0, 1000000, 1, "or_greater") var cost:int = 0
## Empty means it fits any socket. Otherwise list permitted marker names.
@export var allowed_sockets:Array[StringName] = []
