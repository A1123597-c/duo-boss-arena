extends Node

enum Mode { SOLO, HOST, JOIN }

var mode := Mode.JOIN
var address := "127.0.0.1"
var port := 19740
var role := ""


func read_direct_join() -> bool:
	var requested := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--host="):
			address = arg.trim_prefix("--host=")
			requested = true
		elif arg.begins_with("--port="):
			port = arg.trim_prefix("--port=").to_int()
			requested = true
	if requested:
		mode = Mode.JOIN
		role = ""
	return requested
