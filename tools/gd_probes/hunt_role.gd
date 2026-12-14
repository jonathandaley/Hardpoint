extends Node
# T654 + T750 probe. T750 (user 2026-12-14, reworking T654: "Don't go for an undefended beacon that a faster ally is
# moving toward, but the existence of faster allies should not negate it ... Standing on a beacon to defend it doesn't
# usually make sense ... Eiger can defend them, when the skill recharge is high enough, but generally beacon strategy
# is cap then take cover."): in a beacons match, Hard bots, team of 3 (the human + 2 bots) vs 3 bots:
#  - a slow bot with a quick teammate alive still takes a beacon objective (T654 benched it);
#  - a free beacon a teammate bot has claimed and will reach first (walk time) is left to it; one it would reach
#    later is not; a defended one (an enemy near) is not;
#  - the human teammate walking at a beacon, nearer by walk time, counts as heading there; standing still doesn't;
#  - a defender holding its team's beacon watches it from off the ring with a line of fire onto it; with a wall
#    charge ready (Eiger) it holds the ring itself; alone it attacks (T654);
#  - regular bot squads: a share of pilots lean heavy (T654).

func _fail(msg: String) -> void:
	push_error("[probe] hunt_role FAIL: " + msg)
	get_tree().quit(1)

func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "beacons"
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	var region: NavigationRegion3D = arena.get("_nav_region")
	for i in 3000:  # the arena's threaded bake (bot_park's wait)
		if region != null and region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
			break
		await get_tree().physics_frame
	for i in 10:
		await get_tree().physics_frame
	arena.set("process_mode", Node.PROCESS_MODE_DISABLED)  # freeze the match: the probe places everyone
	var me: Node3D = arena.get("player_mech")
	var team := int(me.get("team"))
	var mates: Array = (arena.get("_team_mechs")[team] as Array).filter(func(m): return m != me)
	var foes: Array = arena.get("_team_mechs")[1 - team]
	if mates.size() < 2:
		_fail("want 2 bot teammates, got %d" % mates.size())
		return
	var slow: Node3D = mates[0]
	var quick: Node3D = mates[1]
	slow.set("base_walk_speed", 0.85)  # Denali
	quick.set("base_walk_speed", 2.0)  # Pegasus
	var ai_s: Node = slow.get("_input_source")
	var ai_q: Node = quick.get("_input_source")
	for b in get_tree().get_nodes_in_group("beacons"):
		b.set("owner_team", -1)
	for f in foes:
		f.set("is_dead", true)  # no enemy near anything (a defended beacon is checked below)
	ai_s.set("role", "attacker")
	ai_q.set("role", "attacker")
	if ai_s.call("_pick_target_beacon", slow) == null:
		_fail("a slow bot with a quick teammate alive took no beacon (T654's bench: faster allies must not negate it)")
		return
	if not ai_s.has_method("_beaten_to"):
		_fail("no arrival-time check on the bots' AI")
		return
	var b: Node3D = get_tree().get_nodes_in_group("beacons")[0]
	var bp := b.global_position
	var away := Vector3(1, 0, 0) if bp.x < 0.0 else Vector3(-1, 0, 0)
	# the quick bot 10 m out (5 s), the slow one 20 m out (~24 s); the human far off and still
	quick.global_position = bp + away * 10.0
	slow.global_position = bp + away * 20.0
	me.global_position = bp + away * 80.0
	me.velocity = Vector3.ZERO
	Game.ai_director_set_intent(ai_q.get_parent(), b, team)
	if not ai_s.call("_beaten_to", slow, b):
		_fail("a slow bot raced a quicker teammate to a free beacon it claimed")
		return
	if ai_s.call("_pick_target_beacon", slow) == b:
		_fail("a slow bot still picked the beacon a quicker teammate will reach first")
		return
	quick.global_position = bp + away * 60.0  # 30 s: the slow one (24 s) gets there first
	if ai_s.call("_beaten_to", slow, b):
		_fail("a slow bot left a beacon to a teammate that gets there later")
		return
	quick.global_position = bp + away * 10.0
	var f0: Node3D = foes[0]
	var f0_at := f0.global_position
	f0.set("is_dead", false)
	f0.global_position = bp + Vector3(0, 0, 8.0)
	if ai_s.call("_beaten_to", slow, b):
		_fail("a slow bot stayed off a defended beacon a teammate was heading for (more guns help there)")
		return
	f0.global_position = f0_at
	f0.set("is_dead", true)
	Game.ai_director_clear_intent(ai_q.get_parent())
	if ai_s.call("_beaten_to", slow, b):
		_fail("left a beacon to a teammate that isn't heading there")
		return
	# the human teammate: walking at it from 12 m (12 / its walk, under the slow bot's 24 s) -> heading there
	me.global_position = bp + away * 12.0
	me.velocity = -away * 2.0
	if not ai_s.call("_beaten_to", slow, b):
		_fail("a bot ignored its human teammate walking to a free beacon ahead of it")
		return
	me.velocity = Vector3.ZERO
	if ai_s.call("_beaten_to", slow, b):
		_fail("a standing human teammate counted as heading for the beacon")
		return
	me.global_position = bp + away * 80.0
	# defender: watch the team's beacon from off the ring; a wall charge ready -> hold the ring
	b.set("owner_team", team)
	ai_s.set("role", "defender")
	if ai_s.call("_pick_target_beacon", slow) != b:
		_fail("a defender with a teammate didn't hold its team's beacon")
		return
	if not ai_s.has_method("_beacon_goal"):
		_fail("no beacon goal (a defender walks onto the beacon)")
		return
	slow.set("_ability_charges", {})
	var goal: Vector3 = ai_s.call("_beacon_goal", slow, b)
	if _flat(goal, bp) < 7.0:
		_fail("a defender stands in its own beacon's ring (goal %.1f m from it)" % _flat(goal, bp))
		return
	var off := Vector3(goal.x - bp.x, 0.0, goal.z - bp.z).normalized()
	var q := PhysicsRayQueryParameters3D.create(goal + Vector3(0, 2.0, 0), bp + off * 3.0 + Vector3(0, 1.0, 0))
	q.exclude = slow.get_exclude_rids()
	if not slow.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		_fail("a defender's watch spot has no line of fire onto the ring")
		return
	slow.set("_ability_charges", {"wall": [2, 0.0, 2, 20.0]})
	if _flat(ai_s.call("_beacon_goal", slow, b), bp) > 0.5:
		_fail("an Eiger-style defender with walls ready didn't hold the ring")
		return
	slow.set("_ability_charges", {})
	quick.set("is_dead", true)
	me.set("is_dead", true)
	if ai_s.call("_pick_target_beacon", slow) == b:
		_fail("a lone defender sat on its own beacon (the enemy just takes the rest)")
		return
	quick.set("is_dead", false)
	me.set("is_dead", false)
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
