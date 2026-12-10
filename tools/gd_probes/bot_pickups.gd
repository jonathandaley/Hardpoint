extends Node
# T352 probe (HUMAN_FOUND 2026-11-08: "bots go for powerups but can't pick up coins"): a hurt Hard
# bot with nobody to fight walks to a repair kit 12 m off on the navmesh and takes it; a coin
# lying under a bot stays where it is.
# T660 (mutate_ai no_pickups went uncaught): "fetched" = the kit is gone, not "health went up" -- the bot is a
# Pegasus (--fixed-bots) and its jump-heal alone passed the old check. Its jump-heal is held on cooldown: the
# hop landed it a level down, a long walk round to the kit.

func _fail(msg: String) -> void:
	push_error("[probe] bot_pickups FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:  # B135: T365 squads are random -- a Taurus / Everest can't walk 12 m in 10 s
		if int(e["peer_id"]) == 0:
			e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)  # only our kit and coin
	var nr: NavigationRegion3D = arena.get("_nav_region")
	# T673: the baked mesh isn't enough -- the nav MAP syncs it a frame or more later (till then closest_point is
	# (0, 0, 0): "no open level ground ... bot at (0, 0, 0)" on Math Temple)
	for i in 600:
		if nr != null and nr.navigation_mesh.get_polygon_count() > 0 and i > 5 \
				and NavigationServer3D.map_get_iteration_id(arena.get_world_3d().navigation_map) > 0 \
				and NavigationServer3D.map_get_closest_point(arena.get_world_3d().navigation_map, (arena.get("player_mech") as Node3D).global_position) != Vector3.ZERO:
			break
		await get_tree().physics_frame
	var me: Node3D = arena.get("player_mech")
	var team: int = int(me.get("team"))
	var ally: Node3D = arena.get("_team_mechs")[team][1]  # a bot on our team: no enemy near it
	for foe in arena.get("_team_mechs")[1 - team]:  # parked where they spawned (the far side)
		foe.set("invincible", true)
		foe.set_physics_process(false)
	ally.get("_input_source").set("difficulty", 3)
	var nav_map: RID = arena.get_world_3d().navigation_map
	# T660: the kit 12 m off with a straight walk there, never on its way to the enemies (behind it or to a side)
	var to_foes: Vector3 = (arena.get("_team_mechs")[1 - team][0] as Node3D).global_position - ally.global_position
	to_foes.y = 0.0
	var at: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, ally.global_position)
	me.global_position = NavigationServer3D.map_get_closest_point(nav_map, at + to_foes * 0.5) + Vector3.UP  # the player takes coins: out of the way
	# T673 (flake 2-3 in 4: a cramped spawn, e.g. on the small Quarry): every 30 deg away from the foes' side (up to
	# 120 deg off straight back) at 12, 10 or 14 m, nearest to straight back and 12 m first
	var kit_at := Vector3.INF
	var kit_d := 0.0
	for dist in [12.0, 10.0, 14.0]:
		for deg in [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0]:
			var p: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, at - to_foes.normalized().rotated(Vector3.UP, deg_to_rad(deg)) * dist)
			var path := NavigationServer3D.map_get_path(nav_map, at, p, true)
			var l := 0.0
			for k in range(1, path.size()):
				l += path[k - 1].distance_to(path[k])
			if absf(p.y - at.y) < 2.5 and at.distance_to(p) > dist - 2.0 and l < at.distance_to(p) * 1.2:
				kit_at = p
				kit_d = at.distance_to(p)
				break
		if kit_at != Vector3.INF:
			break
	if kit_at == Vector3.INF:
		_fail("no open level ground 10-14 m from the bot for the kit (map %s, bot at %s)" % [Game.mp_active_match.get("map_path", "?"), at])
		return
	arena.call("_rpc_spawn_pickup", 7001, "repair", kit_at, 0)
	ally.set("health", float(ally.get("max_health")) * 0.4)
	(ally.get("_ability_cooldowns") as Dictionary)["jump_heal"] = 100.0  # T660: no hop off its level (a long way round)
	var took := false
	for i in 60 * 10:
		await get_tree().physics_frame
		if not (arena.get("_pickups") as Dictionary).has(7001):
			took = true
			break
	if not took:
		_fail("a hurt Hard bot didn't fetch a repair kit %.0f m away in 10 s (ended %.1f m off; map %s)" % [
			kit_d, (ally.global_position - kit_at).length(), Game.mp_active_match.get("map_path", "?")])
		return
	# a coin under a bot stays
	arena.call("_rpc_spawn_pickup", 7002, "coin", ally.global_position, 4)
	for i in 30:
		await get_tree().physics_frame
	if not (arena.get("_pickups") as Dictionary).has(7002):
		_fail("a bot picked up a coin")
		return
	print("[probe] bot_pickups done")
	get_tree().quit(0)
