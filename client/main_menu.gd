extends Node3D

const ArenaScene := preload("res://arena.tscn")
const Avatar := preload("res://player_avatar.gd")
const GOLD := Color("#e5c38d")
const PALE := Color("#f4f2ed")
const MUTED := Color("#b3c3cb")
enum Page { HOME, MODE, NETWORK, CLASS }

@onready var heading: Label = %Heading
@onready var hint: Label = %Hint
@onready var actions: VBoxContainer = %Actions
@onready var caption: Label = %Caption
@onready var subcaption: Label = %Subcaption
@onready var stage: Node3D = %Display

var current_page := Page.HOME
var mode := Session.Mode.SOLO
var role := "W"
var address := "127.0.0.1"
var port_text := "19740"
var model: Node3D
var shown_role := ""
var class_w: Button
var class_m: Button


func _ready() -> void:
	if OS.get_name() == "Linux":
		$Sun.shadow_enabled = false
		get_viewport().scaling_3d_scale = 0.55
		get_viewport().mesh_lod_threshold = 5.0
	if Session.read_direct_join():
		get_tree().call_deferred("change_scene_to_packed", ArenaScene)
		return
	$Camera.look_at(Vector3(0, 1.38, 0))
	show_page(Page.HOME)


func panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(5)
	style.set_border_width_all(1)
	style.border_color = border
	style.content_margin_left = 14
	style.content_margin_right = 14
	return style


func color_button(button: Button, active: bool) -> void:
	var bg := GOLD if active else Color("#172e3be8")
	var fg := Color("#142431") if active else PALE
	button.add_theme_stylebox_override("normal", panel_style(bg, GOLD if active else Color("#475a67")))
	button.add_theme_stylebox_override("hover", panel_style(bg.lightened(0.15), GOLD))
	button.add_theme_stylebox_override("pressed", panel_style(bg.darkened(0.1), GOLD))
	var focus := panel_style(Color.TRANSPARENT, Color("#f6ddb2"))
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, fg)


func button(parent: Control, label: String, key: String, callback: Callable, primary := false) -> Button:
	var b := Button.new()
	b.name = key
	b.text = label
	b.custom_minimum_size.y = 41
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 16)
	color_button(b, primary)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b


func row() -> HBoxContainer:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 10)
	actions.add_child(container)
	return container


func entry(label: String, key: String, value: String, changed: Callable) -> LineEdit:
	var line := row()
	var prompt := Label.new()
	prompt.text = label
	prompt.custom_minimum_size.x = 70
	line.add_child(prompt)
	var field := LineEdit.new()
	field.name = key
	field.text = value
	field.custom_minimum_size.y = 35
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_stylebox_override("normal", panel_style(Color("#111f29"), Color("#506875")))
	field.text_changed.connect(changed)
	line.add_child(field)
	return field


func preview(which: String) -> void:
	if shown_role != which:
		if is_instance_valid(model):
			stage.remove_child(model)
			model.queue_free()
		if OS.get_name() == "Linux":
			model = Avatar.vm_sprite(which)
			stage.add_child(model)
		else:
			var skin: PackedScene = load(Avatar.SKINS[which])
			model = skin.instantiate()
			stage.add_child(model)
			model.rotation.y = -0.33
			var animator := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
			animator.get_animation(&"Idle").loop_mode = Animation.LOOP_LINEAR
			animator.play(&"Idle")
		shown_role = which
	caption.text = Avatar.ROLE_NAMES[which]
	subcaption.text = "战士" if which == "W" else "法师"


func show_page(page: Page) -> void:
	current_page = page
	for old in actions.get_children():
		actions.remove_child(old)
		old.queue_free()
	hint.modulate = MUTED
	%Back.visible = page != Page.HOME
	heading.add_theme_font_size_override("font_size", 42 if page == Page.HOME else 31)
	match page:
		Page.HOME:
			heading.text = "遗迹庭院"
			hint.text = "挑战骷髅守卫    /    1–3 人"
			button(actions,"开始游戏","Start",show_page.bind(Page.MODE),true).grab_focus()
			button(actions,"退出游戏","Quit",get_tree().quit)
		Page.MODE:
			heading.text = "选择游戏模式"
			hint.text = "单机直接入场。联机房间可容纳 3 名玩家。"
			button(actions,"单机游戏","Solo",select_solo,true).grab_focus()
			button(actions,"联机游戏","Online",select_online)
		Page.NETWORK:
			heading.text = "联机房间"
			hint.text = "首个窗口创建房间，其余窗口加入。"
			var options := row()
			button(options,"创建房间","Host",set_network.bind(Session.Mode.HOST),mode == Session.Mode.HOST)
			button(options,"加入房间","Join",set_network.bind(Session.Mode.JOIN),mode == Session.Mode.JOIN)
			if mode == Session.Mode.JOIN:
				entry("主机地址","Address",address,func(s: String): address = s)
			entry("端口","Port",port_text,func(s: String): port_text = s)
			button(actions,"下一步","Next",confirm_network,true)
		Page.CLASS:
			heading.text = "选择职业"
			hint.text = "单机庭院" if mode == Session.Mode.SOLO else ("创建房间  ·  TCP " + port_text if mode == Session.Mode.HOST else "加入房间  ·  " + address + ":" + port_text)
			class_w = button(actions,"战士　·　卡提希娅","Warrior",select_role.bind("W"))
			class_m = button(actions,"法师　·　守岸人","Mage",select_role.bind("M"))
			button(actions,"进入游戏","Enter",enter_game,true)
			select_role(role)
	stage.visible = page == Page.CLASS
	$Canvas/Overlay/Nameplate.visible = stage.visible
	$Plinth.visible = stage.visible
	$Brass.visible = stage.visible
	$DistantArch.scale = Vector3.ONE * (1.45 if stage.visible else 2.8)


func select_solo() -> void:
	mode = Session.Mode.SOLO
	show_page(Page.CLASS)


func select_online() -> void:
	mode = Session.Mode.HOST
	show_page(Page.NETWORK)


func set_network(value: Session.Mode) -> void:
	mode = value
	show_page(Page.NETWORK)


func confirm_network() -> void:
	address = address.strip_edges()
	port_text = port_text.strip_edges()
	if not port_text.is_valid_int() or port_text.to_int() < 1 or port_text.to_int() > 65535:
		hint.text = "端口请输入 1 到 65535 之间的整数。"
		hint.modulate = Color("#ffc6ab")
		return
	if mode == Session.Mode.JOIN and (address.is_empty() or address.contains(" ") or address.contains("/")):
		hint.text = "请输入主机的 IPv4 地址或主机名。"
		hint.modulate = Color("#ffc6ab")
		return
	show_page(Page.CLASS)


func select_role(which: String) -> void:
	role = which
	color_button(class_w, role == "W")
	color_button(class_m, role == "M")
	preview(role)


func enter_game() -> void:
	Session.mode = mode
	Session.address = address if mode == Session.Mode.JOIN else "127.0.0.1"
	Session.port = port_text.to_int()
	Session.role = role
	get_tree().change_scene_to_packed(ArenaScene)


func back() -> void:
	match current_page:
		Page.MODE: show_page(Page.HOME)
		Page.NETWORK: show_page(Page.MODE)
		Page.CLASS: show_page(Page.MODE if mode == Session.Mode.SOLO else Page.NETWORK)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and current_page != Page.HOME:
		get_viewport().set_input_as_handled()
		back()
