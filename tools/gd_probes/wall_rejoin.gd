extends Node
# T669 probe (review of T663, 2026-12-09: a late joiner / rejoiner never got a WALL already standing -- for up to
# 8 s its prediction walked through a wall the server had, and its shots looked to pass through): on a deck, Eiger E
# raises its wall and 2 s pass; Arena.late_state must carry it ([position, yaw, height, ~6 s left]); a mech rebuilt
# from that entry the way a joiner does (Arena._late_mech) must stand the same wall (node Wall_<name>, group walls,
# the arena its parent, same place / yaw / height, the time left); its own timer and the death drop it; the resync's
# empty entry drops it; a malformed entry builds nothing. T674 (2 charges, both stand): E raises two, the late state
# carries both (oldest first), the rebuilt mech stands both; the same state again at the resync keeps the walls it
# has (no second rise), only taking the server's time left.

const DECK_Y := 400.0

class Drive extends InputSource:
	func get_move_direction() -> Vector2:
		return Vector2.ZERO

func _fail(msg: String) -> void:
	push_error("[probe] wall_rejoin FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _frames(s: float) -> void:
	for k in int(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame

func _ready() -> void:
	Game.fixed_bots = "Eiger"
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var e: Node3D = arena.get("_team_mechs")[1][0]
	var far := 0
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			var d := Drive.new()
			add_child(d)
			m.call("set_input_source", d)  # nobody else raises a wall
			m.set("invincible", true)
			if m != e:
				m.global_position = Vector3(-150.0 + 40.0 * far, DECK_Y + 0.5, 150.0)
				far += 1
	e.global_position = Vector3(0, DECK_Y + 0.5, 0)
	for k in 3:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	e.call("_raise_wall", 8.0)  # T674: the second charge, 6 m out (not inside the first)
	await get_tree().physics_frame
	var ew: Array = e.get("walls")
	if ew.size() != 2 or not is_instance_valid(ew[0]) or not is_instance_valid(ew[1]):
		_fail("E raised %d walls on the open deck (setup: want 2)" % ew.size())
		return
	var w0: Node3D = ew[0]
	await _frames(2.0)
	for k in ["map_path", "match_seed"]:
		if not Game.mp_active_match.has(k):
			Game.mp_active_match[k] = "" if k == "map_path" else 0
	var st: Dictionary = arena.call("late_state", "")
	var entry: Dictionary = {}
	for x in st["mechs"]:
		if String(x.get("name", "")) == String(e.name):
			entry = x
	var wsl = entry.get("wall")
	if not wsl is Array or (wsl as Array).size() != 2 or not wsl[0] is Array or (wsl[0] as Array).size() != 4:
		_fail("late_state's entry for %s doesn't carry its two standing walls (wall = %s)" % [e.name, str(wsl)])
		return
	var ws: Array = wsl[0]
	if (ws[0] as Vector3).distance_to(w0.global_position) > 0.001 or absf(float(ws[3]) - 6.0) > 0.25 \
			or (wsl[1][0] as Vector3).distance_to((ew[1] as Node3D).global_position) > 0.001:
		_fail("late_state's walls are off: %s (walls at %s, %s, want ~6 s left)" % [str(wsl), str(w0.global_position), str((ew[1] as Node3D).global_position)])
		return
	# a joiner's copy, rebuilt from the entry (Arena._late_mech), out of E's way
	var copy := entry.duplicate(true)
	copy["name"] = "ProbeRejoin"
	copy["pos"] = Vector3(100, DECK_Y + 0.5, -100)
	arena.call("_late_mech", copy, 1, 0)
	arena.call("_refresh_team_bars", 1)  # as the resync does after _late_mech (the HUD's bars follow the team lists)
	var c: Node3D = arena.get_node_or_null("ProbeRejoin")
	var cw: Array = c.get("walls") if c != null else []
	var bad: Array = []
	if cw.size() != 2 or not is_instance_valid(cw[0]) or not is_instance_valid(cw[1]):
		_fail("the mech rebuilt from the late state has %d walls (want 2)" % cw.size())
		return
	var wb := cw[0] as Node3D
	if not String(wb.name).begins_with("Wall_ProbeRejoin") or not wb.is_in_group("walls") or wb.get_parent() != arena:
		bad.append("rebuilt wall %s (group walls %s, parent %s) -- not as _rpc_wall builds it" % [wb.name, wb.is_in_group("walls"), wb.get_parent()])
	for i in 2:
		var sv: Node3D = ew[i]
		var cv: Node3D = cw[i]
		if cv.global_position.distance_to(sv.global_position) > 0.001 or absf(angle_difference(cv.global_rotation.y, sv.global_rotation.y)) > 0.001:
			bad.append("rebuilt wall %d at %s yaw %.3f, the server's at %s yaw %.3f" % [i, cv.global_position, cv.global_rotation.y, sv.global_position, sv.global_rotation.y])
		var h0: float = (sv.get_child(0).get("shape") as BoxShape3D).size.y
		var h1: float = (cv.get_child(0).get("shape") as BoxShape3D).size.y
		if absf(h0 - h1) > 0.001:
			bad.append("rebuilt wall %d %.2f m tall, the server's %.2f" % [i, h1, h0])
		if absf(float(cv.get("life")) - float(sv.get("life"))) > 0.1:
			bad.append("rebuilt wall %d has %.2f s of life, the server's %.2f" % [i, float(cv.get("life")), float(sv.get("life"))])
	# the same state again (the resync after the hello): the same walls stay, taking the time left -- no second rise
	(cw[0] as Node3D).set("life", 1.0)
	c.call("apply_wall_state", wsl)
	var cw2: Array = c.get("walls")
	if cw2.size() != 2 or cw2[0] != cw[0] or cw2[1] != cw[1] or absf(float((cw[0] as Node3D).get("life")) - float(ws[3])) > 0.01:
		bad.append("the same state at the resync rebuilt the walls or kept their own time (life %.2f, want %.2f)" % [float((cw[0] as Node3D).get("life")), float(ws[3])])
	# the wall's own timer drops it
	for w in cw:
		(w as Node3D).set("life", 0.05)
	await _frames(0.2)
	if not (c.get("walls") as Array).filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion()).is_empty():
		bad.append("the rebuilt walls outlived their timers")
	# the resync's empty entry (dropped inside the gap) ...
	c.call("apply_wall_state", wsl)
	c.call("apply_wall_state", [])
	await get_tree().physics_frame
	if not (c.get("walls") as Array).is_empty():
		bad.append("a resync entry with no walls left one standing")
	# ... and the death
	c.call("apply_wall_state", wsl)
	c.call("_sync_death")
	await get_tree().physics_frame
	if not (c.get("walls") as Array).is_empty():
		bad.append("the death left the rebuilt walls standing")
	# malformed entries (V41) build nothing and don't crash
	e.call("_drop_walls")
	e.call("apply_wall_state", ["junk", null])
	e.call("apply_wall_state", [["junk", null], [Vector3(INF, 0, 0), 0.0, 3.0, 5.0], "x"])
	e.call("apply_wall_state", "junk")
	if not (e.get("walls") as Array).is_empty():
		bad.append("a malformed entry left a wall")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] wall_rejoin done (%.2f s left in the late state)" % float(ws[3]))
	_quit(0)
