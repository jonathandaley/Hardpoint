extends Node
# T577 probe (user 2026-11-28: "Elites trying to sidestep homing rockets doesn't work, as those don't miss. They
# should still try to dodge other bullets." / "Elites should dodge to the limit of what the mechs can do. Chance
# to dodge on lower ones." / "Dodging lasers makes it harder to aim them, so jinking there is still useful."):
# an Elite (no SMARTER ELITES needed) sidesteps a plain rifle round on a collision course, not a homing missile,
# not one it can't outrun; Easy never dodges, Hard dodges at about its chance; a lasered Elite jinks.

func _fail(msg: String) -> void:
	push_error("[probe] ai_dodge FAIL: " + msg)
	get_tree().quit(1)

func _shot(arena: Node, scene: String, at: Vector3, from: Vector3, speed: float) -> Node3D:
	var s: Node3D = load(scene).instantiate()
	s.set("team", 0)
	s.set("speed", speed)
	arena.add_child(s)
	s.set_physics_process(false)
	s.global_position = from
	s.look_at(at)
	return s

func _dodges(ai: Node, bot_m: Node3D) -> bool:
	ai.set("_dodge_t", 0.0)
	ai.call("_check_dodge", bot_m)
	return float(ai.get("_dodge_t")) > 0.0

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.settings["bots_plus"] = false
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 20:
		await get_tree().physics_frame
	var bot_m: Node3D = arena.get("_team_mechs")[1][0]
	var ai: Node = null
	for a in get_tree().get_nodes_in_group("ai_input_sources"):
		if a.get_parent() != null and a.get_parent().get("pawn") == bot_m:
			ai = a
	if ai == null:
		_fail("setup: no AI")
		return
	var bad: Array = []
	var at := bot_m.global_position + Vector3.UP
	# the squad is random: pin the mech's legs (a slow heavy really can't get clear of these rounds)
	bot_m.set("base_walk_speed", 4.0)
	bot_m.set("turn_acceleration", 22.0)
	bot_m.scale = Vector3.ONE
	ai.set("difficulty", 4)
	var rifle := _shot(arena, "res://scenes/weapons/ProjectileGrey.tscn", at, at + Vector3(20, 0, 0), 30.0)
	if not _dodges(ai, bot_m):
		bad.append("an Elite didn't sidestep a rifle round 20 m off on a collision course")
	rifle.free()
	var fast := _shot(arena, "res://scenes/weapons/ProjectileGrey.tscn", at, at + Vector3(20, 0, 0), 4000.0)
	if _dodges(ai, bot_m):
		bad.append("an Elite tried to dodge a round it can't outrun (20 m at 4000 m/s)")
	fast.free()
	var homing := _shot(arena, "res://scenes/weapons/HomingProjectile.tscn", at, at + Vector3(20, 0, 0), 30.0)
	if _dodges(ai, bot_m):
		bad.append("an Elite sidestepped a homing missile (it turns after you)")
	homing.free()
	await get_tree().process_frame
	# tiers: Easy never; Hard about its chance, rolled once per shot
	for c in [[0, 0.0, 0.0], [3, 0.35, 0.75]]:
		ai.set("difficulty", c[0])
		var n := 0
		for i in 200:
			var s := _shot(arena, "res://scenes/weapons/ProjectileGrey.tscn", at, at + Vector3(20, 0, 0), 30.0)
			n += 1 if _dodges(ai, bot_m) else 0
			s.free()
		var f := n / 200.0
		if f < c[1] - 0.001 or f > c[2] + 0.001:
			bad.append("difficulty %d dodged %.0f%% of 200 rounds (want %.0f-%.0f%%)" % [c[0], f * 100.0, c[1] * 100.0, c[2] * 100.0])
	# a laser on an Elite: it jinks (the strafe side changes) while the beam lasts
	ai.set("difficulty", 4)
	var laser: Node = load("res://scenes/weapons/LaserCannonLight.tscn").instantiate()
	arena.add_child(laser)
	var sides := {}
	for i in 60:
		bot_m.emit_signal("damage_event", 1.0, laser)
		await get_tree().physics_frame
		var j: Vector2 = ai.get("_jink_vec")
		if float(ai.get("_jink_t")) > 0.0 and j != Vector2.ZERO:
			sides[signf(j.x) * 10 + signf(j.y)] = true
	if sides.size() < 2:
		bad.append("a lasered Elite didn't jink (strafe sides seen over 1 s: %d)" % sides.size())
	laser.queue_free()
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] ai_dodge done")
	get_tree().quit(0)
