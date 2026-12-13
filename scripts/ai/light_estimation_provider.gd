class_name LightEstimation
extends Node3D
## Estimates how lit a point is by rendering a tiny octahedron from above and
## below into two SubViewports and averaging their luminance.
##
## The cameras and octahedron live inside SubViewports, which break the 3D
## transform chain: moving this node does not move them. The probe therefore
## places them explicitly at the sample point (keeping their authored offsets).
## Requests are serialized: concurrent callers wait their turn instead of
## moving the probe out from under each other mid-render.

const interpolation_method:Image.Interpolation = Image.INTERPOLATE_BILINEAR
## Returned when the renderer cannot provide an image (headless/dummy
## renderer): assume lit so stealth never blinds every NPC.
const UNLIT_FALLBACK := 1.0
## Render layer of the probe octahedron (layer 10 in [code]light_probe.tscn[/code]).
const PROBE_LAYERS := 1048064 # layers 10-20

## Render layers whose lights reach the probe. A camera's cull mask also culls
## lights, so lights must share a layer in this mask (default: layer 1, where
## lights live by default). Geometry on these layers within ~0.13 m of the
## sample point is also seen by the probe cameras and can shade the reading.
@export_flags_3d_render var light_layers:int = 1

var svpt: SubViewport
var svpb: SubViewport
## Sampling nodes inside the viewports and their authored local offsets.
var _probe_nodes:Array[Node3D] = []
var _probe_offsets:Array[Vector3] = []
var _busy:bool = false


## Calculates a light level at a given point.
## Output appears to be vaguely logarithmic, but has been scaled to have 1 be roughly
## in direct sunlight.
func get_light_level_for_point(point:Vector3) -> float:
	while _busy:
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return UNLIT_FALLBACK
	_busy = true
	global_position = point
	place_probe_nodes(point)
	await RenderingServer.frame_post_draw
	var top := _viewport_luminance(svpt)
	var bottom := _viewport_luminance(svpb)
	_busy = false
	if top < 0.0 or bottom < 0.0:
		return UNLIT_FALLBACK
	return ((top + bottom) / 2.0) / 0.4 # average top and bottom


## Move the in-viewport sampling nodes to [param point]. Public for tests.
func place_probe_nodes(point:Vector3) -> void:
	for i in _probe_nodes.size():
		var n := _probe_nodes[i]
		if is_instance_valid(n):
			n.global_position = point + _probe_offsets[i]


## Average luminance of a viewport, or -1 when no image is available.
func _viewport_luminance(viewport:SubViewport) -> float:
	if viewport == null:
		return -1.0
	var tex := viewport.get_texture()
	if tex == null:
		return -1.0
	var img:Image = tex.get_image()
	if img == null or img.is_empty():
		return -1.0
	img.resize(1, 1, interpolation_method)
	return img.get_pixel(0, 0).get_luminance()


func _ready() -> void:
	svpt = get_node_or_null(^"SViewportTop") as SubViewport
	svpb = get_node_or_null(^"SViewportBottom") as SubViewport
	_probe_nodes.clear()
	_probe_offsets.clear()
	for vp:SubViewport in [svpt, svpb]:
		if vp == null:
			continue
		for child in vp.get_children():
			if child is Node3D:
				_probe_nodes.append(child)
				_probe_offsets.append((child as Node3D).position)
			if child is Camera3D:
				(child as Camera3D).cull_mask = PROBE_LAYERS | light_layers
