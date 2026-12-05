extends Node3D

const SKINS := {
	"W": "res://素材/角色/卡提希娅/warrior.tscn",
	"M": "res://素材/角色/守岸人/shorekeeper.glb",
}
const ROLE_NAMES := {"W": "卡提希娅", "M": "守岸人"}
const COLORS := [Color("#86ddff"), Color("#ffd180"), Color("#bef095")]
const SPAWNS := [-2.25, 2.25, 0.0]

const SLASH := preload("res://slash.tres")
const CAST := preload("res://cast.tres")

const STAFF := preload("res://素材/装备/staff.glb")
var sprite: AnimatedSprite3D
var wand: Node3D
var target_height := 0.0
var seat: int
var role := ""
var target_x := 0.0
var facing := 1.0
var moving_for := 0.0
var model: Node3D
var animator: AnimationPlayer
var evading := false
var invincible := false
var dash_settle := 0.0
var trail := MeshInstance3D.new()
var health := Label3D.new()
var marker := Label3D.new()


func setup(number: int) -> void:
	seat = number
	facing = -1.0 if seat == 2 else 1.0
	marker.text = "P%d" % seat
	marker.font_size = 44
	marker.pixel_size = 0.006
	marker.outline_size = 9
	marker.modulate = COLORS[seat - 1]
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(marker)
	health.position.y = 2.43
	health.font_size = 32
	health.pixel_size = 0.004
	health.modulate = Color("#83e3ac")
	health.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(health)
	set_health(100)
	build_dodge_trail()
	hide()


func build_dodge_trail() -> void:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var y := 0.48 + 0.32*i
		mesh.surface_add_vertex(Vector3(-0.18, y+0.07, 0.3))
		mesh.surface_add_vertex(Vector3(-0.22, y-0.045, 0.3))
		mesh.surface_add_vertex(Vector3(-1.5-0.34*i, y+0.12, 0.3))
	mesh.surface_end()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color("#a6efffc9")
	trail.mesh = mesh
	trail.material_override = mat
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)
	trail.hide()


func set_protection(dashing: bool, immune: bool) -> void:
	evading = dashing
	trail.visible = dashing
	if dashing:
		dash_settle = 0.12
		trail.rotation.y = PI if facing < 0 else 0.0
	if invincible != immune:
		invincible = immune
		marker.text = "P%d · 无敌" % seat if immune else "P%d" % seat
		marker.modulate = Color("#ffe18d") if immune else COLORS[seat-1]


func set_health(hp: int) -> void:
	var bars := ceili(hp / 10.0)
	health.text = "▰".repeat(bars) + "▱".repeat(10-bars) + "  %d" % hp if hp > 0 else "已倒下"


func update_from_server(new_role: String, units: int) -> void:
	var next_x: float = SPAWNS[seat - 1] + units * 0.2
	if not visible:
		position.x = next_x
		moving_for = 0.0
	elif not is_equal_approx(next_x, target_x):
		facing = signf(next_x - target_x)
		moving_for = 0.16
	target_x = next_x
	if new_role != role:
		set_skin(new_role)
	model.rotation.y = facing * 0.78
	show()


static func vm_sprite(role_id: String) -> AnimatedSprite3D:
	var texture := load("res://vm_art/" + role_id + ".png") as Texture2D
	var frames := SpriteFrames.new()
	var clips := [&"idle", &"run", &"strike"]
	for row in clips.size():
		var clip: StringName = clips[row]
		frames.add_animation(clip)
		frames.set_animation_loop(clip, clip != &"strike")
		frames.set_animation_speed(clip, [5.0, 12.0, 19.0][row])
		for col in 8:
			var cell := AtlasTexture.new()
			cell.atlas = texture
			cell.region = Rect2(col*256, row*256, 256, 256)
			frames.add_frame(clip,cell)
	var view := AnimatedSprite3D.new()
	view.sprite_frames = frames
	view.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	view.pixel_size = 3.6/256.0
	view.position.y = 1.42
	view.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.play(&"idle")
	return view

