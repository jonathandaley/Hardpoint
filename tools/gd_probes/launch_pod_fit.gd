extends Node
# HUMAN_FOUND 2026-12-23 ("Mech parts show through the folding drop pod in the hangar if they're big mechs."): every
# mech, with its own guns and with the longest ones, stays inside the launch bay's pod while its four walls fold up
# (nothing past a wall's outside), standing full size until they reach it, and is hidden once they are shut.

const LaunchBay := preload("res://scripts/LaunchBay.gd")
const Lobby := preload("res://scripts/Lobby.gd")
const STEP_S := 0.03

func _ready() -> void:
	var bad: Array = []
	var worst := 0.0
	for path: String in Lobby.ROSTER:
		var snipers: Array = load(path).weapon_slots.map(func(s: Resource) -> String:
			return "res://scenes/weapons/Sniper%s.tscn" % ("Heavy" if int(s.get("slot_size")) == 1 else "Light"))
		for guns in [[], snipers]:
			var bay: Control = LaunchBay.new([{"mech": "", "weapons": []}, {"mech": "", "weapons": []}, {"mech": path, "weapons": guns}], [])
			add_child(bay)
			bay.set_process(false)
			await get_tree().process_frame
			bay.call("launch", 2)
			var m: Node3D = bay.call("mech_at", 2)
			var full := m.scale.x
			var who := "%s%s" % [path.get_file().get_basename(), "" if guns.is_empty() else " (snipers)"]
			var out_most := 0.0
			var shut_y := 0.0
			for i in 20:
				bay.call("_process", STEP_S)
				var t := STEP_S * (i + 1)
				if i == 0 and m.scale.x < full * 0.95:
					bad.append("%s jumps to %d%% of its size as the pod starts to close" % [who, roundi(100.0 * m.scale.x / full)])
				if t >= 0.46:
					if t < 0.56 + STEP_S and t >= 0.56:
						shut_y = (bay.get("_pod_root") as Node3D).position.y
					if m.is_visible_in_tree():
						bad.append("%s still drawn with the pod shut" % who)
						break
					continue
				for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
					if mi.mesh == null or not mi.is_visible_in_tree():
						continue
					for wall: Node3D in bay.get("_pod")["panels"]:
						var into := wall.global_transform.affine_inverse() * mi.global_transform
						for c in 8:
							var p: Vector3 = into * mi.get_aabb().get_endpoint(c)
							if p.y > 0.6:  # (lower: the feet on the open walls)
								out_most = maxf(out_most, p.x)
			if shut_y > -0.1:  # T817: 0.1 s after the walls shut the pod is on its way (it hung there for 0.25 s)
				bad.append("%s: the shut pod waits (%.2f m down 0.1 s later)" % [who, -shut_y])
			if out_most > 0.02:
				bad.append("%s sticks %.2f m out through a wall" % [who, out_most])
			worst = maxf(worst, out_most)
			bay.queue_free()
			await get_tree().process_frame
	if not bad.is_empty():
		push_error("[probe] launch_pod_fit FAIL: " + "; ".join(bad))
	print("[probe] launch_pod_fit done (worst %.2f m)" % worst)
	get_tree().quit(1 if not bad.is_empty() else 0)
