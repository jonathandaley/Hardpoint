extends Node
# T578 probe (user 2026-11-28: "Make bots smarter about indirect avoidance of orbital strikes (they will
# currently not walk towards it to get away when confined)"): AIInputSource.strike_exit picks the way out of a
# ring by WALKING distance (path_len). Open ground: straight out. Walled in on the outward side (a dead end:
# no path there): a point on another side, even past the center. No paths at all (no navmesh): straight out.
# T660 (mutate_ai no_strike_escape went uncaught -- the helper alone was tested, not the move): then a real
# match. A Hard bot walking (searching: its one enemy cloaked) finds an enemy strike ring marked 6 m ahead of it;
# it turns and walks out the near side within 6 s -- not on through the middle, not standing in it.
const AI := preload("res://scripts/AIInputSource.gd")
const MG := "res://scenes/weapons/MachineGunLight.tscn"

func _fail(msg: String) -> void:
	push_error("[probe] ai_strike FAIL: " + msg)
	OrbitalStrike.pending.clear()
	get_tree().quit(1)

func _ready() -> void:
	var bad: Array = []
	var c := Vector3(0, 0, 0)
	var from := Vector3(6, 0, 0)  # 6 m east of the center, ring 10 m
	var r := 11.0
	var straight := func(a: Vector3, b: Vector3) -> float: return a.distance_to(b)
	var p: Vector3 = AI.strike_exit(from, c, r, straight)
	if p.distance_to(Vector3(11, 0, 0)) > 0.1:
		bad.append("open ground: exit %s, want straight out (11, 0, 0)" % p)
	# a dead end: east half walled off (no path east of x = 3); the rest via the walls' gap, through the middle
	var dead_end := func(a: Vector3, b: Vector3) -> float:
		return INF if b.x > 3.0 else a.distance_to(c) + c.distance_to(b)
	p = AI.strike_exit(from, c, r, dead_end)
	if p == Vector3.INF or p.x > 3.0 or Vector2(p.x, p.z).length() < 10.5:
		bad.append("dead end east: exit %s, want a reachable point outside the ring (x <= 3)" % p)
	var none := func(_a: Vector3, _b: Vector3) -> float: return INF
	p = AI.strike_exit(from, c, r, none)
	if p.distance_to(Vector3(11, 0, 0)) > 0.1:
		bad.append("no paths: exit %s, want straight out" % p)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	# the move: a bot in a real ring
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.fixed_bots = "Pegasus"
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:  # T365 squads are random
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": [MG, MG]})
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
	var src: Node = InputSource.new()  # inert: the bot's the only one moving
	add_child(src)
	me.call("set_input_source", src)
	me.set("invincible", true)
	me.set("is_stealthy", true)  # nothing to fight: it searches (walks)
	var bot: Node3D = arena.get("_team_mechs")[1 - int(me.get("team"))][0]
	bot.set("invincible", true)
	bot.get("_input_source").set("difficulty", 3)
	var p0 := bot.global_position
	for i in 90:
		await get_tree().physics_frame
	var heading := bot.global_position - p0
	heading.y = 0.0
	if heading.length() < 1.0:
		_fail("the bot didn't walk anywhere in 1.5 s (%.1f m) -- nothing to put a ring in front of" % heading.length())
		return
	var start := bot.global_position
	var rc := start + heading.normalized() * 6.0
	var ring_r := 10.0
	OrbitalStrike.pending.append([rc, ring_r, 10.0, int(me.get("team")), null])
	var out_r := ring_r + AI.STRIKE_MARGIN_M
	var got := false
	for i in 60 * 6:
		await get_tree().physics_frame
		var off := bot.global_position - rc
		off.y = 0.0
		if off.length() > out_r:
			if off.dot(start - rc) <= 0.0:
				_fail("the bot left the ring on the far side (walked on through the middle)")
				return
			got = true
			break
	if not got:
		var off := bot.global_position - rc
		off.y = 0.0
		_fail("the bot was still in an enemy strike ring after 6 s (%.1f m from its center, ring %.0f + %.0f m)" % [off.length(), ring_r, AI.STRIKE_MARGIN_M])
		return
	OrbitalStrike.pending.clear()
	print("[probe] ai_strike done")
	get_tree().quit(0)
