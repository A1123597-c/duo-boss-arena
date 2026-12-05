extends Node3D

const SKINS := {
	"W": preload("res://素材/角色/卡提希娅/warrior.tscn"),
	"M": preload("res://素材/角色/守岸人/shorekeeper.glb"),
}
const ROLE_NAMES := {"W": "卡提希娅", "M": "守岸人"}
const COLORS := [Color("#86ddff"), Color("#ffd180"), Color("#bef095")]
const SPAWNS := [-2.25, 2.25, 0.0]

var seat: int
var role := ""
var target_x := 0.0
var facing := 1.0
var moving_for := 0.0
var model: Node3D
var animator: AnimationPlayer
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
	hide()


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


func set_skin(new_role: String) -> void:
	role = new_role
	if is_instance_valid(model):
		remove_child(model)
		model.queue_free()
	var skin: PackedScene = SKINS[role]
	model = skin.instantiate() as Node3D
	model.scale = Vector3.ONE * 0.86
	add_child(model)
	marker.position.y = 2.76
	animator = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip: StringName in [&"Idle", &"Running_A"]:
		animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animator.play(&"Idle")


func _process(delta: float) -> void:
	if not visible or animator == null:
		return
	position.x = move_toward(position.x, target_x, 5.5 * delta)
	moving_for = maxf(0.0, moving_for - delta)
	var clip := &"Running_A" if moving_for > 0.0 else &"Idle"
	if animator.current_animation != clip:
		animator.play(clip, 0.10)
