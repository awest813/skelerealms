@tool
class_name DoorArrivalHost
extends Resource
## The saved editor binding between a layout and its authored CellStreamer.

## Stored as a path so a host that loads this layout cannot create a resource cycle.
@export var scene_path:String
@export var streamer_path:NodePath
@export var transform:Transform3D = Transform3D.IDENTITY
