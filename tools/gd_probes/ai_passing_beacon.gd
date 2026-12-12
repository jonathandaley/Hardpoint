extends Node
# T579 probe (user 2026-11-28: "make the smarter tiers grab beacons in passing when they're doing something
# else."): a Medium bot heading for a far beacon with a neutral one 3 m off its way takes the near one in
# passing; a Normal bot doesn't; nor does a Medium bot when that beacon is already its team's or an enemy
# stands near it (T693: within PASS_FOE_M 15 m -- one 22 m off doesn't). Then, in play, the Medium bot really captures it.

func _fail(msg: String) -> void:
	push_error("[probe] ai_passing_beacon FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "beacons"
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
	var foes: Array = arena.get("_team_mechs")[0]
	var ai: Node = null
	for a in get_tree().get_nodes_in_group("ai_input_sources"):
		if a.get_parent() != null and a.get_parent().get("pawn") == bot_m:
			ai = a
	if ai == null:
		_fail("setup: no AI")
		return
	var team: int = ai.get("_own_team")
	var bs: Array = get_tree().get_nodes_in_group("beacons")
	for i in bs.size():
		bs[i].set("owner_team", -1)
		(bs[i] as Node3D).global_position = bot_m.global_position + Vector3(0, 0, 400 + i * 60)
	var near: Node3D = bs[0]
	near.global_position = bot_m.global_position + Vector3(3, 0, -6)
	for i in foes.size():
		(foes[i] as Node3D).global_position = bot_m.global_position + Vector3(200 + 10 * i, 0, 0)
	ai.set("_claimed_beacon", bs[1])
	var bad: Array = []
	ai.set("difficulty", 2)
	if ai.call("_passing_beacon", bot_m, false) != near:
		bad.append("a Medium bot doesn't take the neutral beacon 3 m off its way")
	ai.set("difficulty", 1)
	if ai.call("_passing_beacon", bot_m, false) != null:
		bad.append("a Normal bot detours for a beacon in passing")
	ai.set("difficulty", 2)
	near.set("owner_team", team)
	if ai.call("_passing_beacon", bot_m, false) != null:
		bad.append("a Medium bot detours onto its own team's beacon")
	near.set("owner_team", -1)
	(foes[0] as Node3D).global_position = near.global_position + Vector3(8, 0, 0)
	if ai.call("_passing_beacon", bot_m, false) != null:
		bad.append("a Medium bot detours onto a beacon an enemy stands by")
	# T693: an enemy 22 m off the beacon (Quarry's center: one on the benches above the pit) doesn't call it off
	(foes[0] as Node3D).global_position = near.global_position + Vector3(22, 0, 0)
	if ai.call("_passing_beacon", bot_m, false) != near:
		bad.append("an enemy 22 m from the beacon called the grab off (want only one within %s m)" % str(ai.get("PASS_FOE_M")))
	(foes[0] as Node3D).global_position = bot_m.global_position + Vector3(200, 0, 0)
	# T696: mid-fight with a clear shot it still takes it (it keeps dodging inside the ring)
	ai.set("_has_clear_shot", true)
	if ai.call("_passing_beacon", bot_m, true) != near:
		bad.append("a Medium bot in a fight (clear shot) passes a neutral beacon 3 m off")
	ai.set("_has_clear_shot", false)
	# in play: it walks over and holds it until it turns
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000 and int(near.get("owner_team")) != team:
		await get_tree().physics_frame
	if int(near.get("owner_team")) != team:
		bad.append("the Medium bot didn't capture the beacon in passing in 15 s (bot %.1f m from it)" % [
			Vector2(bot_m.global_position.x - near.global_position.x, bot_m.global_position.z - near.global_position.z).length()])
	# T696 in play: a fight 25 m off (out of PASS_FOE_M) -- it takes the beacon, keeps moving, stays in the ring
	near.set("owner_team", -1)
	near.global_position = bot_m.global_position + Vector3(0, 0, 300)
	var foe: Node3D = foes[0]
	foe.global_position = bot_m.global_position + Vector3(3, 0, -31)
	foe.set_physics_process(false)
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 6000 and not ai.get("_has_clear_shot"):  # engaged first
		await get_tree().physics_frame
	near.global_position = bot_m.global_position + Vector3(3, 0, -6)
	var fight_ticks := 0
	var ticks := 0
	var in_ring := false
	var max_out := 0.0
	var walked := 0.0
	var last := bot_m.global_position
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 12000 and int(near.get("owner_team")) != team:  # until it's taken (then it moves on)
		await get_tree().physics_frame
		ticks += 1
		if ai.get("_has_clear_shot"):
			fight_ticks += 1
		var fl := Vector2(bot_m.global_position.x - near.global_position.x, bot_m.global_position.z - near.global_position.z).length()
		if fl < 4.0:
			in_ring = true
		if in_ring:
			max_out = maxf(max_out, fl)
			walked += Vector2(bot_m.global_position.x - last.x, bot_m.global_position.z - last.z).length()
		last = bot_m.global_position
	if fight_ticks < ticks / 4:
		bad.append("setup: the bot had a clear shot only %d of %d ticks" % [fight_ticks, ticks])
	elif int(near.get("owner_team")) != team:
		bad.append("fighting, the bot didn't take the beacon 6 m off in 12 s (closest %.1f m)" % max_out)
	elif max_out > 7.0:
		bad.append("fighting on the beacon it wandered %.1f m out (the ring is 6 m)" % max_out)
	elif walked < 2.0:
		bad.append("fighting on the beacon it stood still (%.1f m moved): no dodging" % walked)
	else:
		print("[probe] ai_passing_beacon fight: took it in %.1f s, moved %.1f m, furthest %.1f m, clear shot %d / %d ticks" % [(Time.get_ticks_msec() - t0) / 1000.0, walked, max_out, fight_ticks, ticks])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] ai_passing_beacon done")
	get_tree().quit(0)
