extends Node
# T654 probe (user 2026-12-09, on T651's "every bot heads for beacons in 233 of 241 teams": "Heavies hunt,
# by mech: no fixed hunter per team; heavy mechs lean toward fighting and quick ones toward beacons;
# heavy-leaning pilots (a Bulwark style) bring more heavies"): in a beacons match a slow bot with a quick
# teammate alive takes no beacon objective (hunts); the quick one does; alone, the slow one plays the
# beacons; a defender holds while it has a teammate and attacks alone. Regular bot squads: a share of
# pilots lean heavy.

func _fail(msg: String) -> void:
	push_error("[probe] hunt_role FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 5:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	var foes: Array = arena.get("_team_mechs")[1 - int(me.get("team"))]
	var slow: Node3D = foes[0]
	var quick: Node3D = foes[1]
	slow.set("base_walk_speed", 0.85)  # Denali
	quick.set("base_walk_speed", 2.0)  # Pegasus
	var ai_s: Node = slow.get("_input_source")
	var ai_q: Node = quick.get("_input_source")
	if not ai_s.has_method("hunts"):
		_fail("no hunt decision on the bots' AI")
		return
	ai_s.set("role", "attacker")
	if not ai_s.call("hunts", slow) or ai_s.call("_pick_target_beacon", slow) != null:
		_fail("a slow bot with a quick teammate alive still took a beacon objective")
		return
	if ai_q.call("hunts", quick) or ai_q.call("_pick_target_beacon", quick) == null:
		_fail("the quick bot didn't take a beacon objective")
		return
	# a defender (an Elite's style) holds its team's beacon while it has a teammate; alone it attacks
	# (user 2026-12-09: "In a 1v1, defending beacons is a waste of time -- just stay out of range and go
	# capture the others.")
	var own_b: Node = get_tree().get_nodes_in_group("beacons")[0]
	own_b.set("owner_team", int(slow.get("team")))
	ai_s.set("role", "defender")
	if ai_s.call("hunts", slow) or ai_s.call("_pick_target_beacon", slow) != own_b:
		_fail("a defender with a teammate didn't hold its team's beacon")
		return
	quick.set("is_dead", true)
	if ai_s.call("_pick_target_beacon", slow) == own_b:
		_fail("a lone defender sat on its own beacon (the enemy just takes the rest)")
		return
	quick.set("is_dead", false)
	own_b.set("owner_team", -1)
	ai_s.set("role", "attacker")
	quick.set("is_dead", true)
	if ai_s.call("hunts", slow) or ai_s.call("_pick_target_beacon", slow) == null:
		_fail("a slow bot with no quick teammate alive left the beacons to nobody")
		return
	quick.set("is_dead", false)
	# Bulwark pilots: squads with 4+ slow mechs of 5 -- ~4.5% when every mech is equally likely
	var fixed: String = Game.fixed_bots
	Game.fixed_bots = ""
	var lobby: GDScript = load("res://scripts/Lobby.gd")
	var heavy := 0
	for i in 3000:  # T660: 1000 draws flaked ~4% once the Eiger joined the roster (mean 118 vs the 100 line)
		var n := 0
		for e in lobby.call("_default_bot_squad", 0):
			n += int(float(load(String(e["mech"])).walk_speed) < 1.25)
		heavy += int(n >= 4)
	Game.fixed_bots = fixed
	# T699: 4 slow mechs of 15 (Taurus walks 1.5 now): ~2% of squads 4+ slow by chance (~60 of 3000, sd 8); a quarter
	# of pilots at 3x: ~6.8% (~205, sd 14)
	if heavy < 130:
		_fail("no heavy-leaning pilots: %d of 3000 squads had 4+ slow mechs (~60 by chance alone)" % heavy)
		return
	print("[probe] hunt_role done (%d of 3000 squads heavy)" % heavy)
	get_tree().quit(0)
