extends Node3D

const Avatar := preload("res://player_avatar.gd")
const FLOOR := preload("res://素材/场景/floor_tile_large.glb")
const FOUNDATION := preload("res://素材/场景/floor_foundation_front.glb")
const CLASS_NAMES := {"W": "战士 · 卡提希娅", "M": "法师 · 守岸人"}
const CAPACITY := 3
const HEARTBEAT_INTERVAL_MS := 2000
const SERVER_SILENCE_MS := 15000
const RoomHost := preload("res://room_host.gd")

const Ruins := preload("res://ruins.gd")
const EnemyActor := preload("res://enemy_actor.gd")
const SkillEffect := preload("res://skill_effect.gd")
var active_effects := {}
var no_target_until := 0
var terrain := Ruins.new()
var enemies: Array[EnemyActor] = []
var phase := -1
var offline := false
var solo_child := {}
var reward_lines: Array[String] = []
var host_process: RefCounted
var waiting_for_host := false
var admitted := false
var connect_deadline := 0
var next_heartbeat := 0
var last_snapshot := 0

@onready var camera: Camera3D = $Camera
@onready var status_label: Label = %Status
@onready var warrior: Button = %Warrior
@onready var mage: Button = %Mage

var avatars: Array[Avatar] = []
var peer := StreamPeerTCP.new()
var seat := 0
var incoming := ""
var move_delay := 0.0


func place(asset: PackedScene, at: Vector3) -> void:
	var node := asset.instantiate() as Node3D
	$Courtyard.add_child(node)
	node.position = at


# Draw all copies of a stone mesh together while preserving its UVs and materials.
func batch_tiles(asset: PackedScene, positions: Array[Vector3]) -> void:
	var source := asset.instantiate() as Node3D
	$Courtyard.add_child(source)
	var parts := source.find_children("*","MeshInstance3D",true,false)
	if source is MeshInstance3D: parts.append(source)
	for part: MeshInstance3D in parts:
		if part.mesh == null: continue
		var copies := MultiMesh.new()
		copies.transform_format = MultiMesh.TRANSFORM_3D
		copies.mesh = part.mesh
		copies.instance_count = positions.size()
		for i in positions.size():
			copies.set_instance_transform(i, Transform3D(Basis.IDENTITY,positions[i])*part.global_transform)
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = copies
		batch.material_override = part.material_override
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		$Courtyard.add_child(batch)
	source.free()

func _ready() -> void:
	if OS.get_name() == "Linux":
		$Sun.shadow_enabled = false
		get_viewport().scaling_3d_scale = 0.55
		get_viewport().mesh_lod_threshold = 5.0
	%Chat.submitted.connect(send_command)
	%ChatToggle.disabled = true
	add_child(terrain)
	%BossHealth.hide()
	camera.look_at(Vector3(0, 1.45, 0))
	%Leave.pressed.connect(leave_game)
	if OS.get_name() == "Linux":
		var tiles: Array[Vector3] = []
		var stones: Array[Vector3] = []
		for tile in range(-6,7):
			for row in 3: tiles.append(Vector3(tile*4.0,0,-row*4.0))
		for stone in range(-13,14): stones.append(Vector3(stone*2.0,-2.14,1))
		batch_tiles(FLOOR, tiles)
		batch_tiles(FOUNDATION, stones)
		var env: Environment = $Environment.environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("#879da7")
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.sky = null
		frame_label = Label.new()
		$HUD.add_child(frame_label)
		frame_label.position = Vector2(14,52)
		frame_label.add_theme_constant_override("outline_size",4)
		frame_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame_start = Time.get_ticks_msec()
	else:
		for tile in range(-6, 7):
			for row in range(3):
				place(FLOOR, Vector3(tile * 4.0, 0, -row * 4.0))
		for stone in range(-13, 14):
			place(FOUNDATION, Vector3(stone * 2.0, -2.14, 1.0))
	for number in range(1, CAPACITY + 1):
		avatars.append(create_avatar(number))
	warrior.pressed.connect(send_command.bind("W"))
	mage.pressed.connect(send_command.bind("M"))
	offline = Session.mode == Session.Mode.SOLO
	if offline:
		host_process = RoomHost.new()
		var path: String = host_process.executable()
		if FileAccess.file_exists(path):
			solo_child = OS.execute_with_pipe(path, ["--solo"], false)
		if solo_child.is_empty():
			stop_connection("无法启动本地模拟器，请先编译 C++ 房间服。")
		return
	if Session.mode == Session.Mode.HOST:
		host_process = RoomHost.new()
		if not host_process.start(Session.port):
			stop_connection(host_process.message)
			return
		status_label.text = "正在创建房间…"
		waiting_for_host = true
	else:
		connect_to_room()


