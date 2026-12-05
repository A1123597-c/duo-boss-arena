extends PanelContainer

signal submitted(wire: String)
const HISTORY_LIMIT := 60
var history := PackedStringArray()
var unread := 0

@onready var editor: LineEdit = %ChatInput
@onready var log_view: RichTextLabel = %ChatLog
@onready var toggle: Button = %ChatToggle

func _ready() -> void:
	editor.text_submitted.connect(send_text)
	toggle.pressed.connect(func(): set_open(not visible))
	hide()

func set_open(open: bool) -> void:
	visible = open
	if open:
		unread = 0
		editor.grab_focus.call_deferred()
	else:
		editor.release_focus()
	update_toggle()

func send_text(value: String) -> void:
	var body := value.strip_edges()
	if body.is_empty(): return
	submitted.emit("T" + body.to_utf8_buffer().hex_encode() + "\n")
	editor.clear()

func receive(seat: int, body: String) -> void:
	history.append("P%d  ·  %s" % [seat, body])
	if history.size() > HISTORY_LIMIT: history.remove_at(0)
	log_view.text = "\n".join(history)
	if not visible: unread += 1
	update_toggle()

func update_toggle() -> void:
	toggle.text = "收起聊天  Esc" if visible else ("房间聊天  V" if unread == 0 else "房间聊天  V  (%d)" % unread)
