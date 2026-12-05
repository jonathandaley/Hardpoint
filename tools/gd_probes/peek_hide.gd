extends Node
# T635 probe (user 2026-12-05: "missile: hide behind a wall, step out and empty the clip, step behind again if taking
# return fire ... moving strategy based on ammunition and incoming fire"): two Hard bots with a light missile
# launcher on Factory, each on a spawn point 14 m from a still enemy (toward the map center), and a 6 m wall 3 m
# toward the enemy and off to one side: its shadow is a sidestep away. (Spawn ground is on the navmesh; a probe
# deck isn't, and a probe can't rebake its own walls in -- the bot then walks into them -- so the way into cover
# never crosses the wall.)
#  A is shot at (the probe hurts it, blamed on its enemy): once its launcher is spent it walks out of its enemy's
#    sight behind the wall, and once refilled it comes back out and fires again;
#  B isn't shot at: it never goes into hiding (its fight strafe may still pass behind the wall).

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const RANGE_M := 14.0

func _fail(msg: String) -> void:
	push_error("[probe] peek_hide FAIL: " + msg)
	get_tree().quit(1)

func _hidden(m: Node3D, from: Node3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from.global_position + Vector3(0, 2.0, 0), m.global_position + Vector3(0, 1.5, 0))
	var ex: Array[RID] = []
	ex.append_array(m.get_exclude_rids())
	ex.append_array(from.get_exclude_rids())
	q.exclude = ex
	return not m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _ready() -> void:
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "deathmatch"
	Game.loadout["map_def"] = load("res://resources/maps/Factory.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)
	var region: NavigationRegion3D = arena.get("_nav_region")
	for i in 3000:  # the arena's threaded bake (bot_park's wait)
		if region != null and region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
			break
		await get_tree().physics_frame
	for i in 10:
		await get_tree().physics_frame
	var map: RID = arena.get_world_3d().navigation_map
	var shooters: Array = arena.get("_team_mechs")[1]
	var targets: Array = arena.get("_team_mechs")[0]
	var spots: Array = [arena.call("spawn_points", 1)[0], arena.call("spawn_points", 0)[0]]
	for i in 2:
		var e: Node3D = shooters[i]
		var t: Node3D = targets[i]
		var at: Vector3 = NavigationServer3D.map_get_closest_point(map, spots[i])
		var dir := Vector3(-at.x, 0.0, -at.z).normalized()  # toward the map center
		var t_at := NavigationServer3D.map_get_closest_point(map, at + dir * RANGE_M)
		var wall := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6, 4, 0.6)
		cs.shape = box
		wall.add_child(cs)
		arena.add_child(wall)
		var w_at := at + dir * 3.0 + dir.cross(Vector3.UP) * 5.0 + Vector3(0, 2.0, 0)
		wall.look_at_from_position(w_at, w_at + dir)
		var src: Node = load("res://scripts/InputSource.gd").new()
		add_child(src)
		t.call("set_input_source", src)
		t.set("invincible", true)
		var slot = SlotDef.new()
		slot.slot_size = 0
		slot.position = Vector3(0.7, 1.5, 0.3)
		slot.weapon_scene = load("res://scenes/weapons/MissileLauncherLight.tscn")
		e.call("configure_weapons", [slot])
		e.set("max_health", 100000.0)
		e.set("health", 100000.0)
		e.get("_input_source").set("difficulty", 3)
		e.global_position = at + Vector3(0, 0.5, 0)
		t.global_position = t_at + Vector3(0, 0.5, 0)
		if (t_at - at).length() < RANGE_M - 2.0:
			_fail("setup: no navmesh %.0f m toward the center from spawn %s (got %s)" % [RANGE_M, str(at), str(t_at)])
			return
	await get_tree().physics_frame
	var spent_at := [-1, -1]
	var hid_at := [-1, -1]
	var hidden_n := [0, 0]
	var fired_after_hide := [false, false]
	var last_ammo := [-1, -1]
	var run := [0, 0]
	var hiding_n := [0, 0]
	var tl := ""  # A every 0.25 s: H hiding+unseen, h hiding+seen, o unseen, . seen; | = spent
	for k in 60 * 30:
		await get_tree().physics_frame
		if k % 20 == 0:
			shooters[0].call("take_damage", 1.0, targets[0])
		for i in 2:
			var e: Node3D = shooters[i]
			var w: Node = e.get_weapons()[0]
			var ammo := int(w.get("ammo"))
			var share := float(ammo) / float(w.get("max_ammo"))
			if spent_at[i] < 0 and share <= 0.15:
				spent_at[i] = k
			var hid := _hidden(e, targets[i])
			run[i] = run[i] + 1 if hid else 0
			if hid:
				hidden_n[i] += 1
			if hid_at[i] < 0 and run[i] >= 30:
				hid_at[i] = k
			if hid_at[i] >= 0 and last_ammo[i] >= 0 and ammo < last_ammo[i] and not hid:
				fired_after_hide[i] = true
			last_ammo[i] = ammo
			var sp = e.get("_input_source").get("_hide_spot")
			var hiding: bool = sp is Vector3 and (sp as Vector3).x != INF
			if hiding:
				hiding_n[i] += 1
			if i == 0 and k % 15 == 0:
				tl += ("|" if spent_at[0] >= 0 and spent_at[0] > k - 15 else "") + (("H" if hid else "h") if hiding else ("o" if hid else "."))
	var bad: Array = []
	if spent_at[0] < 0:
		bad.append("A never ran its launcher down")
	elif hid_at[0] < 0 or hid_at[0] - spent_at[0] > 60 * 8:  # mechs walk ~3 m/s: round the wall's end before the hide's 8 s cap
		bad.append("A, shot at with its launcher spent, didn't get out of sight (spent at %.1f s, hidden %.1f s in all; timeline %s)" % [spent_at[0] / 60.0, hidden_n[0] / 60.0, tl])
	elif not fired_after_hide[0]:
		bad.append("A hid but never came back out to fire")
	if hiding_n[1] > 0:
		bad.append("B, never shot at, went into hiding for %.1f s (want never)" % (hiding_n[1] / 60.0))
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] peek_hide done (A spent at %.1f s, hidden from %.1f s, %.1f s out of sight in all, fired again; B never hid)" % [
		spent_at[0] / 60.0, hid_at[0] / 60.0, hidden_n[0] / 60.0])
	get_tree().quit(0)