func set_skin(new_role: String) -> void:
	role = new_role
	if is_instance_valid(model):
		remove_child(model)
		model.queue_free()
	marker.position.y = 2.76
	if OS.get_name() == "Linux":
		model = Node3D.new()
		add_child(model)
		sprite = vm_sprite(role)
		model.add_child(sprite)
		return
	var skin: PackedScene = load(SKINS[role])
	model = skin.instantiate() as Node3D
	model.scale = Vector3.ONE * 0.86
	add_child(model)
	if role == "M":
		var rig := model.find_child("Skeleton3D",true,false) as Skeleton3D
		var grip := BoneAttachment3D.new()
		rig.add_child(grip)
		grip.bone_name = "RightHand"
		var staff := STAFF.instantiate() as Node3D
		grip.add_child(staff)
		staff.scale = Vector3.ONE * 0.8
		wand = staff
	marker.position.y = 2.76
	animator = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var combat := AnimationLibrary.new()
	combat.add_animation(&"strike", SLASH if role == "W" else CAST)
	animator.add_animation_library(&"combat", combat)
	for clip: StringName in [&"Idle", &"Running_A"]:
		animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animator.play(&"Idle")


func _process(delta: float) -> void:
	if not visible or (animator == null and sprite == null):
		return
	position.y = lerpf(position.y,target_height,1-exp(-26*delta))
	dash_settle = maxf(0.0, dash_settle - delta)
	var speed := 16.0 if evading or dash_settle > 0 else 2.5
	position.x = move_toward(position.x, target_x, speed * delta)
	var lean := -0.32*facing if evading else 0.0
	model.rotation.z = lerp_angle(model.rotation.z, lean, 1.0-exp(-22.0*delta))
	moving_for = maxf(0.0, moving_for - delta)
	if sprite != null:
		sprite.flip_h = facing < 0
		if sprite.animation != &"strike" or not sprite.is_playing():
			sprite.play(&"run" if moving_for > 0.0 else &"idle")
		return
	if animator.is_playing() and animator.current_animation == &"combat/strike":
		return
	var clip := &"Running_A" if moving_for > 0.0 else &"Idle"
	if animator.current_animation != clip:
		animator.play(clip, 0.10)

func play_strike(direction: float, speed := 1.0) -> bool:
	if visible and sprite != null:
		sprite.flip_h = direction < 0
		sprite.stop()
		sprite.play(&"strike",speed)
		return true
	if not visible or not is_instance_valid(animator):
		return false
	animator.stop()
	animator.play(&"combat/strike", 0.0, speed)
	model.rotation.y = direction * 0.78
	return true


func attack(direction: float) -> void:
	if not play_strike(direction): return
	if role == "M":
		var casting_model := model
		await get_tree().create_timer(0.12).timeout
		if not visible or model != casting_model or (sprite == null and not is_instance_valid(wand)): return
	var fx := MeshInstance3D.new()
	get_parent().add_child(fx)
	fx.position = position + Vector3(direction * 0.45, 1.25, 0.32)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fx.material_override = mat
	var tween := fx.create_tween()
	if role == "W":
		var arc := ImmediateMesh.new()
		arc.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in 25:
			var t := i / 24.0
			var angle := lerpf(-1.15, 1.45, t)
			var ray := Vector3(direction * cos(angle), sin(angle), 0)
			arc.surface_add_vertex(ray * 1.25)
			arc.surface_add_vertex(ray * (1.25 - 0.22 * sin(PI*t)))
		arc.surface_end()
		fx.mesh = arc
		mat.albedo_color = Color("#fff2ad")
		fx.rotation.z = direction * 0.45
		tween.tween_property(fx,"rotation:z",-direction*0.6,0.22)
	else:
		fx.global_position = global_position + Vector3(direction*0.65,1.65,0.32) if sprite != null else wand.to_global(Vector3(0,0.95,0))
		fx.mesh = SphereMesh.new()
		fx.scale = Vector3(0.85,0.27,0.27)
		mat.albedo_color = Color("#74eaff")
		tween.tween_property(fx,"position",position + Vector3(direction*5.0,1.25,0.32),0.28)
	tween.parallel().tween_property(mat,"albedo_color:a",0.0,0.15).set_delay(0.12)
	tween.tween_callback(fx.queue_free)
