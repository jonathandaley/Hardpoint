extends Node
# T653 probe (T651's bot check: in death match, bots stood still whenever every enemy was cloaked -- 20% of
# their time against Cesh): a Hard bot with no enemy in sight searches -- first where it last saw one (not
# where the cloaked mech really is), then on -- instead of standing still.

func _fail(msg: String) -> void:
	push_error("[probe] search_ai FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:  # T365 squads are random -- a Taurus is slow
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)
	var nr: NavigationRegion3D = arena.get("_nav_region")
	for i in 600:
		if nr != null and nr.navigation_mesh.get_polygon_count() > 0 and i > 5:
			break
		await get_tree().physics_frame
	var me: Node3D = arena.get("player_mech")
	me.set("invincible", true)
	me.set_physics_process(false)  # parked: only the bot moves
	var bot: Node3D = arena.get("_team_mechs")[1 - int(me.get("team"))][0]
	bot.set("invincible", true)
	var nav_map: RID = arena.get_world_3d().navigation_map
	# 1: every enemy cloaked and far off (past NOTICE_RANGE) -> the bot still goes somewhere
	me.set("is_stealthy", true)
	me.global_position = bot.global_position + Vector3(0, 0, 60)
	var p0 := bot.global_position
	var moved := 0.0
	for i in 60 * 6:
		await get_tree().physics_frame
		moved = maxf(moved, (bot.global_position - p0).length())
	if moved < 8.0:
		_fail("a Hard bot with every enemy cloaked stood still (moved %.1f m in 6 s)" % moved)
		return
	# 2: it sees us at P, we cloak and walk off the other way -> it searches P first, not where we went
	var seen_at := NavigationServer3D.map_get_closest_point(nav_map, bot.global_position + Vector3(14, 0, 0))
	me.set("is_stealthy", false)
	me.global_position = seen_at
	for i in 30:
		await get_tree().physics_frame
	me.set("is_stealthy", true)
	me.global_position = bot.global_position + Vector3(-60, 0, 0)
	var best := INF
	for i in 60 * 6:
		await get_tree().physics_frame
		best = minf(best, (bot.global_position - seen_at).length())
		if best < 7.0:
			break
	if best >= 7.0:
		_fail("the bot didn't search where it last saw us (closest %.1f m in 6 s)" % best)
		return
	print("[probe] search_ai done")
	get_tree().quit(0)
