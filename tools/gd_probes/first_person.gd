extends "res://tools/gd_probes/gun_in_wall.gd"
# Playtest 2026-12-30, first person:
#  T823 "the whole gun including the stock is in the frame and it's floating": on every mech, with short and long guns,
#       each side gun's back end is past the edge of a 16:9 picture and its muzzle in it; a wide mech's eye stays
#       EYE_BACK behind its guns.
#  T821 "makes the footsteps way louder ... somewhat louder might be fine": our own step, at the listener, is 0..4 dB over
#       the view from behind; another mech's isn't touched.
#  T820 INFERNO "blocks a significant part of the view": the pilot's own eye sees it thin, everyone else whole.
#  T822 "Eject pod in first-person looks silly": the ride starts well behind the canister, not inside it.

func _db(d: float) -> float:  # SoundManager's players: unit 10 m, never over +3 dB
	return 20.0 * log(10.0 / d) / log(10.0)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["squad"] = ["res://resources/mechs/Denali.tres"]
	arena = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await _t(3)
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	await _t(60)
	var me: Node3D = arena.get("player_mech")
	var cam := me.get("camera") as Camera3D
	var edge := tan(deg_to_rad(cam.fov) * 0.5) * 16.0 / 9.0
	var Roster = load("res://scripts/Lobby.gd").ROSTER
	var k := 0
	for path: String in Roster:
		var who := path.get_file().get_basename()
		var md: Resource = load(path)
		k += 1
		var m: Node3D = arena.call("_spawn_one_mech", md, 0, 9, 20 + k, [], "FP%d" % k, 0)
		_idle(m)
		m.global_position = Vector3(0, DECK_Y, 0)
		for g in ["Shotgun", "Rifle", "Sniper", "Flamer"]:
			var slots: Array = []
			var mean := 0.0
			for s in md.weapon_slots:
				var d := SlotDef.new()
				d.slot_size = s.slot_size
				d.position = s.position
				d.weapon_scene = load("res://scenes/weapons/%s%s.tscn" % [g, "Heavy" if s.slot_size == 1 else "Light"])
				slots.append(d)
				mean += s.position.z / md.weapon_slots.size()
			m.call("configure_weapons", slots)
			await _t(1)
			var eye: Vector3 = m.call("_eye_local")
			var torso := m.get("torso") as Node3D
			var at_edge := false
			for hp in torso.get_children():
				if not String(hp.name).begins_with("Hardpoint") or absf(hp.position.x) <= 0.5:
					continue
				var gun := AABB()
				for mi in hp.find_children("*", "MeshInstance3D", true, false):
					if mi.mesh != null and mi.visible:
						var b: AABB = torso.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
						gun = b if gun.size == Vector3.ZERO else gun.merge(b)
				var inner := gun.position.x if hp.position.x > 0.0 else -gun.end.x
				var back := eye.z - gun.end.z
				if back > 0.0 and inner / back < edge:
					bad.append("%s's %s: its back end is in the picture (%.2f of the way out)" % [who, g, inner / back / edge])
				if inner / (eye.z - gun.position.z) > edge * 0.95:
					bad.append("%s's %s: its muzzle is out of the picture" % [who, g])
				at_edge = true
			if at_edge and who in ["Denali", "Vesuvius", "Everest", "Kanchenjunga"] and g == "Shotgun" and absf(eye.z - mean - 1.0) > 0.01:
				bad.append("%s's eye moved to %.2f m behind its guns (it was good at 1 m)" % [who, eye.z - mean])
		m.queue_free()
		await _t(1)
	# ---- our own steps: from behind, then from the eye
	var level := {}
	for view in [0.0, 2.0]:
		Game.shoulder = view
		await _t(60)
		var d := cam.global_position.distance_to(me.global_position)
		level[view] = minf(_db(d) - 5.0 + float(me.call("_own_step_db", d)), 3.0)
	var up: float = level[2.0] - level[0.0]
	if up < 0.0 or up > 4.0:
		bad.append("our own step is %.1f dB louder in first person" % up)
	if not me.call("first_person"):
		bad.append("setup: not in first person")
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	if absf(float(foe.call("_own_step_db", 2.0))) > 0.0:
		bad.append("another mech's step is changed")
	# ---- the flame, ours and another's
	for m in [me, foe]:
		var w := _arm(m, "FlamerHeavy", Vector3(1.0, 1.4, -0.7))
		await _t(2)
		w.call("_show_flame")
		var mat := w.get("_flame_mat") as StandardMaterial3D
		var thin: bool = mat.albedo_color.a < 0.3 and mat.distance_fade_max_distance > 3.0
		if thin != (m == me):
			bad.append("%s flame is %s" % ["our own" if m == me else "another mech's", "thin" if thin else "whole"])
	# ---- the canister
	me.set("invincible", false)
	me.call("_apply_damage", 1e9)
	await get_tree().process_frame
	await get_tree().process_frame
	var ride := arena.get("_ride_cam") as Camera3D
	var pod := me.get("ejected_pod") as Node3D
	if ride == null or pod == null:
		bad.append("setup: no ride")
	elif ride.global_position.distance_to(pod.global_position) < 2.5:
		bad.append("the ride starts %.1f m from the canister" % ride.global_position.distance_to(pod.global_position))
	if not bad.is_empty():
		push_error("[probe] first_person FAIL: " + "; ".join(bad.slice(0, 12)))
	print("[probe] first_person done (own step %+.1f dB in first person)" % up)
	get_tree().quit(1 if not bad.is_empty() else 0)
