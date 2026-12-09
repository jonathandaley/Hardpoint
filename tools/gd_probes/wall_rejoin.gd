extends Node
# T669 probe (review of T663, 2026-12-09: a late joiner / rejoiner never got a WALL already standing -- for up to
# 8 s its prediction walked through a wall the server had, and its shots looked to pass through): on a deck, Eiger E
# raises its wall and 2 s pass; Arena.late_state must carry it ([position, yaw, height, ~6 s left]); a mech rebuilt
# from that entry the way a joiner does (Arena._late_mech) must stand the same wall (node Wall_<name>, group walls,
# the arena its parent, same place / yaw / height, the time left); the ability-deactivated RPC and the death drop it;
# the resync's empty entry drops it; a malformed entry builds nothing.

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
	var w0: Node3D = e.get("wall")
	if not is_instance_valid(w0):
		_fail("E raised no wall on the open deck (setup)")
		return
	await _frames(2.0)
	for k in ["map_path", "match_seed"]:
		if not Game.mp_active_match.has(k):
			Game.mp_active_match[k] = "" if k == "map_path" else 0
	var st: Dictionary = arena.call("late_state", "")
	var entry: Dictionary = {}
	for x in st["mechs"]:
		if String(x.get("name", "")) == String(e.name):
			entry = x
	var ws = entry.get("wall")
	if not ws is Array or (ws as Array).size() != 4:
		_fail("late_state's entry for %s carries no standing wall (wall = %s)" % [e.name, str(ws)])
		return
	if (ws[0] as Vector3).distance_to(w0.global_position) > 0.001 or absf(float(ws[3]) - 6.0) > 0.25:
		_fail("late_state's wall is off: %s (wall at %s, want ~6 s left)" % [str(ws), str(w0.global_position)])
		return
	# a joiner's copy, rebuilt from the entry (Arena._late_mech), out of E's way
	var copy := entry.duplicate(true)
	copy["name"] = "ProbeRejoin"
	copy["pos"] = Vector3(100, DECK_Y + 0.5, -100)
	arena.call("_late_mech", copy, 1, 0)
	arena.call("_refresh_team_bars", 1)  # as the resync does after _late_mech (the HUD's bars follow the team lists)
	var c: Node3D = arena.get_node_or_null("ProbeRejoin")
	var w1 = c.get("wall") if c != null else null
	var bad: Array = []
	if not w1 is Node3D or not is_instance_valid(w1):
		_fail("the mech rebuilt from the late state has no wall")
		return
	var wb := w1 as Node3D
	if wb.name != "Wall_ProbeRejoin" or not wb.is_in_group("walls") or wb.get_parent() != arena:
		bad.append("rebuilt wall %s (group walls %s, parent %s) -- not as _rpc_wall builds it" % [wb.name, wb.is_in_group("walls"), wb.get_parent()])
	if wb.global_position.distance_to(w0.global_position) > 0.001 or absf(angle_difference(wb.global_rotation.y, w0.global_rotation.y)) > 0.001:
		bad.append("rebuilt wall at %s yaw %.3f, the server's at %s yaw %.3f" % [wb.global_position, wb.global_rotation.y, w0.global_position, w0.global_rotation.y])
	var h0: float = (w0.get_child(0).get("shape") as BoxShape3D).size.y
	var h1: float = (wb.get_child(0).get("shape") as BoxShape3D).size.y
	if absf(h0 - h1) > 0.001:
		bad.append("rebuilt wall %.2f m tall, the server's %.2f" % [h1, h0])
	if absf(float(wb.get("life")) - float(w0.get("life"))) > 0.1:
		bad.append("rebuilt wall has %.2f s of life, the server's %.2f" % [float(wb.get("life")), float(w0.get("life"))])
	# the same paths drop it: the ability-deactivated RPC ...
	var slot := -1
	var abl: Array = c.get("_abilities")
	for i in abl.size():
		if abl[i].effect_key == "wall":
			slot = i
	c.call("_rpc_ability_deactivated", slot)
	await get_tree().physics_frame
	if is_instance_valid(c.get("wall")) or is_instance_valid(wb) and wb.is_inside_tree():
		bad.append("the ability-deactivated RPC left the rebuilt wall standing")
	# ... the resync's empty entry (dropped inside the gap) ...
	c.call("apply_wall_state", ws)
	c.call("apply_wall_state", [])
	await get_tree().physics_frame
	if is_instance_valid(c.get("wall")):
		bad.append("a resync entry with no wall left one standing")
	# ... and the death
	c.call("apply_wall_state", ws)
	c.call("_sync_death")
	await get_tree().physics_frame
	if is_instance_valid(c.get("wall")):
		bad.append("the death left the rebuilt wall standing")
	# a malformed entry (V41) builds nothing and doesn't crash
	e.call("apply_wall_state", ["junk", null])
	if is_instance_valid(e.get("wall")):
		bad.append("a malformed entry left a wall")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] wall_rejoin done (%.2f s left in the late state)" % float(ws[3]))
	_quit(0)
