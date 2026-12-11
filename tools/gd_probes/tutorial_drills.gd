extends Node
# T582 probe: every catalog weapon (which = "weapons") / every hangar mech (which = "mechs") has a TRY IT
# drill and it completes on its scripted run (T684: its last check passes; it runs on until Esc): the dummy is parked ahead, the player aims at it and fires
# (presses the ability first on a mech drill), and the drill's checks fire. The hangar's (i) box carries TRY IT.

const T := preload("res://scripts/Tutorial.gd")
const L := preload("res://scripts/Lobby.gd")

@export var which := "weapons"

func _fail(msg: String) -> void:
	push_error("[probe] tutorial_drills(%s) FAIL: %s" % [which, msg])
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _dir() -> Node:
	var d := get_tree().get_nodes_in_group("tutorial")
	return d[0] if not d.is_empty() and not d[0].is_queued_for_deletion() else null

func _run() -> void:
	get_tree().current_scene = null  # the probe stays under the root while drills change scenes
	var drills: Array = []
	if which == "weapons":
		for cat in L.WEAPON_CATALOG:
			if not T.DRILL_HOW.has(String(cat["name"]).get_slice(" ", 0)):
				_fail("no drill text for %s" % cat["name"])
				return
			drills.append(T.drill_weapon(cat))
	else:
		for path in L.ROSTER:
			drills.append(T.drill_mech(path))
		# the hangar's (i) box offers TRY IT for the mech and for a weapon
		get_tree().change_scene_to_file(T.HANGAR)
		for i in 5:
			await get_tree().process_frame
		var h := get_tree().current_scene
		Game.loadout["mech_def"] = load(T.PEG)
		h.call("_update_mech_panel")
		await get_tree().process_frame
		for b in [h.find_child("MechInfo", true, false), h.find_children("Info", "Button", true, false).filter(func(x): return x.has_meta("weapon_idx")).front()]:
			if b == null:
				_fail("hangar (i) button missing")
				return
			(b as Button).pressed.emit()
			if h.get("_info_box").find_child("TryIt", true, false) == null:
				_fail("no TRY IT in the (i) box of %s" % b.name)
				return
	var t0 := Time.get_ticks_msec()
	for d in drills:
		T.start_drill(d)
		var ok := false
		for f in 60 * 25:
			await get_tree().physics_frame
			var dir := _dir()
			if dir == null:
				_fail("%s ended itself" % d["title"])
				return
			if dir.get("_free_play"):  # T684: a drill runs on past its last step (was _done)
				ok = true
				break
			_act(dir, f)
		Input.action_release("move_forward")
		if not ok:
			var dir := _dir()
			_fail("%s step %d never completed" % [d["title"], int(dir.get("step")) + 1 if dir != null else -1])
			return
	print("[probe] tutorial_drills(%s) done: %d drills in %.0f s" % [which, drills.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit(0)

func _act(dir: Node, f: int) -> void:
	var cs := get_tree().current_scene
	if cs == null or cs.scene_file_path != T.ARENA:
		return
	var me: Node3D = cs.get("player_mech")
	if me == null or not is_instance_valid(me):
		return
	var check: String = dir.get("def")["steps"][int(dir.get("step"))]["check"]
	if check == "ability":
		if f % 30 == 1:
			me._activate_ability(me.get("_abilities")[0])
		return
	var foe: Node3D = null
	for m in get_tree().get_nodes_in_group("mechs"):
		if m.has_meta("dummy") and float(m.get("health")) > 0.0:
			foe = m
	if foe == null:
		return
	# aim like a player: turn the camera (yaw + pitch) onto the dummy's middle
	var cam := me.get("camera") as Camera3D
	var fwd := -cam.global_transform.basis.z
	var to := (foe.global_position + Vector3.UP * 1.0 - cam.global_position).normalized()
	(me.get("torso") as Node3D).rotate_y(angle_difference(atan2(-fwd.x, -fwd.z), atan2(-to.x, -to.z)))
	me.set("_camera_pitch", clampf(float(me.get("_camera_pitch")) + asin(to.y) - asin(fwd.y), -1.2, 0.4))
	var reach: float = float(me.get("_weapons")[0].get("range"))  # short guns (INFERNO, SHOTGUN): walk in
	if me.global_position.distance_to(foe.global_position) > reach * 0.7:
		Input.action_press("move_forward")
	else:
		Input.action_release("move_forward")
	var d := foe.global_position - me.global_position
	me.set("lob_range", Vector2(d.x, d.z).length())  # MORTAR: the wheel rolls the ring onto the target
	me.set("locked_target", foe)  # the lock a player's crosshair builds (the box on the target)
	me.set("lock_progress", 1.0)
	for i in (me.get("_weapons") as Array).size():
		var w: Node = me.get("_weapons")[i]
		if w is OrbitalStrike:  # the player clicks the target on the map (OrbitalTargeting)
			if w.ready_to_strike():
				w.request_strike(foe.global_position)
			continue
		if f % 180 == 179:  # let go now and then: a charged shot (PATIENCE) fires on release
			me.get("_weapons")[i].on_fire_release()
		else:
			me.fire_weapon(i, foe.global_position + Vector3.UP)
