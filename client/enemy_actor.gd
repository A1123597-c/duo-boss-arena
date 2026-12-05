extends Node3D

const BODY := preload("res://素材/Boss/skeleton_warrior.glb")
const AXE := preload("res://素材/装备/skeleton_axe.glb")
var hp := -1
var target := Vector3.ZERO
var swing_id := -1
var big := false
var body: Node3D
var animation: AnimationPlayer
var bar := Label3D.new()
var tell := MeshInstance3D.new()
var attack_clip: StringName
var binding := Node3D.new()
var staggered := false
var hit_material := StandardMaterial3D.new()
var hit_meshes: Array[MeshInstance3D] = []
var flash_left := 0.0

var sprite: AnimatedSprite3D
static var scout_frames: SpriteFrames

func make_sprite() -> AnimatedSprite3D:
	if scout_frames == null:
		scout_frames = SpriteFrames.new()
		var atlas := load("res://vm_art/scout.png") as Texture2D
		var names := [&"idle",&"walk",&"slice",&"chop",&"shock",&"hit"]
		for row in names.size():
			var clip: StringName = names[row]
			scout_frames.add_animation(clip)
			scout_frames.set_animation_loop(clip,row < 2)
			scout_frames.set_animation_speed(clip,[6.0,12.0,14.0,9.5,8.0,40.0][row])
			for col in 8:
				var cell := AtlasTexture.new()
				cell.atlas = atlas
				cell.region = Rect2(col*256,row*256,256,256)
				scout_frames.add_frame(clip,cell)
	var view := AnimatedSprite3D.new()
	view.sprite_frames = scout_frames
	view.pixel_size = 3.6/256.0
	view.position.y = 1.42
	view.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	view.play(&"idle")
	return view

func _ready() -> void:
	if OS.get_name() == "Linux":
		body = Node3D.new()
		add_child(body)
		sprite = make_sprite()
		body.add_child(sprite)
	else:
		build_skeleton()
	build_indicators()

func build_skeleton() -> void:
	body = BODY.instantiate()
	add_child(body)
	animation = body.find_child("AnimationPlayer",true,false)
	for clip in [&"Idle_Combat",&"Walking_A"]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var rig := body.find_child("Skeleton3D",true,false) as Skeleton3D
	var hand := BoneAttachment3D.new()
	rig.add_child(hand)
	hand.bone_name = "handslot.r"
	hand.add_child(AXE.instantiate())

func build_indicators() -> void:
	add_child(bar)
	bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bar.font_size = 32
	bar.pixel_size = 0.005
	bar.modulate = Color("#ffc18d")
	var ring := TorusMesh.new()
	ring.inner_radius = 0.71
	ring.outer_radius = 0.84
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#ff6933")
	tell.mesh = ring
	tell.material_override = mat
	tell.position.y = 0.14
	tell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tell)
	tell.hide()
	build_binding()
	hit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hit_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hit_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hit_material.albedo_color = Color(0.9, 0.9, 1.0, 0.45)
	for mesh in body.find_children("*", "MeshInstance3D", true, false):
		hit_meshes.append(mesh as MeshInstance3D)

func build_binding() -> void:
	add_child(binding)
	binding.hide()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#82efff")
	var rim := TorusMesh.new()
	rim.inner_radius = 0.55
	rim.outer_radius = 0.64
	rim.rings = 32
	rim.ring_segments = 6
	var band := MeshInstance3D.new()
	band.mesh = rim
	band.material_override = mat
	binding.add_child(band)
	band.position.y = 0.15
	var crystal := CylinderMesh.new()
	crystal.top_radius = 0.0
	crystal.bottom_radius = 0.085
	crystal.height = 0.42
	crystal.radial_segments = 4
	for i in 6:
		var point := MeshInstance3D.new()
		point.mesh = crystal
		point.material_override = mat
		binding.add_child(point)
		var angle := TAU * i / 6.0
		point.position = Vector3(cos(angle)*0.59, 0.33, sin(angle)*0.59)

func sync(data: PackedStringArray) -> void:
	target = Vector3(data[0].to_float(),data[1].to_float(),0)
	var next_hp := data[2].to_int()
	if next_hp < hp and next_hp > 0:
		for mesh in hit_meshes:
			mesh.material_overlay = hit_material
		flash_left = 0.10
	hp = next_hp
	big = data[5]=="1"
	body.scale = Vector3.ONE * (1.05 if big else 0.68)
	body.rotation.y = data[3].to_float()*1.12
	var count := data[4].to_int()
	var shock := data.size() >= 8 and data[6] == "1"
	var charging := shock and data[7].to_int() > 0
	tell.visible = hp > 0 and charging
	if charging:
		tell.scale = Vector3.ONE * ((1.55 if big else 1.12) + 0.16*sin(data[7].to_float()*0.52))
	binding.visible = hp > 0 and data.size() >= 10 and data[8].to_int() > 0
	var stagger_ticks := data[9].to_int() if data.size() >= 10 else 0
	if swing_id < 0 or binding.visible or stagger_ticks > 0: position = target
	if sprite != null:
		sprite.flip_h = data[3].to_int() < 0
		if stagger_ticks > 0 and not staggered:
			sprite.stop()
			sprite.play(&"hit")
		elif (swing_id >= 0 and count != swing_id) or (swing_id < 0 and charging):
			sprite.stop()
			sprite.play(&"shock" if shock else (&"chop" if big else &"slice"))
	elif stagger_ticks > 0 and not staggered:
		var hit := animation.get_animation(&"Hit_A")
		animation.play(&"Hit_A", 0.015)
		animation.speed_scale = hit.length / 0.2
		animation.seek(maxf(0.0, 0.2 - stagger_ticks / 30.0) * animation.speed_scale, true)
	elif (swing_id >= 0 and count != swing_id) or (swing_id < 0 and charging):
		if shock:
			attack_clip = &"Spellcast_Raise"
		else:
			attack_clip = &"1H_Melee_Attack_Chop" if big else &"1H_Melee_Attack_Slice_Horizontal"
		animation.play(attack_clip,0.04)
		var duration := 1.0 if shock else (0.85 if big else 0.58)
		animation.speed_scale = animation.get_animation(attack_clip).length / duration
	staggered = stagger_ticks > 0
	swing_id = count
	visible = hp > 0
	bar.visible = not big or charging
	bar.position.y = 3.15 if big else 2.05
	bar.text = "冲击波蓄力" if charging else "斥候   %d" % hp
	if binding.visible: bar.text += "  ·  定身"
	if staggered: bar.text += "  ·  硬直"

func _process(delta: float) -> void:
	if not visible: return
	if flash_left > 0.0:
		flash_left = maxf(0.0, flash_left - delta)
		if flash_left == 0.0:
			for mesh in hit_meshes:
				mesh.material_overlay = null
	if staggered: return
	var moving := not binding.visible and position.distance_to(target)>0.025
	position = position.lerp(target,1-exp(-18*delta))
	if sprite != null:
		if sprite.animation in [&"idle",&"walk"] or not sprite.is_playing():
			sprite.play(&"walk" if moving else &"idle")
		return
	if animation.is_playing() and animation.current_animation == attack_clip: return
	var clip := &"Walking_A" if moving else &"Idle_Combat"
	if animation.current_animation != clip:
		animation.speed_scale=1.0
		animation.play(clip,0.1)
