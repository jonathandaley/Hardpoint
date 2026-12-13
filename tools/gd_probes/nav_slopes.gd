extends Node
# T740 probe (user: "a bot trying to climb a hill ... near team A spawn" on Badlands; "bots also try
# to climb the pyramids in Giza"): the bots' navmesh must keep off ground a mech can't stand on.
#  1. Badlands + Giza: bot paths (every spawn / beacon -> every beacon), sampled every 0.5 m, over
#     ground steeper than 45.6 deg (a mech stands on 45 at most; the old 60 deg bake ran paths up
#     46-47 deg ground: 90 samples on Badlands, 35 now);
#  2. Giza: the navmesh keeps MIN_PYRAMID_M off every pyramid's base, sides and corners (the old
#     bake ran right up to it, and the face lifted a mech rounding a corner).

const MAX_STEEP := 50   # 90 on Badlands with the old 60 deg bake, 35 now (ruin slabs, box edges)
const STEEP_NY := 0.70  # cos(45.6 deg)
const MIN_PYRAMID_M := 1.2  # a mech (capsule r <= 0.63) touches a 60 deg face under ~0.36 m out; bots cut corners

func _fail(msg: String) -> void:
	push_error("[probe] nav_slopes: " + msg)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var out: Array = []
	for map_name in ["Badlands", "Giza"]:
		Game.mp_active_match["roster"] = []
		Game.loadout["team_size"] = 1
		Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % map_name)
		var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
		get_tree().root.add_child.call_deferred(arena)
		for i in 2:
			await get_tree().process_frame
		if arena.get("_start_pick_open"):
			arena.get("hud").squad_slot_selected.emit(0)
			arena.get("hud").spawn_selected.emit(0)
		for t in 2:
			for m in arena.get("_team_mechs")[t]:
				m.invincible = true
				m.process_mode = Node.PROCESS_MODE_DISABLED
		var region: NavigationRegion3D = arena.get("_nav_region")
		for i in 3000:
			if region != null and region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
				break
			await get_tree().physics_frame
		for i in 10:
			await get_tree().physics_frame
		var nav: RID = arena.get_world_3d().navigation_map
		var space: PhysicsDirectSpaceState3D = (arena as Node3D).get_world_3d().direct_space_state
		var map: Node = arena.get("_map")
		# every spawn -> every beacon, and beacon -> beacon: path samples every 0.5 m over steep ground
		var ends: Array = arena.spawn_points(0) + arena.spawn_points(1)
		var beacons: Array = []
		for b in get_tree().get_nodes_in_group("beacons"):
			beacons.append((b as Node3D).global_position)
		var steep := 0
		var samples := 0
		for a in ends + beacons:
			for b in beacons:
				if a == b:
					continue
				var path := NavigationServer3D.map_get_path(nav, a, b, true)
				for k in range(1, path.size()):
					var seg: Vector3 = path[k] - path[k - 1]
					var n := int(seg.length() / 0.5)
					for t in n:
						var p: Vector3 = path[k - 1] + seg * (float(t) / maxf(n, 1))
						var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.5, 0), p - Vector3(0, 3.0, 0), 1))
						samples += 1
						if not hit.is_empty() and (hit["normal"] as Vector3).y < STEEP_NY:
							steep += 1
		print("[nav_slopes] %s: %d of %d path samples over ground steeper than 45.6 deg" % [map_name, steep, samples])
		if steep > MAX_STEEP:
			_fail("%s: %d path samples over ground steeper than 45.6 deg (max %d)" % [map_name, steep, MAX_STEEP])
		var near := INF
		if map_name == "Giza":
			for py in map.PYRAMIDS:  # first navmesh out from each side's middle and along each diagonal
				var c: Vector2 = py[0]
				var r: float = float(py[1]) * 0.5
				for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
						Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
					var start: float = r * d.length()
					var k := 0.0
					while k < 5.0:
						var at: Vector2 = c + d.normalized() * (start + k)
						var cp := NavigationServer3D.map_get_closest_point(nav, Vector3(at.x, 5.0, at.y))
						if Vector2(cp.x - at.x, cp.z - at.y).length() < 0.2:
							break
						k += 0.1
					near = minf(near, k)
			if near < MIN_PYRAMID_M:
				_fail("Giza: navmesh %.1f m from a pyramid's base (want >= %.1f)" % [near, MIN_PYRAMID_M])
		out.append("%s steep %d%s" % [map_name, steep, (", pyramid clearance %.1f m" % near) if map_name == "Giza" else ""])
		arena.queue_free()
		for i in 3:
			await get_tree().process_frame
	print("[probe] nav_slopes done (%s)" % "; ".join(out))
	get_tree().quit(0)
