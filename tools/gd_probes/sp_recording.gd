extends Node
# T828 (user 2026-12-30: "you don't get any data from a match that doesn't finish ... I always just quit out"): RECORD MATCHES
# recorded hosted and joined games only, never single player. Now a single-player match records too, and one quit
# from the pause menu halfway keeps what was played, shots and scope zoom included; paused time isn't written.
# T832: a dead mech is written for a second more, not for the rest of the match (they were 78% of a recording).

var _killed := ""

func _lines(path: String) -> Array:
	return Array(FileAccess.get_file_as_string(path).split("\n", false)).map(func(l): return JSON.parse_string(l))

func _play(on: bool) -> String:
	Game.settings["record_matches"] = on
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	for i in 3:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 60:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	me.set("scope_zoom", 2.0)
	me.call("fire_weapon", 0)
	for i in 5:
		await get_tree().physics_frame
	get_tree().paused = true
	for i in 90:
		await get_tree().physics_frame
	get_tree().paused = false
	var foe: Node = get_tree().get_nodes_in_group("mechs").filter(func(m): return m != me)[0]
	_killed = foe.name
	foe.set_meta("staged", false)
	foe.call("take_damage", 1e6)
	for i in 150:
		await get_tree().physics_frame
	if not foe.get("is_dead"):
		push_error("[probe] sp_recording FAIL: the test kill didn't kill")
	var dir: String = Game._sync_dir if Game._recording else ""
	arena.queue_free()  # what the pause menu's QUIT comes to: the arena goes, the match unfinished
	for i in 3:
		await get_tree().process_frame
	return dir

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var bad: Array[String] = []
	if await _play(false) != "":
		bad.append("recorded with RECORD MATCHES off")
	var dir := await _play(true)
	if dir == "":
		bad.append("a single-player match isn't recorded")
	else:
		if Game._recording or Game.sync_logging_enabled:
			bad.append("still recording after the match was quit")
		var rows := _lines(dir.path_join("server.jsonl"))
		var fired := _lines(dir.path_join("server.events.jsonl")).filter(func(e): return e is Dictionary and e.get("type") == "fired" and e["payload"].get("zoom", 1.0) > 1.9)
		var ticks := {}
		for r in rows:
			if r is Dictionary:
				ticks[r["tick"]] = true
			else:
				bad.append("a torn line")
		if ticks.size() < 190 or ticks.size() > 240:
			bad.append("%d ticks written (215 played, 90 more paused)" % ticks.size())
		var dead := rows.filter(func(r): return r is Dictionary and r["mech_id"] == _killed and float(r["health"]) <= 0.0).size()
		if dead < 30 or dead > 70:
			bad.append("a dead mech has %d rows (want about 60: a second)" % dead)
		if not rows.any(func(r): return r is Dictionary and int(r["owner"]) == 1):
			bad.append("the pilot's own mech isn't in it")
		if fired.is_empty():
			bad.append("the scoped shot isn't in it")
	if not bad.is_empty():
		push_error("[probe] sp_recording FAIL: " + "; ".join(bad))
	print("[probe] sp_recording done")
	get_tree().quit(1 if not bad.is_empty() else 0)