func connect_to_room() -> void:
	connect_deadline = Time.get_ticks_msec() + 6500
	if Session.port < 1 or Session.port > 65535 or peer.connect_to_host(Session.address, Session.port) != OK:
		stop_connection("连接失败，请检查主机地址和端口。")


func leave_game() -> void:
	get_tree().change_scene_to_file("res://main_menu.tscn")


func create_avatar(number: int) -> Avatar:
	var actor := Avatar.new()
	add_child(actor)
	actor.setup(number)
	return actor


func clear_seat(index: int) -> void:
	var actor := avatars[index]
	if not actor.visible:
		return
	actor.hide()
	remove_child(actor)
	actor.queue_free()
	avatars[index] = create_avatar(index + 1)


func _exit_tree() -> void:
	if admitted and not offline and peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		peer.put_data("Q".to_ascii_buffer())
	peer.disconnect_from_host()
	if not solo_child.is_empty():
		solo_child.stdio.close()
		if OS.is_process_running(solo_child.pid): OS.kill(solo_child.pid)
		solo_child.clear()
	if host_process:
		host_process.release(admitted)


func stop_connection(message: String) -> void:
	status_label.text = message
	seat = 0
	for i in avatars.size():
		clear_seat(i)
	for enemy in enemies:
		enemy.hide()
		enemy.queue_free()
	enemies.clear()
	update_effects(PackedStringArray(["FX"]))
	%AbilityBar.hide()
	%BossHealth.hide()
	%BossName.text = ""
	%Reward.text = ""
	warrior.disabled = true
	mage.disabled = true
	%Chat.set_open(false)
	%ChatToggle.disabled = true
	peer.disconnect_from_host()
	set_process(false)


func send_command(command: String) -> void:
	if offline:
		if not solo_child.is_empty():
			solo_child.stdio.store_buffer(command.to_ascii_buffer())
		return
	if seat > 0 and peer.put_data(command.to_ascii_buffer()) != OK:
		stop_connection("连接已断开，请重新进入房间")


func read_messages() -> void:
	var available := peer.get_available_bytes()
	if available <= 0:
		return
	var result := peer.get_data(available)
	if result[0] != OK:
		stop_connection("读取连接失败")
		return
	var data: PackedByteArray = result[1]
	if data.is_empty():
		return
	consume(data)
	last_snapshot = Time.get_ticks_msec()


func consume(data: PackedByteArray) -> void:
	incoming += data.get_string_from_ascii()
	if seat == 0:
		seat = incoming.left(1).to_int()
		incoming = incoming.substr(1)
		if seat < 1 or seat > CAPACITY:
			stop_connection("房间已满（3/3）")
			return
		status_label.text = "P%d · 已加入房间" % seat
		admitted = true
		%ChatToggle.disabled = false
		if not offline: peer.set_no_delay(true)
		send_command("C" if offline else "CH")
		next_heartbeat = Time.get_ticks_msec() + HEARTBEAT_INTERVAL_MS
		send_command(Session.role if CLASS_NAMES.has(Session.role) else "V")
	var end := incoming.find("\n")
	while end >= 0:
		apply_snapshot(incoming.left(end).strip_edges())
		incoming = incoming.substr(end + 1)
		end = incoming.find("\n")


