extends Node3D
## Scenery and collision for The First Row. World positions also anchor the map.

const NashvilleArt := preload("res://scripts/aeternum/nashville_art.gd")

const START := Vector3(0, 0.08, 12)
const QUARRY := Vector3(0, 0, 4)
const SIDEARM := Vector3(1.6, 0, 1.0)
const SHOTGUN := Vector3(10, 0, -25)
const FARM := Vector3(0, 0, -18)
const OLIVIA := Vector3(23, 0, -25)
const LOCKER := Vector3(26, 0, -28)
const WELL := Vector3(5, 0, -19)
const PLOT := Vector3(-7, 0, -23)
const HUSKS := [Vector3(-8, 0, -24), Vector3(-6, 0, -26)]
const MAP_BOUNDS := Rect2(-20, -40, 56, 58)

var _art := NashvilleArt.new()
var signs:Array[Label3D] = []
var crops:Node3D
var well_light:StandardMaterial3D
var husk_mounds:Array[Node3D] = []
var disturbed_soil:Array[Node3D] = []


func _ready() -> void:
	add_child(_art)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#939b80")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#bdc39c")
	environment.environment.ambient_light_energy = 0.66
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 28, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)
	box(self, Vector3(8, -0.5, -11), Vector3(57, 1, 59), Color("#596143"), true)
	box(self, Vector3(0, 0.012, -4), Vector3(4.8, 0.024, 29), Color("#9b8866"))
	box(self, Vector3(11.5, 0.016, -17), Vector3(26, 0.031, 4), Color("#9b8866"))
	box(self, Vector3(23, 0.016, -22), Vector3(4, 0.031, 10), Color("#9b8866"))
	_build_quarry()
	_build_farm()
	_build_rec_center()
	var random := RandomNumberGenerator.new()
	random.seed = 615
	for index in 24:
		var x := random.randf_range(8, 29) if index % 2 == 0 else random.randf_range(-18, -12)
		var z := random.randf_range(-13, 12)
		var tree:String = ["tree_1", "tree_2", "tree_6", "tree_9"][index % 4]
		var height := 4.2 + index % 5 * 0.56
		if _art.place(tree, self, Vector3(x, 0, z), Vector3(4.2, height, 4.2), index * 0.67):
			_add_box_collider(self, Vector3(x, 1.3, z), Vector3(0.38, 2.6, 0.38))
		else:
			box(self, Vector3(x, 1.3, z), Vector3(0.38, 2.6, 0.38), Color("#665644"), true)
			box(self, Vector3(x, 3.0, z), Vector3(2.0, 2.1, 1.7), Color("#354b36"))
	for position in [Vector3(-20, 1, -10), Vector3(36, 1, -10)]:
		box(self, position, Vector3(1, 3, 58), Color("#515941"), true)
	for position in [Vector3(8, 1, 17), Vector3(8, 1, -40)]:
		box(self, position, Vector3(57, 3, 1), Color("#515941"), true)


func _build_quarry() -> void:
	box(self, Vector3(-3.1, 1.5, 10), Vector3(1, 3, 12), Color("#6e7567"), true)
	box(self, Vector3(3.1, 1.5, 10), Vector3(1, 3, 12), Color("#6e7567"), true)
	box(self, Vector3(0, 3.2, 11), Vector3(7, 0.6, 10), Color("#444e44"), true)
	label_at("BUNKER 615", QUARRY + Vector3(0, 2.5, 0))


