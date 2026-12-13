extends Node
# T732 probe (HUMAN_FOUND 2026-12-12: "Bots should see eiger walls and hide behind them."): a Hard bot A (a Hippogriff:
# no ability, so no jump-heal to fling it off) on Factory, 14 m from a still enemy T, with an Eiger wall 2.5 m BEHIND
# it (its far side from T). Hurt (under its retreat_hp) and shot at, with its rifles still loaded (T635's hide needed
# them spent), A must get behind that wall within 8 s (it backs off facing T, under 2 m/s, round the end: ~13 m). A
# wall isn't in the navmesh (it comes and goes), so the straight way to the shadow runs into it: A has to go round.

const RANGE_M := 14.0

func _fail(msg: String) -> void:
	push_error("[probe] wall_cover FAIL: " + msg)
	get_tree().quit(1)

func _hidden(m: Node3D, from: Node3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from.global_position + Vector3(0, 2.0, 0), m.global_position + Vector3(0, 1.5, 0))
	var ex: Array[RID] = []
	ex.append_array(m.get_exclude_rids())
	ex.append_array(from.get_exclude_rids())
	q.exclude = ex
	return not m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _ready() -> void:
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.loadout["map_def"] = load("res://resources/maps/Factory.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Hippogriff.tres", "weapons": ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)
	var region: NavigationRegion3D = arena.get("_nav_region")
	for i in 3000:
		if region != null and region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
			break
		await get_tree().physics_frame
	for i in 10:
		await get_tree().physics_frame
	var map: RID = arena.get_world_3d().navigation_map
	var a: Node3D = arena.get("_team_mechs")[1][0]
	var t: Node3D = arena.get("_team_mechs")[0][0]
	var at: Vector3 = NavigationServer3D.map_get_closest_point(map, arena.call("spawn_points", 1)[0])
	var dir := Vector3(-at.x, 0.0, -at.z).normalized()  # toward the map center
	var t_at := NavigationServer3D.map_get_closest_point(map, at + dir * RANGE_M)
	if (t_at - at).length() < RANGE_M - 2.0:
		_fail("setup: no navmesh %.0f m toward the center from spawn %s" % [RANGE_M, str(at)])
		return
	var wall := StaticBody3D.new()
	wall.set_script(load("res://scripts/Wall.gd"))
	arena.add_child(wall)
	var w_at := at - dir * 2.5 + Vector3(0, 1.75 - 0.4, 0)
	wall.look_at_from_position(w_at, w_at + dir)
	wall.call("setup", Vector3(6.0, 3.5, 0.5), 1000.0, Color.RED)
	var src: Node = load("res://scripts/InputSource.gd").new()
	add_child(src)
	t.call("set_input_source", src)
	t.set("invincible", true)
	a.set("max_health", 100000.0)
	a.set("health", 15000.0)
	a.get("_input_source").set("difficulty", 3)
	a.global_position = at + Vector3(0, 0.5, 0)
	t.global_position = t_at + Vector3(0, 0.5, 0)
	await get_tree().physics_frame
	var run := 0
	var tl := ""
	for k in 60 * 8:
		await get_tree().physics_frame
		if k % 20 == 0:
			a.call("take_damage", 1.0, t)
		var hid := _hidden(a, t)
		run = run + 1 if hid else 0
		if k % 15 == 0:
			var sp = a.get("_input_source").get("_hide_spot")
			tl += ("H" if hid else "h") if sp is Vector3 and (sp as Vector3).x != INF else ("o" if hid else ".")
		if run >= 30:
			if (a.global_position - w_at).dot(dir) > 0.0:
				_fail("A is out of sight but on T's side of the wall (A %s, wall %s)" % [str(a.global_position), str(w_at)])
				return
			print("[probe] wall_cover done (behind the wall %.1f s after the first hit; timeline %s)" % [(k - 30) / 60.0, tl])
			get_tree().quit(0)
			return
	_fail("A, hurt and shot at, never got behind the wall 2.5 m back (timeline %s, A %s, wall %s)" % [
		tl, str(a.global_position), str(w_at)])