func apply_snapshot(line: String) -> void:
	var fields := line.split(" ", false)
	match fields[0]:
		"FX":
			update_effects(fields)
			return
		"CAST":
			var index := fields[1].to_int()-1
			if index >= 0 and index < CAPACITY and avatars[index].role == fields[2]:
				avatars[index].play_strike(fields[3].to_float(), 0.82)
			if index == seat-1: no_target_until = 0
			return
		"NO_TARGET":
			no_target_until = Time.get_ticks_msec() + 1200
			return
		"CHAT":
			if fields.size() == 3:
				%Chat.receive(fields[1].to_int(), fields[2].hex_decode().get_string_from_utf8())
			return
		"LEVEL":
			terrain.configure(fields)
			return
		"WORLD":
			update_world(fields)
			return
		"ATK":
			var n := fields[1].to_int()-1
			if n >= 0 and n < CAPACITY: avatars[n].attack(fields[2].to_float())
			return
		"REWARD":
			reward_lines.append("P%s 攻击力提高 %s 点" % [fields[1],fields[2]])
			%Reward.text = "   ·   ".join(reward_lines)
			return
	if fields.size() != CAPACITY + 1 or fields[0] != "ROOM":
		return
	var count := 0
	for i in CAPACITY:
		var token := fields[i + 1]
		if token == "-":
			clear_seat(i)
			continue
		var pair := token.split(":")
		if pair.size() != 2 or not CLASS_NAMES.has(pair[0]) or not pair[1].is_valid_int():
			return
		avatars[i].update_from_server(pair[0], pair[1].to_int())
		count += 1
	var mine := avatars[seat - 1]
	if not mine.visible:
		return
	if offline:
		status_label.text = "单机  ·  " + CLASS_NAMES[mine.role]
	else:
		status_label.text = "P%d  ·  %s      %d/%d 在线" % [seat, CLASS_NAMES[mine.role], count, CAPACITY]
	warrior.disabled = false
	mage.disabled = false
	warrior.set_pressed_no_signal(mine.role == "W")
	mage.set_pressed_no_signal(mine.role == "M")


func update_effects(fields: PackedStringArray) -> void:
	var seen := {}
	for i in range(1, fields.size()):
		var data := fields[i].split(":")
		var id := data[0].to_int()
		var effect: SkillEffect = active_effects.get(id)
		if effect == null:
			effect = SkillEffect.new()
			add_child(effect)
			effect.setup(data[1], terrain.ground_height)
			active_effects[id] = effect
		effect.sync(data)
		seen[id] = true
	for id: int in active_effects.keys():
		if not seen.has(id):
			active_effects[id].hide()
			active_effects[id].queue_free()
			active_effects.erase(id)


func cooldown_text(ticks: int) -> String:
	return "就绪" if ticks == 0 else "%.1f 秒" % (ceilf(ticks/3.0)/10.0)


func show_abilities(actor: Avatar, skill_cd: int, dodge_cd: int) -> void:
	%AbilityBar.show()
	var mage_role := actor.role == "M"
	var skill_name := "星落法阵" if mage_role else "剑波"
	var state := cooldown_text(skill_cd)
	if mage_role and Time.get_ticks_msec() < no_target_until:
		state = "8 米内无目标"
	%SkillState.text = "K  %s · %s" % [skill_name, state]
	%DodgeState.text = "Shift  闪避 · " + ("进行中" if actor.evading else cooldown_text(dodge_cd))
	%GodState.text = "1  无敌 · " + ("开" if actor.invincible else "关")
	%GodState.modulate = Color("#ffe995") if actor.invincible else Color.WHITE


