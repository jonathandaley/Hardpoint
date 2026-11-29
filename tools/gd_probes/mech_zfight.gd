extends "res://tools/gd_probes/weapon_zfight.gd"
# T583 / T587 probe (HUMAN_FOUND 2026-11-28: Kanchenjunga's "top sniper gun ... fight is in the base of the gun,
# the part that doesn't tilt" / "Kanch hip to thigh joint also fights visually"): a mech's OWN parts -- its kit
# body (one merged mesh per material), the hardpoint mounts arm_display adds, the legs -- must not share a face
# plane facing the same way where they overlap (two meshes drawing one surface z-fight at any range).
# weapon_zfight only checks weapons against the body. Every mech, armed in every slot (the mounts show), rest pose.

func _ready() -> void:
	var bad: Array = []
	for f in DirAccess.get_files_at("res://resources/mechs"):
		if not f.ends_with(".tres") or f.begins_with("Debug"):
			continue
		var md: Resource = load("res://resources/mechs/" + f)
		var paths: Array = []
		for s in md.weapon_slots:
			for w in Lobby.WEAPON_CATALOG:
				if int(w["slot_size"]) == int(s.slot_size):
					paths.append(w["path"])
					break
		var m: Node3D = md.scene.instantiate()
		m.scale = Vector3.ONE * md.body_scale
		MechVisuals.apply(m, md.display_name)
		add_child(m)
		m.set_physics_process(false)
		m.remove_from_group("mechs")
		MechVisuals.arm_display(m, md, paths)
		var T := _tris(m, m, m.get_weapons() + [m.get_node_or_null("Torso/PhysicalShield")])
		var planes := {}
		for t in T:
			var k := _key(t[3], t[0])
			var kk := [k[0], roundi(k[1] / PLANE_EPS)]
			if not planes.has(kk):
				planes[kk] = []
			planes[kk].append(t)
		var pairs := {}
		for t in T:
			var k := _key(t[3], t[0])
			for dd in [-1, 0, 1]:
				for t2 in planes.get([k[0], roundi(k[1] / PLANE_EPS) + dd], []):
					if t2[4] <= t[4] or absf(k[1] - (t2[0] as Vector3).dot(k[2])) > PLANE_EPS:
						continue
					var a := _overlap(t, t2, k[2])
					if a > AREA_EPS:
						var key := "%s | %s" % [t[4], t2[4]]
						if not pairs.has(key):
							pairs[key] = [0.0, ((t[0] + t[1] + t[2]) / 3.0).snapped(Vector3.ONE * 0.01)]
						pairs[key][0] += a
		for key in pairs:
			bad.append("%s: %s share %.1f cm2 near %s" % [md.display_name, key, pairs[key][0] * 10000.0, pairs[key][1]])
		m.free()
	if not bad.is_empty():
		push_error("[probe] mech_zfight FAIL: %d part pairs z-fight:\n%s" % [bad.size(), "\n".join(bad)])
		get_tree().quit(1)
		return
	print("[probe] mech_zfight done (every mech's own parts clear)")
	get_tree().quit(0)
