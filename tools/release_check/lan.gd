extends Node
# T846: the main scene of the copy tools/release_check.py exports. A host and a client (ROLE, PORT, MATCHES) play short
# LAN matches; both go lobby -> HANGAR -> lobby before each one. Prints "[Walk] done N"; the runner judges the rest.
const MAPS := ["MathTemple", "Factory", "Quarry", "Giza", "City", "Swamp"]
const HELD := ["fire_primary", "move_forward", "ability_1"]

var walker := false
var role := OS.get_environment("ROLE")
var port := int(OS.get_environment("PORT"))
var matches := int(OS.get_environment("MATCHES"))

func _ready() -> void:
	if not walker:  # we're the scene: changing scenes would free us -- run from a node under root
		var n := Node.new()
		n.set_script(get_script())
		n.set("walker", true)
		n.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().root.add_child.call_deferred(n)
		return
	var n: int
	if role == "host":
		n = await _host()
	else:
		n = await _client()
	print("[Walk] done %d" % n)
	get_tree().quit(0 if n == matches else 3)

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _scene() -> String:
	var c := get_tree().current_scene
	return String(c.name) if is_instance_valid(c) else ""

func _until(what: String, f: Callable, s: float) -> bool:
	var t := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t > s * 1000.0:
			print("[Walk] FAIL: waited %d s for %s, in %s, lobby %s" % [s, what, _scene(),
				Game.mp_lobby["peers"].keys().map(func(p): return [p, Game.mp_lobby["peers"][p].get("ready")])])
			return false
		await get_tree().process_frame
	return true

## The lobby's HANGAR button and back, a few mechs tried on.
func _hangar(k: int) -> bool:
	Game.set_lobby_hangar(true)
	get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn")
	if not await _until("the hangar", func(): return _scene() == "Hangar", 20.0):
		return false
	await _wait(0.4)
	var h := get_tree().current_scene
	for i in 3:
		h.call("_on_slot_btn_pressed", i)
		await _wait(0.1)
		h.call("_on_roster_selected", (k + i) % 12)
		await _wait(0.1)
	if h.find_children("*", "", true, false).filter(func(c): return c is StatBar).is_empty():  # T844
		print("[Walk] FAIL: the hangar shows no SPEED / HEALTH bars")
	h.call("_on_back_to_lobby")
	return await _until("the lobby after the hangar", func(): return _scene() == "Lobby", 20.0)

func _peer_ready() -> bool:
	var p: Dictionary = Game.mp_lobby["peers"]
	return p.size() >= 2 and p.values().any(func(e): return e.get("ready", false))

func _host() -> int:
	Game.host(port)
	get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")
	for m in matches:
		if not await _until("the lobby", func(): return _scene() == "Lobby", 40.0):
			return m
		if not await _hangar(m + 5):
			return m
		if not await _until("the client to be ready", _peer_ready, 60.0):
			return m
		Game.mp_lobby["team_size"] = 3
		Game.mp_lobby["map_path"] = "res://resources/maps/%s.tres" % MAPS[m % MAPS.size()]
		Game.mp_lobby["mode"] = ["beacons", "deathmatch"][m % 2]
		Game.broadcast_lobby()
		await _wait(0.2)
		get_tree().current_scene.call("_on_start_pressed")
		if not await _until("the arena", func(): return _scene() == "Arena", 30.0):
			return m
		if not await _until("the match to go live", func(): return Game.mp_live, 30.0):
			return m
		await _wait(8.0)
		get_tree().current_scene.get("match_node").force_end(m % 2)
		await _wait(1.0)
		Game._confirm_ready_for_next_local()
	await _until("the client to leave", func(): return multiplayer.get_peers().is_empty(), 60.0)
	return matches

func _client() -> int:
	await _wait(2.0)
	Game.join("127.0.0.1", port)
	await _wait(1.5)
	if _scene() != "Lobby":
		get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")
	var over := [0]
	Game.match_ended_mp.connect(func(_w, _s): over[0] += 1)
	for m in matches:
		if not await _until("the lobby", func(): return _scene() == "Lobby", 40.0):
			return m
		await _wait(0.4)
		if not await _hangar(m):
			return m
		await _wait(0.4)
		get_tree().current_scene.call("_on_ready_btn_pressed")
		if not await _until("the arena", func(): return _scene() == "Arena", 60.0):
			return m
		var arena := get_tree().current_scene
		var t := Time.get_ticks_msec()
		while over[0] <= m and Time.get_ticks_msec() - t < 60000:
			var hud = arena.get("hud") if is_instance_valid(arena) else null
			if is_instance_valid(hud) and is_instance_valid(hud.get("_squad_picker")):
				hud.squad_slot_selected.emit(0)
				hud.spawn_selected.emit(0)
			for act in HELD:
				if randf() < 0.7:
					Input.action_press(act)
				else:
					Input.action_release(act)
			await _wait(0.15)
		for act in HELD:
			Input.action_release(act)
		if over[0] <= m:
			print("[Walk] FAIL: match %d never ended" % (m + 1))
			return m
		await _wait(randf() * 1.5)
		print("[Walk] match %d over" % (m + 1))
		var back: Node = arena.find_child("BackToLobbyBtn", true, false) if is_instance_valid(arena) else null
		if back != null:
			back.pressed.emit()
	await _until("the lobby", func(): return _scene() == "Lobby", 40.0)
	return matches
