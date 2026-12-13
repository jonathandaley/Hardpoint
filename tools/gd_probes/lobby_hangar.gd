extends Node
# T731 probe (HUMAN_FOUND: "Going to hangar to pick new mechs should be possible without closing the LAN";
# user on the suggestion: "perfect"): the lobby's HANGAR opens the hangar with the session up -- the pilot's
# row reads [HANGAR], READY drops, START waits; the hangar's FIND MATCH reads BACK TO LOBBY and TITLE is gone;
# back in the lobby the row clears and the host's entry carries the squad changed there. A client's flag
# arrives by _rpc_set_hangar (the same server path, its sender's own entry); junk is refused.

func _fail(msg: String) -> void:
	push_error("[probe] lobby_hangar: " + msg)

func _scene(path: String) -> Node:
	for i in 30:
		await get_tree().process_frame
		var cs := get_tree().current_scene
		if cs != null and cs.scene_file_path == path:
			return cs
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var me := multiplayer.get_unique_id()  # the offline peer is its own server (the host's path)
	Game.mp_lobby = {"peers": {}, "bot_fill": true, "team_size": 1, "mode": "beacons", "map_path": "res://resources/maps/MathTemple.tres", "match_seed": 0}
	await get_tree().process_frame
	get_tree().current_scene = null  # the probe stays in the root while the scenes change round it
	get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")
	var lobby: Node = await _scene("res://scenes/ui/Lobby.tscn")
	if lobby == null:
		_fail("no lobby")
		get_tree().quit(0)
		return
	Game.mp_lobby["peers"][me] = lobby.call("_local_peer_meta")
	Game.mp_lobby["peers"][me]["ready"] = true
	Game.mp_lobby["peers"][77] = {"pilot_name": "Guest", "squad": [], "ready": true}
	Game.broadcast_lobby()
	await get_tree().process_frame
	var start := lobby.get("_start_button") as Button
	if start.disabled:
		_fail("START disabled before anyone left for the hangar")
	var hb := lobby.find_child("HangarButton", true, false) as Button
	if hb == null:
		_fail("no HANGAR button in the lobby")
		get_tree().quit(0)
		return
	# a client's flag: its own entry only, a bool only
	Game._apply_hangar(77, true)
	if not Game.mp_lobby["peers"][77].get("hangar", false) or Game.mp_lobby["peers"][77]["ready"]:
		_fail("a client in the hangar: %s" % Game.mp_lobby["peers"][77])
	await get_tree().process_frame
	if not start.disabled:
		_fail("START open while a client is in the hangar")
	var row_txt := ""
	for l in lobby.find_children("*", "Label", true, false):
		row_txt += (l as Label).text + " "
	if not "[HANGAR]" in row_txt:
		_fail("no [HANGAR] in the peer list")
	Game._apply_hangar(77, "yes")
	Game._apply_hangar(99, true)
	if Game.mp_lobby["peers"].has(99) or not Game.mp_lobby["peers"][77].get("hangar", false):
		_fail("junk hangar calls changed the lobby")
	Game._apply_hangar(77, false)
	Game.mp_lobby["peers"][77]["ready"] = true
	# the host's own trip
	hb.pressed.emit()
	var hangar: Node = await _scene("res://scenes/ui/Hangar.tscn")
	if hangar == null:
		_fail("HANGAR didn't open the hangar")
		get_tree().quit(0)
		return
	if not Game.lobby_hangar or not Game.mp_lobby["peers"][me].get("hangar", false) or Game.mp_lobby["peers"][me]["ready"]:
		_fail("in the hangar: lobby_hangar %s, entry %s" % [Game.lobby_hangar, Game.mp_lobby["peers"][me]])
	var mm := hangar.get_node("MatchmakingButton") as Button
	if mm.text != "BACK TO LOBBY" or (hangar.get_node("TitleButton") as Control).visible:
		_fail("hangar from the lobby: button '%s', TITLE visible %s" % [mm.text, (hangar.get_node("TitleButton") as Control).visible])
	var sq: Array = (Game.loadout["squad"] as Array).duplicate()
	var other := "res://resources/mechs/Everest.tres" if sq[0] != "res://resources/mechs/Everest.tres" else "res://resources/mechs/Pegasus.tres"
	sq[0] = other
	Game.loadout["squad"] = sq  # what the hangar's mech picker sets
	mm.pressed.emit()
	lobby = await _scene("res://scenes/ui/Lobby.tscn")
	if lobby == null:
		_fail("BACK TO LOBBY didn't return to the lobby")
		get_tree().quit(0)
		return
	await get_tree().process_frame
	var e: Dictionary = Game.mp_lobby["peers"].get(me, {})
	if Game.lobby_hangar or e.get("hangar", false):
		_fail("back in the lobby, still flagged: %s" % e)
	if (e.get("squad", []) as Array).is_empty() or e["squad"][0].get("mech") != other:
		_fail("the host's entry didn't take the new squad: %s" % str(e.get("squad", [])).left(120))
	print("[probe] lobby_hangar done")
	get_tree().quit(0)
