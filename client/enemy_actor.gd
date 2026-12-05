extends Node3D

const BODY := preload("res://素材/Boss/skeleton_warrior.glb")
const AXE := preload("res://素材/装备/skeleton_axe.glb")
var hp := 0
var target := Vector3.ZERO
var swing_id := -1
var big := false
var body: Node3D
var animation: AnimationPlayer
var bar := Label3D.new()

func _ready() -> void:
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
	add_child(bar)
	bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bar.font_size = 32
	bar.pixel_size = 0.005
	bar.modulate = Color("#ffc18d")

func sync(data: PackedStringArray) -> void:
	target = Vector3(data[0].to_float(),data[1].to_float(),0)
	hp = data[2].to_int()
	big = data[5]=="1"
	body.scale = Vector3.ONE * (1.05 if big else 0.68)
	body.rotation.y = data[3].to_float()*1.12
	var count := data[4].to_int()
	if swing_id < 0: position = target
	elif count != swing_id:
		var clip := &"1H_Melee_Attack_Chop" if big else &"1H_Melee_Attack_Slice_Horizontal"
		animation.play(clip,0.04)
		animation.speed_scale = animation.get_animation(clip).length / (0.85 if big else 0.58)
	swing_id = count
	visible = hp > 0
	bar.visible = not big
	bar.position.y = 2.05
	bar.text = "斥候   %d" % hp

func _process(delta: float) -> void:
	if not visible: return
	var moving := position.distance_to(target)>0.025
	position = position.lerp(target,1-exp(-18*delta))
	if animation.is_playing() and "Attack" in animation.current_animation: return
	var clip := &"Walking_A" if moving else &"Idle_Combat"
	if animation.current_animation != clip:
		animation.speed_scale=1.0
		animation.play(clip,0.1)
