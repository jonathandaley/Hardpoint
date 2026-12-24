extends Node
# T379 probe (HUMAN_FOUND 2026-11-09: "TAB sometimes starts spectating from a mech ... It's happened
# a couple of times"): after a death and a respawn into the next mech, TAB doesn't spectate. While spectating
# (T751, user 2026-12-14: "Before spawning, should not spectate a teammate who spawned first": only a player out of
# lives spectates, so the probe's second death is its last), TAB still cycles.

func _fail(msg: String) -> void:
	push_error("[probe] tab_spectate FAIL: " + msg)

func _tab() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_TAB
	ev.physical_keycode = KEY_TAB
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := ev.duplicate()
	up.pressed = false
	Input.parse_input_event(up)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			m.invincible = true
	var me: Node = arena.get("player_mech")
	me.invincible = false
	me.call("_apply_damage", 1e9)  # die with lives left: waiting to spawn, not spectating (T751)
	for i in 120:
		await get_tree().physics_frame
	var spec0 = arena.get("_spec_cam")
	if spec0 != null and is_instance_valid(spec0) and (spec0 as Camera3D).current:
		_fail("waiting to spawn, the camera follows a teammate (T751)")
	arena.get("hud").squad_slot_selected.emit(1)  # back in, in the next squad mech
	arena.get("hud").spawn_selected.emit(0)
	for i in 30:
		await get_tree().physics_frame
	var mine: Node = arena.get("player_mech")
	if mine == me or mine == null or mine.get("is_dead"):
		_fail("no respawn into the next mech (setup)")
		get_tree().quit(1)
		return
	var cam := get_viewport().get_camera_3d()
	_tab()
	for i in 3:
		await get_tree().process_frame
	if get_viewport().get_camera_3d() != cam:
		_fail("TAB in a mech switched the camera to spectating %s" % arena.get("_spectated_mech"))
	# the last life: out of lives -> spectate a teammate
	arena.get("_player").set("lives", 1)
	mine.invincible = false
	mine.call("_apply_damage", 1e9)
	for i in 120:
		var early = arena.get("hud").get("_spectate_label")
		if float(arena.get("_ride_left")) > 0.1 and early != null and early.visible:
			_fail("SPECTATING shown during our own death's ride")
			break
		await get_tree().physics_frame
	for i in 60:
		await get_tree().physics_frame
	var spec: Camera3D = arena.get("_spec_cam")
	if spec == null or not spec.current or arena.get("_spectated_mech") == mine:
		_fail("out of lives, not following a teammate (setup)")
	else:
		var first: Node = arena.get("_spectated_mech")
		var lbl: Label = arena.get("hud").get("_spectate_label")
		var callsign := String(Game.mp_active_match["roster"][int(first.get("roster_idx"))].get("name", ""))
		if not lbl.visible or callsign == "" or not lbl.text.ends_with(callsign):
			_fail("the spectating label reads '%s' (want the pilot, %s)" % [lbl.text, callsign])
		_tab()
		for i in 3:
			await get_tree().process_frame
		if arena.get("_spectated_mech") == first:
			_fail("TAB doesn't cycle while spectating")
		# T516 (user: "sometimes when you spectate and it dies you just stare at empty space where the
		# mech died. Tab doesn't change anything."): kill every teammate -- the camera stays on the last
		# body; a mate back in play (as a respawn) -> the camera moves to it by itself, no TAB; and with
		# the camera on a dead mate, TAB goes to the live one even when it's the only one
		var mates: Array = (arena.get("_team_mechs")[arena.get("_local_team")] as Array).filter(func(m): return m != me and m != mine)
		for m in mates:
			m.invincible = false
			m.call("_apply_damage", 1e9)
		for i in 30:
			await get_tree().physics_frame
		var back: Node = mates[0]
		back.set("is_dead", false)  # as a respawned mate: in play again
		back.visible = true
		for i in 3:
			await get_tree().process_frame
		if arena.get("_spectated_mech") != back:
			_fail("a teammate back in play -- the camera still watches %s (dead %s)" % [arena.get("_spectated_mech"), arena.get("_spectated_mech").get("is_dead") if is_instance_valid(arena.get("_spectated_mech")) else "gone"])
		arena.call("_switch_spectator", mates[1])  # onto a dead mate by hand
		_tab()
		for i in 3:
			await get_tree().process_frame
		if arena.get("_spectated_mech") != back:
			_fail("TAB on a dead mate with one live mate left: still on %s" % arena.get("_spectated_mech"))
	print("[probe] tab_spectate done")
	get_tree().quit(0)
