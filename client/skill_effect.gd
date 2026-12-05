extends Node3D

# The server sends both the age and position, including to players joining mid-cast.
const TICK_RATE := 30.0
var kind := ""
var sample_position := Vector3.ZERO
var direction := 1
var age := 0
var lifetime := 1
var reach := 1.0
var between_ticks := 0.0
var ground_height: Callable

var disc: Node3D
var beam: MeshInstance3D
var shock_mesh: ImmediateMesh
var shock_edge: StandardMaterial3D
var shock_crest: StandardMaterial3D
var last_half_tick := -1

func ink(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	return mat

func mesh_node(parent: Node3D, mesh: Mesh, mat: Material = null) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = mat
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item

func setup(code: String, ground: Callable) -> void:
	kind = code
	ground_height = ground
	match kind:
		"B":
			blade_arc(1.15, 0.54, -0.26, Color("#e96a25af"))
			blade_arc(1.04, 0.32, 0.0, Color("#ffbb45"))
			blade_arc(0.96, 0.12, 0.10, Color("#fff6cf"))
		"S":
			build_sigil()
		"P":
			shock_edge = ink(Color("#e34021d9"))
			shock_crest = ink(Color("#ffbf60"))
			shock_mesh = ImmediateMesh.new()
			mesh_node(self, shock_mesh)

func blade_arc(height: float, width: float, offset: float, color: Color) -> void:
	var arc := ImmediateMesh.new()
	arc.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 31:
		var t := i / 30.0
		var a := lerpf(-1.4, 1.4, t)
		var edge := Vector3(offset + cos(a)*0.59, sin(a)*height, offset*0.04)
		arc.surface_add_vertex(edge)
		arc.surface_add_vertex(edge - Vector3.RIGHT * width * sin(PI*t))
	arc.surface_end()
	mesh_node(self, arc, ink(color))

func ring(parent: Node3D, radius: float, thickness: float, mat: Material) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = radius - thickness
	torus.outer_radius = radius
	torus.rings = 48
	torus.ring_segments = 6
	mesh_node(parent, torus, mat)

func build_sigil() -> void:
	var violet := ink(Color("#aa83ff"))
	var ice := ink(Color("#b2fcff"))
	var tilt := Node3D.new()
	add_child(tilt)
	tilt.rotation.x = deg_to_rad(22)
	disc = Node3D.new()
	tilt.add_child(disc)
	ring(disc, 1.0, 0.055, violet)
	ring(disc, 0.81, 0.024, ice)
	var chord := BoxMesh.new()
	chord.size = Vector3(sqrt(3.0)*0.77, 0.018, 0.025)
	var jewel := SphereMesh.new()
	jewel.radius = 0.055
	jewel.height = 0.15
	for i in 6:
		var a := i * TAU / 6
		var axis := Vector3(cos(a), 0, sin(a))
		var line := mesh_node(disc, chord, violet)
		line.position = axis * 0.385
		line.rotation.y = -a + PI/2
		mesh_node(disc, jewel, ice).position = axis * 0.9
	var column := CylinderMesh.new()
	column.top_radius = 0.13
	column.bottom_radius = 0.035
	column.height = 1.0
	beam = mesh_node(self, column, ice)

func sync(fields: PackedStringArray) -> void:
	sample_position = Vector3(fields[2].to_float(), fields[3].to_float(), 0)
	direction = fields[4].to_int()
	age = fields[5].to_int()
	lifetime = fields[6].to_int()
	reach = fields[7].to_float()
	between_ticks = 0.0
	draw_at(float(age))

func _process(delta: float) -> void:
	between_ticks = minf(1.0, between_ticks + delta*TICK_RATE)
	draw_at(minf(lifetime, age + between_ticks))

func draw_at(tick: float) -> void:
	position = sample_position
	match kind:
		"B":
			var next_x := position.x + direction * reach * (tick-age) / lifetime
			position.y += float(ground_height.call(next_x)) - float(ground_height.call(position.x))
			position.x = next_x
			position.z = 0.32
			rotation.y = PI if direction < 0 else 0.0
		"S":
			disc.rotation.y = tick * 0.042
			disc.scale = Vector3.ONE * reach
			# Each half-second pulse coincides with an authoritative damage tick.
			var in_pulse := fmod(tick, 15.0)
			beam.visible = tick >= 15 and in_pulse < 5
			if beam.visible:
				var length := maxf(0.5, position.y-float(ground_height.call(position.x))-0.45)
				var width := 1.5-in_pulse*0.23
				beam.scale = Vector3(width, length, width)
				beam.position.y = -length/2
		"P":
			var half_tick := floori(tick*2)
			if half_tick != last_half_tick:
				last_half_tick = half_tick
				var radius := maxf(0.09, reach * tick / lifetime)
				shock_mesh.clear_surfaces()
				shock_band(radius, 0.23, 0.07, shock_edge)
				shock_band(radius, 0.075, 0.19, shock_crest)

func shock_band(radius: float, width: float, lift: float, mat: Material) -> void:
	# Sample the actual slope on both edges; the damaging rim follows the ground.
	shock_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, mat)
	for i in 49:
		var angle := TAU*i/48
		for edge in 2:
			var r := radius if edge == 0 else maxf(0.015, radius-width)
			var x := cos(angle)*r
			var y := float(ground_height.call(position.x+x))-position.y+0.06
			if edge == 0: y += lift
			shock_mesh.surface_add_vertex(Vector3(x,y,sin(angle)*r*0.58))
	shock_mesh.surface_end()
