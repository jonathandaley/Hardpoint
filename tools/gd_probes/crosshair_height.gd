extends Node
# T761 probe (user 2026-12-15: "Crosshair is too low, right on or inside the top of the mech."), made the suite's
# end-to-end crosshair check by T775 (user 2026-12-16: "Make sure there's a suite test for crosshair, as this is not
# the first time and it's unplayable when wrong."). crosshair_clear checks every mech's camera built straight in a
# scene; this one goes the way a player does -- a real match with drop pods, the start pick held open a while, the
# start drop, a death and a respawn drop -- with a giant (Kanchenjunga, the T761 report) and a Vesuvius (T237's
# shoulder). After each landing, in the arena itself:
#  - the centered view's pivot (Mech._center_pivot_y, cached once) is where a fresh measure of the shown mech puts
#    it (T761: measured while hidden in the pod it cached ~3.3 m low);
#  - the crosshair ray (the player camera's screen center, straight ahead) misses every triangle of the player's
#    own mech, centered and on both shoulders, level and looking down.

const SQUAD := ["res://resources/mechs/Kanchenjunga.tres", "res://resources/mechs/Vesuvius.tres"]

const DropPod := preload("res://scripts/DropPod.gd")

func _fail(msg: String) -> void:
	push_error("[probe] crosshair_height FAIL: " + msg)
	get_tree().quit(1)

func _pivot_gap(me: Node) -> float:  # cached pivot minus a fresh measure (negative: too low)
	var cached: float = me.call("_center_pivot_y")
	var keep: float = me.get("_center_y")
	me.set("_center_y", -1.0)
	var fresh: float = me.call("_center_pivot_y")
	me.set("_center_y", keep)
	return cached - fresh

func _hits_self(m: Node3D, from: Vector3, dir: Vector3) -> String:
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var n := mi as MeshInstance3D
		if n.mesh == null or not n.is_visible_in_tree():
			continue
		var xf := n.global_transform
		var faces := n.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			if Geometry3D.ray_intersects_triangle(from, dir, xf * faces[i], xf * faces[i + 1], xf * faces[i + 2]) != null:
				return "%s/%s" % [n.get_parent().name, n.name]
	return ""

## The landed mech's crosshair, every shoulder and pitch; "" = clear.
func _check(me: Node3D, tag: String) -> String:
	var gap := _pivot_gap(me)
	if gap < -0.1:
		return "%s: the camera pivot is %.2f m below the mech's top clearance (measured while it was hidden)" % [tag, -gap]
	await get_tree().create_timer(DropPod.HANDOVER_S + 0.15).timeout  # T787: the pod's camera glides into the mech's first
	var cam := get_viewport().get_camera_3d()
	if cam == null or not me.is_ancestor_of(cam):
		return "%s: the view isn't the player mech's camera after landing" % tag
	for side in [0.0, 1.0, -1.0]:
		Game.shoulder = side
		await get_tree().create_timer(0.7).timeout  # the eased swap settles in 0.6 s
		for pitch in [0.0, -0.6]:
			me.set("_camera_pitch", pitch)
			await get_tree().process_frame
			await get_tree().process_frame
			var vp := get_viewport().get_visible_rect().size
			var from := cam.project_ray_origin(vp * 0.5)
			var hit := _hits_self(me, from, cam.project_ray_normal(vp * 0.5))
			if hit != "":
				return "%s (side %+.0f, pitch %.1f): the crosshair sits on its own %s" % [tag, side, pitch, hit]
	Game.shoulder = 0.0
	return ""

func _name(m: Node) -> String:
	var sp = m.get_meta("spawn", [])  # [mech_def path, weapon paths] (T206)
	return String(sp[0]).get_file().get_basename() if sp is Array and not sp.is_empty() else String(m.name)

func _landed(arena: Node, not_this: Node) -> Node3D:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000:
		await get_tree().process_frame
		var me = arena.get("player_mech")
		if is_instance_valid(me) and me != not_this and not me.get_meta("staged", false) and not me.get("is_dead"):
			for i in 30:
				await get_tree().process_frame
			return me
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.shoulder = 0.0  # the centered view (T252's default)
	Game.loadout["team_size"] = 1
	Game.loadout["sp_bots"] = [0, 1]
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) != 0:
			e["squad"] = SQUAD.map(func(p: String) -> Dictionary:
				return {"mech": p, "weapons": Array(load(p).weapon_slots).map(func(w): return w.weapon_scene.resource_path)})
	Game.force_drops = true
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	Game.force_drops = false
	if not arena.get("_start_pick_open"):
		_fail("setup: no start pick")
		return
	for i in 40:  # the pick open a while: the staged mech's camera runs
		await get_tree().process_frame
	var hud: Node = arena.get("hud")
	hud.squad_slot_selected.emit(0)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	var me: Node3D = await _landed(arena, null)
	if me == null:
		_fail("the first mech never landed")
		return
	var bad: String = await _check(me, "start drop (%s)" % _name(me))
	if bad != "":
		_fail(bad)
		return
	var first_name := _name(me)
	me.call("_apply_damage", float(me.get("health")) + 1.0, null, true)  # dead: the next pick, a respawn drop
	for i in 90:
		await get_tree().process_frame
	hud.squad_slot_selected.emit(1)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	var me2: Node3D = await _landed(arena, me)
	if me2 == null:
		_fail("the second mech never landed after the respawn pick")
		return
	bad = await _check(me2, "respawn drop (%s)" % _name(me2))
	if bad != "":
		_fail(bad)
		return
	print("[probe] crosshair_height done (%s start drop, %s respawn drop: pivots right, crosshair clear)" % [first_name, _name(me2)])
	get_tree().quit(0)
