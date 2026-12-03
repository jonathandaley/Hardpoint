extends Node
# T448 probe (user 2026-11-17: yes to Badlands' "adobe-brick pixel texture plus a few rusted vehicle
# hulks or dead shrubs between the ruins"): the ruin walls draw with a nearest-filtered,
# world-triplanar brick tile; there are hulks and scrub, none on a beacon pad or a spawn; and the
# colliders are what Badlands had before plus the hulks' (T609, user 2026-12-03: hulks solid; scrub stays visual):
# two boxes a hulk, a shot across one stops on it, and a mech walking out from around each one never wedges.
const BODIES_BEFORE := 621  # Badlands at 486ee1e (before T448), without the hulks

func _fail(msg: String) -> void:
	push_error("[probe] badlands_dressing: " + msg)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["map_def"] = load("res://resources/maps/Badlands.tres")
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	var map: Node = arena.get("_map")
	var consts: Dictionary = map.get_script().get_script_constant_map()
	var bad := 0
	var bodies := 0
	var walls := 0
	var bricked := 0
	var hulks := 0
	var twigs := 0
	for n in map.find_children("*", "", true, false):
		if n is CollisionShape3D:
			bodies += 1
		if not n is MeshInstance3D:
			continue
		var mi := n as MeshInstance3D
		var m := mi.material_override as StandardMaterial3D
		if mi.get_parent().is_in_group(&"ruins") and mi.mesh is BoxMesh and (mi.mesh as BoxMesh).size.y > 2.0:
			walls += 1
			if m != null and m.albedo_texture != null and m.uv1_world_triplanar and m.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS:
				bricked += 1
		elif mi.get_parent().is_in_group(&"hulks") and mi.mesh is BoxMesh and is_equal_approx((mi.mesh as BoxMesh).size.x, 4.4):
			hulks += 1
			_check_clear(mi.global_position, consts)
		elif mi.get_parent() == map and mi.mesh is BoxMesh and is_equal_approx((mi.mesh as BoxMesh).size.x, 0.08):
			twigs += 1
	if walls == 0 or bricked < walls * 0.9:
		bad += 1
		_fail("%d of %d ruin walls bricked" % [bricked, walls])
	if hulks < 8 or twigs < 200:
		bad += 1
		_fail("dressing thin: %d hulks, %d scrub twigs" % [hulks, twigs])
	bad += _bad_spots
	print("[probe] badlands_dressing: %d/%d walls bricked, %d hulks, %d twigs, %d colliders" % [bricked, walls, hulks, twigs, bodies])
	if bodies != BODIES_BEFORE + 2 * hulks:
		bad += 1
		_fail("colliders: %d, want %d + 2 a hulk (%d)" % [bodies, BODIES_BEFORE, hulks])
	bad += await _solid(arena)
	print("[probe] badlands_dressing: %s" % ("PASS" if bad == 0 else "FAIL %d" % bad))
	get_tree().quit(1 if bad else 0)

var _bad_spots := 0
func _check_clear(p: Vector3, consts: Dictionary) -> void:
	for b in consts["BEACONS"]:
		if Vector2(p.x, p.z).distance_to(b) < 12.0:
			_bad_spots += 1
			_fail("a hulk at %s sits on the beacon at %s" % [p, b])
	for team in consts["SPAWNS"]:
		for s in team:
			if Vector2(p.x, p.z).distance_to(s) < 18.0:
				_bad_spots += 1
				_fail("a hulk at %s sits on the spawn at %s" % [p, s])

## T609: a shot across each hulk at cabin height stops on it; mechs walking out from all round each hulk never wedge.
func _solid(arena: Node) -> int:
	var n := 0
	var space := (arena as Node3D).get_world_3d().direct_space_state
	var ring: Array = []
	for h in get_tree().get_nodes_in_group(&"hulks"):
		var hb := h as Node3D
		var side: Vector3 = hb.global_transform.basis.z.normalized()
		var mid: Vector3 = hb.global_transform * Vector3(-0.3, 1.5, 0)  # the cabin: 1.1 m over the lowest ground under the hulk
		var q := PhysicsRayQueryParameters3D.create(mid + side * 4.0, mid - side * 4.0)
		if space.intersect_ray(q).get("collider") != h:
			n += 1
			_fail("a shot across the hulk at (%.0f, %.0f) passes it" % [mid.x, mid.z])
		for k in 8:
			var a := k * TAU / 8.0
			ring.append(hb.global_position + Vector3(cos(a) * 3.4, 1.0, sin(a) * 3.4))
	if arena.get("_start_pick_open"):  # the pick screen pauses the mechs: the walkers would never move
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	var res: Dictionary = await load("res://tools/maps/stuck_check.gd").run(arena, 1000.0, "res://resources/mechs/Hippogriff.tres", ring)
	# the navmesh (baked by now) goes round each hulk: side to side across it is longer than the straight line
	var nav: RID = (arena as Node3D).get_world_3d().navigation_map
	var around := 0
	for h in get_tree().get_nodes_in_group(&"hulks"):
		var hb := h as Node3D
		var a := NavigationServer3D.map_get_closest_point(nav, hb.global_transform * Vector3(-0.3, 0.5, 3.0))
		var b := NavigationServer3D.map_get_closest_point(nav, hb.global_transform * Vector3(-0.3, 0.5, -3.0))
		var path := NavigationServer3D.map_get_path(nav, a, b, true)
		var walked := 0.0
		for i in range(1, path.size()):
			walked += path[i].distance_to(path[i - 1])
		if path.size() >= 2 and walked > a.distance_to(b) + 1.0:
			around += 1
	print("[probe] badlands_dressing: navmesh goes round %d of %d hulks" % [around, get_tree().get_nodes_in_group(&"hulks").size()])
	if around < get_tree().get_nodes_in_group(&"hulks").size():
		n += 1
		_fail("the navmesh runs straight through %d hulks" % (get_tree().get_nodes_in_group(&"hulks").size() - around))
	print("[probe] badlands_dressing: %d hulk walk-outs, %d stuck" % [res["tested"], res["stuck"].size()])
	if res["tested"] < ring.size() / 2:
		n += 1
		_fail("only %d of %d hulk walk-out spots on the navmesh" % [res["tested"], ring.size()])
	if not res["stuck"].is_empty():
		n += 1
		_fail("wedged by a hulk at %s" % str(res["stuck"]))
	return n
