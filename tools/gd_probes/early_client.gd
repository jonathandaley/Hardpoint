extends Node
# T848 probe (release_check, 2026-12-31: a client's READY UP did nothing, 1 of 18 LAN runs): a client that connected before
# the host's lobby screen was up left the host out of its own lobby -- no row, no place in the match. Both must be in it.

func _ready() -> void:
	await get_tree().process_frame
	Game.mp_lobby["peers"][7] = {"pilot_name": "Early", "elo": 1000, "level": 1, "squad": [], "ready": false}
	var lobby: Node = load("res://scenes/ui/Lobby.tscn").instantiate()
	get_tree().root.add_child(lobby)
	await get_tree().process_frame
	var peers: Dictionary = Game.mp_lobby["peers"]
	var ok: bool = peers.has(1) and peers.has(7) and String(peers[7]["pilot_name"]) == "Early" and not peers[1]["squad"].is_empty()
	print("[probe] early_client: lobby has %s -> %s" % [peers.keys(), "OK" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)
