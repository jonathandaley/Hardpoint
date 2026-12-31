extends Node
# T843 probe (crash report 2026-12-31, 1.0.1: "Crashed just after finishing a LAN game."): a screen being changed is out
# of the tree a moment before it's freed, and still connected to Game's signals. A lobby update in that moment (a client
# pressing HANGAR on a LAN: the host answers at once) used `multiplayer`, null there: a SCRIPT ERROR on the debug engine,
# a silent segfault in a release. Every listener must sit it out. The suite fails a probe on any SCRIPT ERROR in its log.

func _ready() -> void:
	await get_tree().process_frame
	var lobby: Node = load("res://scenes/ui/Lobby.tscn").instantiate()
	get_tree().root.add_child(lobby)
	await get_tree().process_frame
	_leave(lobby, "Lobby")
	Game.loadout["team_size"] = 1
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	for i in 10:
		await get_tree().physics_frame
	Game.mp_client_in.connect(arena._on_client_in)  # a LAN host's arena has these two
	Game.mp_went_live.connect(arena._on_live, CONNECT_ONE_SHOT)
	Game.host_is_in.connect(arena._send_start_pick.bind(1, 1, 0), CONNECT_ONE_SHOT)
	_leave(arena, "Arena")
	print("[probe] left_screen_updates done")
	get_tree().quit(0)

func _leave(screen: Node, what: String) -> void:
	get_tree().root.remove_child(screen)
	print("[probe] %s left; updates arrive" % what)
	Game.lobby_updated.emit()
	Game.mp_peer_disconnected.emit(7)
	if what == "Arena":
		Game.mp_client_in.emit(7)
		Game.mp_went_live.emit()
		Game.host_is_in.emit()
		Game.match_ended_mp.emit(0, [])
	screen.free()
