extends Node3D

const ARCH := preload("res://素材/场景/wall_archedwindow_open.glb")
const BROKEN := preload("res://素材/场景/wall_broken.glb")
const PILLAR := preload("res://素材/场景/pillar_decorated.glb")
const BLUE := preload("res://素材/场景/banner_patternB_blue.glb")
const RED := preload("res://素材/场景/banner_patternB_red.glb")
const RUBBLE := preload("res://素材/场景/rubble_large.glb")
const TORCH := preload("res://素材/场景/torch_lit.glb")
var seal := Node3D.new()
var loaded := false
var solid_surfaces: Array[Vector4] = []
var panorama := Sprite3D.new()

func surface_mat(color: Color, unlit := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if unlit:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

func geometry(mesh: Mesh, at: Vector3, mat: Material, parent: Node3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	parent.add_child(node)
	node.position = at
	return node

func block(size: Vector3, at: Vector3, mat: Material) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return geometry(mesh, at, mat, self)

func prop(asset: PackedScene, at: Vector3, factor := 1.0) -> void:
	var node := asset.instantiate() as Node3D
	add_child(node)
	node.position = at
	node.scale = Vector3.ONE * factor

func _ready() -> void:
	panorama.texture = preload("res://素材/背景/observatory.png")
	panorama.pixel_size = 50.0 / panorama.texture.get_width()
	panorama.position = Vector3(0, 3.7, -24)
	panorama.shaded = false
	panorama.transparent = false
	add_child(panorama)
	for i in range(-4,5, 3 if OS.get_name() == "Linux" else 1):
		var x := i * 7.0
		if i%3 == 0:
			prop(ARCH, Vector3(x-3, -0.8, -9),0.55)
		elif i%3 == 1:
			prop(BROKEN, Vector3(x+2,-0.65,-11),0.58)
		if i%2 == 0:
			prop(PILLAR,Vector3(x+3,-0.25,-5.2),0.52)
			prop(BLUE if i%4==0 else RED,Vector3(x+3,-0.25,-5),0.52)
			prop(TORCH,Vector3(x+3,0.65,-4.6),0.48)
		else:
			prop(RUBBLE,Vector3(x-1,-0.1,-4.5),0.22)
	add_child(seal)
	seal.hide()

func ground_height(x: float) -> float:
	var height := 0.0
	for span in solid_surfaces:
		if x >= span.x and x <= span.y:
			height = maxf(height, lerpf(span.z, span.w, (x-span.x)/(span.y-span.x)))
	return height

func configure(fields: PackedStringArray) -> void:
	if loaded: return
	loaded = true
	var stone := surface_mat(Color("#465860"))
	var cap := surface_mat(Color("#a19678"))
	for i in range(2,fields.size()):
		var v := fields[i].split(":")
		var left := v[0].to_float()
		var right := v[1].to_float()
		var lo := v[2].to_float()
		var hi := v[3].to_float()
		if v[4] == "0":
			solid_surfaces.append(Vector4(left, right, lo, hi))
		var center := Vector3((left+right)/2,(lo+hi)/2,0)
		if v[4]=="1": center.z = -0.84
		var angle := atan2(hi-lo,right-left)
		var length := Vector2(right-left,hi-lo).length()
		var depth := 0.30 if v[4]=="1" else 1.6
		# Offset in the slab normal so its upper face matches the server's line.
		var normal := Vector3(-sin(angle),cos(angle),0)
		block(Vector3(length,depth,1.5),center-normal*depth/2,stone).rotation.z=angle
		block(Vector3(length,0.065,1.54),center-normal*0.0325,cap).rotation.z=angle
		if v[4]=="1":
			for side in [-1,1]:
				block(Vector3(0.24,lo,0.45),Vector3(center.x+side*length*0.32,lo/2,-1.27),stone)
	seal.position = Vector3(fields[1].to_float(),0.07,0)
	var gold := surface_mat(Color("#ffd47c"),true)
	var disk := CylinderMesh.new()
	disk.top_radius = 1.04
	disk.bottom_radius = 1.04
	disk.height = 0.035
	geometry(disk,Vector3(0,-0.035,0),surface_mat(Color("#355152")),seal)
	for radius: float in [0.73,1.03]:
		var ring := TorusMesh.new()
		ring.inner_radius = radius-0.045
		ring.outer_radius = radius
		geometry(ring,Vector3.ZERO,gold,seal)
	for i in 8:
		var rune := PrismMesh.new()
		rune.size = Vector3(0.09,0.36,0.09)
		var angle := TAU*i/8
		geometry(rune,Vector3(cos(angle)*0.88,0.21,sin(angle)*0.88),gold,seal)
	seal.show()

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam: panorama.position.x = cam.position.x * 0.64
	if seal.visible:
		seal.rotate_y(delta*0.6)