func update_world(fields: PackedStringArray) -> void:
	var new_phase := fields[1].to_int()
	if new_phase != phase:
		for enemy in enemies:
			enemy.hide()
			enemy.queue_free()
		enemies.clear()
		phase = new_phase
	terrain.seal.visible = phase == 0 and terrain.loaded
	for i in CAPACITY:
		if not avatars[i].visible:
			continue
		var values := fields[i+3].split(":")
		avatars[i].target_height = values[0].to_float()
		avatars[i].set_health(values[1].to_int())
		avatars[i].facing = values[2].to_float()
		if values.size() >= 7:
			avatars[i].set_protection(values[3].to_int() > 0, values[6] == "1")
			if i == seat-1:
				show_abilities(avatars[i], values[4].to_int(), values[5].to_int())
		if avatars[i].model:
			avatars[i].model.rotation.y = avatars[i].facing*0.78
	var alive := 0
	for i in range(fields.size()-6):
		if i == enemies.size():
			var enemy := EnemyActor.new()
			add_child(enemy)
			enemies.append(enemy)
		enemies[i].sync(fields[i+6].split(":"))
		if enemies[i].hp > 0: alive += 1
	%BossHealth.visible = phase == 3
	match phase:
		0: %BossName.text = "沿庭院向右，踏入金色召唤阵 →"
		1: %BossName.text = "第一波   ·   剩余斥候 %d / 2" % alive
		2: %BossName.text = "第一波已清除   ·   守卫即将抵达"
		3:
			%BossName.text = "骷髅守卫    %d / 300" % enemies[0].hp
			%BossHealth.value = enemies[0].hp
		4: %BossName.text = "挑战成功   ·   骷髅守卫已击败"
		5: %BossName.text = "队伍已倒下   ·   返回菜单重新挑战"
	if reward_lines.is_empty() and fields[2].to_int()>0:
		%Reward.text = "队伍增益   ·   攻击力 +%s" % fields[2]


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or seat == 0 or not is_processing(): return
	if %Chat.visible:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			%Chat.set_open(false)
		return
	if event.keycode == KEY_V:
		get_viewport().set_input_as_handled()
		%Chat.set_open(true)
		return
	var command: String
	match event.keycode:
		KEY_K: command = "K"
		KEY_SHIFT:
			var direction := int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A))
			command = "E"
			if direction < 0: command = "<"
			if direction > 0: command = ">"
		KEY_1, KEY_KP_1: command = "I"
		KEY_SPACE: command = "U"
		KEY_J: command = "J"
		_: return
	get_viewport().set_input_as_handled()
	send_command(command)


var frame_label: Label
var frame_start := 0
var frame_count := 0

func _process(delta: float) -> void:
	if frame_label != null:
		frame_count += 1
		var now := Time.get_ticks_msec()
		if now-frame_start >= 1000:
			var fps := 1000.0*frame_count/(now-frame_start)
			frame_label.text = "%.0f FPS" % fps
			if OS.get_cmdline_user_args().has("--measure-fps"):
				var sample := FileAccess.open("user://vm-fps.csv",FileAccess.READ_WRITE)
				if sample == null: sample = FileAccess.open("user://vm-fps.csv",FileAccess.WRITE)
				if sample != null:
					sample.seek_end()
					sample.store_line("%d,%.1f,%s" % [phase,fps,RenderingServer.get_video_adapter_name()])
			frame_start = now
			frame_count = 0
	if waiting_for_host:
		var state: int = host_process.ready_state()
		if state == 0:
			return
		waiting_for_host = false
		if state < 0:
			stop_connection(host_process.message)
			return
		connect_to_room()
	if offline:
		if solo_child.is_empty() or not OS.is_process_running(solo_child.pid):
			stop_connection("本地模拟器已退出。")
			return
		var pipe: FileAccess = solo_child.stdio
		var available := pipe.get_length()
		if available > 0: consume(pipe.get_buffer(available))
	else:
		peer.poll()
		if not admitted and Time.get_ticks_msec() >= connect_deadline:
			stop_connection("连接超时，请检查主机地址、端口和房间状态。")
			return
		var connection := peer.get_status()
		if connection == StreamPeerTCP.STATUS_CONNECTING:
			return
		if connection != StreamPeerTCP.STATUS_CONNECTED:
			stop_connection("连接已关闭。" if admitted else "未能连接房间，请确认房主已创建房间。")
			return
		read_messages()
		if not is_processing(): return
		var now := Time.get_ticks_msec()
		if admitted and now - last_snapshot >= SERVER_SILENCE_MS:
			stop_connection("房间连接超时，请返回菜单重新加入。")
			return
		if admitted and now >= next_heartbeat:
			send_command("H")
			next_heartbeat = now + HEARTBEAT_INTERVAL_MS
	if seat < 1 or seat > CAPACITY or not is_processing():
		return
	var mine := avatars[seat - 1]
	if not mine.visible:
		return
	camera.position.x = lerpf(camera.position.x, mine.position.x, 1.0 - exp(-6.0 * delta))
	camera.position.y = lerpf(camera.position.y,3.9 + mine.position.y*0.42,1-exp(-5*delta))
	move_delay = maxf(0.0, move_delay - delta)
	if move_delay <= 0.0 and not %Chat.visible:
		var direction := int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A))
		if direction != 0:
			send_command("R" if direction > 0 else "L")
			move_delay = 0.08
