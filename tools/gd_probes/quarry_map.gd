extends Node
# T665 probe (user 2026-12-09, spare-usage plan item 5, the map pick left to me: "a ~150 m open-pit
# quarry ... The first small map"): Quarry is listed in the Hangar and Lobby, is small (<= 160 m
# across), has 5 beacons (V18) and 3 + 3 spawns, is mirror-symmetric across x = 0 (spawns, beacons,
# the floor formula, every box collider) with team 0 west; its colliders are boxes and the terrain
# (V59); its terrain triangles are walkable (<= MAX_SLOPE: banks like Caldera's terraces); at most
# MAX_OPEN of its ground has no cover within 20 m (the T231 measure, T463: "enough cover"); its
# merged static meshes stay a handful of draws (one per material). The T221 stuck run is map_stuck's.

const MAX_SLOPE := 40.0
const MAX_OPEN := 0.12
const MAX_MERGED := 16

func _fail(msg: String) -> void:
	push_error("[probe] quarry_map FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var path := "res://resources/maps/Quarry.tres"
	var md: Resource = load(path) if ResourceLoader.exists(path) else null
	if md == null or md.get("map_name") != "Quarry":
		_fail("no Quarry MapDef at %s" % path)
		return
	var hangar: Array = load("res://scripts/Hangar.gd").get_script_constant_map()["MAPS"]
	var lobby: Array = load("res://scripts/Lobby.gd").get_script_constant_map()["_MAP_OPTIONS"]
	if not hangar.has(path) or lobby.filter(func(o): return o["path"] == path).is_empty():
		_fail("Quarry missing from the Hangar / Lobby map lists")
		return
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["map_def"] = md
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 5:
		await get_tree().physics_frame
	var map: Node3D = arena.get("_map")
	if map == null or not map.has_method("ground_y"):
		_fail("the arena has no Quarry map (%s)" % map)
		return
	var bad: Array = []
	var half: float = float(map.get("edge_half"))
	if half <= 0.0 or half * 2.0 > 160.0:
		bad.append("%.0f m across, want a small map (<= 160 m)" % (half * 2.0))
	# V18 + spawns
	var beacons: Array = get_tree().get_nodes_in_group("beacons")
	if beacons.size() != 5:
		bad.append("%d beacons, want 5" % beacons.size())
	var s0: Array = map.spawn_points(0)
	var s1: Array = map.spawn_points(1)
	if s0.size() != 3 or s1.size() != 3:
		bad.append("spawns %d / %d, want 3 / 3" % [s0.size(), s1.size()])
	# mirror symmetry across x = 0, team 0 west
	for p in s0:
		if (p as Vector3).x >= 0.0:
			bad.append("team 0 spawn %s is not west" % p)
		if s1.filter(func(q): return (q as Vector3).distance_to(Vector3(-p.x, p.y, p.z)) < 0.05).is_empty():
			bad.append("team 0 spawn %s has no team 1 twin" % p)
	var bpos: Array = beacons.map(func(b): return (b as Node3D).global_position)
	for p in bpos:
		if bpos.filter(func(q): return (q as Vector3).distance_to(Vector3(-p.x, p.y, p.z)) < 0.05).is_empty():
			bad.append("beacon at %s has no mirror twin" % p)
	for k in 400:
		var x := fmod(k * 37.3, half * 2.0) - half
		var z := fmod(k * 53.9, half * 2.0) - half
		if absf(float(map.ground_y(x, z)) - float(map.ground_y(-x, z))) > 0.001:
			bad.append("the floor is not mirrored at (%.1f, %.1f)" % [x, z])
			break
	# V59: boxes and the terrain; every box collider has a mirror twin
	var boxes: Array = []  # [center, size, basis]
	var other := {}
	for cs in map.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if not (c.get_parent() is StaticBody3D):
			continue  # the beacons' capture zones (areas): nothing bumps into them
		if c.shape is BoxShape3D:
			boxes.append([c.global_position, (c.shape as BoxShape3D).size, c.global_transform.basis])
		elif not (c.shape is ConcavePolygonShape3D):
			other[c.shape.get_class()] = true
	if not other.is_empty():
		bad.append("colliders other than boxes and the terrain: %s" % other.keys())
	var lonely := 0
	for b in boxes:
		var at: Vector3 = b[0]
		var want := Vector3(-at.x, at.y, at.z)
		var twin := false
		for o in boxes:
			if (o[0] as Vector3).distance_to(want) < 0.05 and (o[1] as Vector3).is_equal_approx(b[1]):
				twin = true
				break
		if not twin:
			lonely += 1
			if lonely <= 3:
				bad.append("box collider %s at %s has no mirror twin" % [b[1], at])
	# walkable terrain: every triangle of the 2 m terrain grid (MapScene.make_terrain's cells)
	var worst := 0.0
	var worst_at := Vector2.ZERO
	var cell := 2.0
	var n := int(half * 2.0 / cell)
	for j in n:
		for i in n:
			var x := -half + i * cell
			var z := -half + j * cell
			var a := Vector3(x, map.ground_y(x, z), z)
			var bx := Vector3(x + cell, map.ground_y(x + cell, z), z)
			var bz := Vector3(x, map.ground_y(x, z + cell), z + cell)
			var c := Vector3(x + cell, map.ground_y(x + cell, z + cell), z + cell)
			for tri in [[a, bx, bz], [bx, c, bz]]:
				var nrm: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				var deg := rad_to_deg(acos(absf(nrm.y)))
				if deg > worst:
					worst = deg
					worst_at = Vector2(x, z)
	if worst > MAX_SLOPE:
		bad.append("a terrain triangle at %s slopes %.1f deg (max %.0f)" % [worst_at, worst, MAX_SLOPE])
	# T231 / T463: open ground -- points every 8 m, 1.5 m over the floor, no solid within 20 m
	var space := map.get_world_3d().direct_space_state
	var total := 0
	var open := 0
	var x0 := -half + 4.0
	while x0 < half - 3.0:
		var z0 := -half + 4.0
		while z0 < half - 3.0:
			var p := Vector3(x0, float(map.ground_y(x0, z0)) + 1.5, z0)
			var inside := PhysicsPointQueryParameters3D.new()
			inside.position = p
			if space.intersect_point(inside).is_empty():
				total += 1
				var hit := false
				for k in 8:
					var ang := k * TAU / 8.0
					var q := PhysicsRayQueryParameters3D.create(p, p + Vector3(cos(ang), 0, sin(ang)) * 20.0)
					var r: Dictionary = space.intersect_ray(q)
					if not r.is_empty() and not (r.collider is CharacterBody3D):
						hit = true
						break
				if not hit:
					open += 1
			z0 += 8.0
		x0 += 8.0
	var open_f := float(open) / maxf(1.0, float(total))
	if open_f > MAX_OPEN:
		bad.append("%d / %d points (%.0f%%) have no cover within 20 m (max %.0f%%)" % [open, total, open_f * 100.0, MAX_OPEN * 100.0])
	# draws: the merge (skipped headless, so called here) folds the static props into one draw per material
	map.call("merge_static_meshes")
	var drawn := 0
	for mi in map.find_children("*", "MeshInstance3D", true, false):
		var p: Node = mi.get_parent()
		var scripted := false
		while p != map:
			if p.get_script() != null:
				scripted = true
				break
			p = p.get_parent()
		if not scripted and not String(mi.name).begins_with("FogEdge"):
			drawn += 1
	if drawn > MAX_MERGED:
		bad.append("%d static meshes after the merge (max %d): one per material" % [drawn, MAX_MERGED])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] quarry_map done (%.0f m, %d box colliders, steepest %.1f deg, open %d / %d = %.0f%%, %d merged static meshes)" % [
		half * 2.0, boxes.size(), worst, open, total, open_f * 100.0, drawn])
	get_tree().quit(0)
