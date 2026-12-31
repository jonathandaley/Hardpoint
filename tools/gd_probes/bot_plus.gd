extends Node
# T520(e) probe -- BOTS+ (Elite bots only; T688: always on, the SMARTER ELITES setting gone): T834: Hard too, it's the old Elite; Skilled no; (dodging: probe ai_dodge); between two neutral beacons
# the nearer one with 3 enemies on it and nobody of ours headed there loses to the free one (without
# Bots+ the nearer one wins). T840: guards count however many mates are on the way, and an unseen enemy doesn't pull a
# bot off its way to a free beacon.

func _fail(msg: String) -> void:
	push_error("[probe] bot_plus FAIL: " + msg)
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
	var bad: Array = []
	ai.set("difficulty", 2)
	if ai.call("_plus"):
		bad.append("Bots+ on for a Skilled bot")
	for d in [3, 4]:
		ai.set("difficulty", d)
		if not ai.call("_plus"):
			bad.append("Bots+ off at difficulty %d (T688: always on, no setting)" % d)
	if Game.settings.has("bots_plus"):
		bad.append("a bots_plus setting still exists (T688: removed)")
	# dodging moved to probe ai_dodge (T577: every tier by chance, not a Bots+ piece)
	# beacons: b0 30 m off with 3 enemies on it, b1 33 m off and free; the rest far away
	var bs: Array = get_tree().get_nodes_in_group("beacons")
	for i in bs.size():
		bs[i].set("owner_team", -1)
		(bs[i] as Node3D).global_position = bot_m.global_position + Vector3(0, 0, 500 + i * 50)
	(bs[0] as Node3D).global_position = bot_m.global_position + Vector3(30, 0, 0)
	(bs[1] as Node3D).global_position = bot_m.global_position + Vector3(-33, 0, 0)
	for i in 3:
		(foes[i] as Node3D).global_position = (bs[0] as Node3D).global_position + Vector3(0, 0, 3 * i)
	ai.set("role", "attacker")
	ai.set("_claimed_beacon", null)
	var with_plus = ai.call("_pick_target_beacon", bot_m)
	ai.set("difficulty", 2)  # Skilled: no Bots+
	var without = ai.call("_pick_target_beacon", bot_m)
	if without != bs[0]:
		bad.append("setup: without Bots+ the nearer beacon should win (got %s)" % without)
	if with_plus != bs[1]:
		bad.append("Bots+ walked toward the beacon 3 enemies hold (got %s)" % with_plus)
	# T840 (the recorded matches: 23 of 36 Elites died at a guarded beacon while another stood empty): two guards on b0
	# and one mate on his way there -- the guards still count, the free one wins
	ai.set("difficulty", 4)
	ai.set("_claimed_beacon", null)
	(foes[2] as Node3D).global_position = (bs[4] as Node3D).global_position
	var mate = arena.get("_team_mechs")[1][1]
	(mate as Node3D).global_position = (bs[3] as Node3D).global_position  # on his way, not there yet
	(Game.get("_bot_intents") as Dictionary).clear()  # the bots' own from the first ticks
	Game.ai_director_set_intent(mate, bs[0], int(bot_m.get("team")))
	if Game.ai_director_intent_count(bs[0], int(bot_m.get("team"))) != 1:
		bad.append("setup: no mate headed for b0")
	if ai.call("_pick_target_beacon", bot_m) != bs[1]:
		bad.append("with a mate on his way, it walked to the beacon 2 enemies hold past a free one")
	# T840: a target out of sight doesn't pull it off the way to a beacon it can take (free, on the other side)
	ai.set("_target", foes[0])
	ai.set("_has_clear_shot", false)
	var mv: Vector2 = ai.call("_tactical_move", bot_m, true, 30.0, 80.0, null, 1.0, 0.03)
	var ab: Basis = bot_m.call("get_aim_basis")
	var way := (ab.x * mv.x + ab.z * mv.y)
	if way.dot(bot_m.global_position.direction_to((foes[0] as Node3D).global_position)) > 0.3:
		bad.append("chased an unseen enemy instead of taking the free beacon (%s)" % way)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] bot_plus done")
	get_tree().quit(0)
