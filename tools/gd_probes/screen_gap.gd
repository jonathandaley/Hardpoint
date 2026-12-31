extends Node
# T849 probe (release_check, 2026-12-31: a LAN client died in Arena._rpc_reveal_first): get_tree().change_scene_to_file
# takes the old screen out of the tree at once, but frees it only in the next process step -- after the network was read.
# Packets for it in between ran on a screen out of the tree (`multiplayer` null: a silent segfault in a release; T843 was
# one of these). Game.change_scene leaves no such gap: right after each network read, no screen may be out but not freed.

var walker := false
var screen: Node = null
var gaps: Array = []
var step := ""

func _ready() -> void:
	if not walker:
		var n := Node.new()
		n.set_script(get_script())
		n.set("walker", true)
		get_tree().root.add_child.call_deferred(n)
		return
	get_tree().process_frame.connect(func() -> void:  # emitted right after the network read
		if is_instance_valid(screen) and not screen.is_inside_tree() and not step in gaps:
			gaps.append(step))
	Game.change_scene("res://scenes/ui/Lobby.tscn")
	var ok := await _in("Lobby")
	await _go("the lobby's HANGAR", func(): screen.get_node("HangarButton").pressed.emit())
	ok = await _in("Hangar") and ok
	await _go("the hangar's BACK TO LOBBY", func(): screen.call("_on_back_to_lobby"))
	ok = await _in("Lobby") and ok
	await _go("the host leaving its arena", Game._server_leave_arena)
	ok = await _in("Lobby") and ok
	ok = ok and gaps.is_empty()
	print("[probe] screen_gap: old screen still there at a network read after %s -> %s" % [gaps, "OK" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)

func _go(what: String, how: Callable) -> void:
	step = what
	screen = get_tree().current_scene
	await get_tree().create_timer(0.1).timeout  # from a timer, like a button: outside the process step's safe part
	how.call()
	var t := Time.get_ticks_msec()
	while is_instance_valid(screen) and Time.get_ticks_msec() - t < 5000:
		await get_tree().process_frame

func _in(what: String) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < 10000:
		var c := get_tree().current_scene
		if is_instance_valid(c) and c.name == what:
			return true
		await get_tree().process_frame
	print("[probe] screen_gap: never got to %s" % what)
	return false
