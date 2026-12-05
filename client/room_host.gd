extends RefCounted

const BUNDLED_SERVER := "res://native/room.bin"
var child := {}
var message := ""
var output := ""
var deadline := 0


func executable() -> String:
	if OS.get_name() == "Linux":
		return OS.get_executable_path().get_base_dir().path_join("room-linux")
	if not FileAccess.file_exists(BUNDLED_SERVER):
		return ProjectSettings.globalize_path("res://../build/room.exe") if OS.has_feature("editor") else ""
	var digest := FileAccess.get_sha256(BUNDLED_SERVER)
	var path := ProjectSettings.globalize_path("user://room-" + digest.left(16) + ".exe")
	if FileAccess.file_exists(path) and FileAccess.get_sha256(path) == digest:
		return path
	var temp := path + ".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_buffer(FileAccess.get_file_as_bytes(BUNDLED_SERVER))
	file.close()
	if FileAccess.get_sha256(temp) != digest:
		DirAccess.remove_absolute(temp)
		return ""
	var error := DirAccess.rename_absolute(temp, path)
	if error != OK:
		DirAccess.remove_absolute(temp)
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
			return ""
	return path


func start(port: int) -> bool:
	var path := executable()
	if path.is_empty() or not FileAccess.file_exists(path):
		message = "找不到房间服务端，请重新导出游戏。"
		return false
	child = OS.execute_with_pipe(path, ["--lan", "--hosted", "--port", str(port)], false)
	if child.is_empty():
		message = "服务端启动失败，请检查此程序的运行权限。"
		return false
	deadline = Time.get_ticks_msec() + 6000
	return true


# Only acknowledge our own child's listener, even if another room already uses the port.
func ready_state() -> int:
	if not OS.is_process_running(child.pid):
		message = "创建房间失败，端口可能已被占用。可选择加入房间，或更换端口。"
		return -1
	var pipe: FileAccess = child.stdio
	var count := mini(pipe.get_length(), 4096)
	if count > 0:
		output += pipe.get_buffer(count).get_string_from_ascii()
	if output.contains("Waiting for players on ") and output.contains("\n"):
		return 1
	if Time.get_ticks_msec() > deadline:
		message = "等待房间启动超时。"
		return -1
	return 0


func release(connected_once: bool) -> void:
	if not child.is_empty() and not connected_once and OS.is_process_running(child.pid):
		OS.kill(child.pid)
	child.clear()