func _build_farm() -> void:
	var house := FARM + Vector3(0, 0, -4)
	if _art.place("farmhouse", self, house, Vector3(7.5, 4.4, 5.5)):
		_add_box_collider(self, house + Vector3.UP * 1.5, Vector3(5.2, 3, 4.6))
	else:
		box(self, house + Vector3.UP * 1.6, Vector3(7, 3.2, 5), Color("#a59476"), true)
		box(self, house + Vector3.UP * 3.25, Vector3(7.5, 0.4, 5.5), Color("#51534b"))
	if _art.place("barn", self, Vector3(9, 0, -30), Vector3(11, 5, 7.5)):
		_add_box_collider(self, Vector3(9, 1.6, -30), Vector3(10.5, 3.2, 5.0))
	else:
		box(self, Vector3(9, 2, -30), Vector3(8, 4, 6), Color("#794d3f"), true)
	if _art.place("silo", self, Vector3(17, 0, -32), Vector3(4.4, 7.5, 5)):
		_add_box_collider(self, Vector3(17, 2, -32), Vector3(2.5, 4, 2.5))
	_art.place("crate", self, Vector3(5.85, 0, -19.4), Vector3(0.75, 0.55, 0.75))
	var lamp_offset := Vector3(-0.47, 0.86, 0.381)
	if not _art.place("solar_well", self, WELL, Vector3(2.05, 1.7, 1.5)):
		box(self, WELL + Vector3(0, 0.45, 0), Vector3(0.9, 0.9, 0.9), Color("#80908c"))
		box(self, WELL + Vector3(0.45, 1.1, 0), Vector3(0.9, 0.13, 0.6), Color("#465e6c"))
		lamp_offset = Vector3(0, 0.62, 0.457)
	var lamp := box(self, WELL + lamp_offset, Vector3(0.083, 0.045, 0.016), Color("#d3994a"))
	well_light = lamp.mesh.material as StandardMaterial3D
	well_light.emission_enabled = true
	set_well_power(false)
	box(self, PLOT + Vector3(0, 0.025, -1), Vector3(6, 0.05, 7), Color("#584431"))
	for index in HUSKS.size():
		var point:Vector3 = HUSKS[index] + Vector3.UP * 0.051
		var yaw := 0.14 + index * 1.75
		var mound := _art.place("husk_mound", self, point, Vector3(1.05, 0.33, 1.25), yaw)
		if not mound:
			mound = box(self, point + Vector3.UP * 0.09, Vector3(0.85, 0.18, 1.1), Color("#3b4b33"))
		var rupture := _art.place("disturbed_soil", self, point, Vector3(1.16, 0.13, 1.38), yaw)
		if not rupture:
			rupture = box(self, point + Vector3.UP * 0.018, Vector3(0.85, 0.036, 1.1), Color("#3a2c1f"))
		husk_mounds.append(mound)
		disturbed_soil.append(rupture)
		rupture.hide()
	crops = Node3D.new()
	add_child(crops)
	for index in 7:
		var point := PLOT + Vector3(-1.8 + 0.6 * index, 0.055, 0)
		if not _art.place("wheat", crops, point, Vector3(0.52, 0.6, 0.75)):
			box(crops, point + Vector3.UP * 0.25, Vector3(0.09, 0.5, 0.09), Color("#a1b862"))
	crops.hide()
	label_at("STONES RIVER FARM", FARM + Vector3(0, 2.6, 0))
	label_at("SOLAR WELL", WELL + Vector3(0, 1.7, 0))
	label_at("FIRST PLOT", PLOT + Vector3(-2.7, 1.3, 0))


func set_husk_site(index:int, emerged:bool) -> void:
	husk_mounds[index].visible = not emerged
	disturbed_soil[index].visible = emerged


func set_well_power(powered:bool) -> void:
	var status := Color("#6bdf77") if powered else Color("#dc9449")
	well_light.albedo_color = status
	well_light.emission = status if powered else Color.BLACK


func _build_rec_center() -> void:
	box(self, Vector3(26, 1.8, -33), Vector3(15, 3.6, 5), Color("#875d50"), true)
	box(self, Vector3(25, 3.2, -27), Vector3(10, 0.25, 5), Color("#696c5e"), true)
	for index in 5:
		var x := 21.0 + index * 2.0
		_art.place("tile_door" if index == 1 else "tile_wall", self, Vector3(x, 0, -30.35), Vector3(2, 3, 0.4))
		_art.place("deck", self, Vector3(x, 0.013, -29), Vector3(2, 0.08, 2))
		_art.place("deck", self, Vector3(x, 0.013, -27), Vector3(2, 0.08, 2))
	box(self, LOCKER + Vector3(0, 0.65, 0), Vector3(0.7, 1.3, 0.7), Color("#4e6e5e"))
	label_at("CEDAR RIDGE REC CENTER", Vector3(25, 3, -28))
	label_at("SURVEY LOCKER", LOCKER + Vector3(0, 1.6, 0))


func label_at(caption:String, point:Vector3) -> void:
	var marker := Label3D.new()
	marker.text = caption
	marker.font_size = 48
	marker.pixel_size = 0.006
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position = point
	add_child(marker)
	signs.append(marker)


func box(parent:Node3D, point:Vector3, extent:Vector3, color:Color, solid:bool = false) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = extent
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	visual.mesh = mesh
	visual.position = point
	parent.add_child(visual)
	if solid:
		_add_box_collider(visual, Vector3.ZERO, extent)
	return visual


func _add_box_collider(parent:Node3D, position:Vector3, extent:Vector3) -> void:
	var barrier := StaticBody3D.new()
	barrier.position = position
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = extent
	collider.shape = shape
	barrier.add_child(collider)
	parent.add_child(barrier)
