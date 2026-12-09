extends Node
# T661 probe (user 2026-12-09, spare-usage plan item 4: career stats in the hangar): a match's server stats
# entry carries the pilot's deaths and the mechs it flew; folding two matches into the profile adds them up
# (kills, deaths, damage, beacons, healed, best match, lives per mech -> favorite); the PILOT tab's CAREER
# button shows the numbers inside the 640x360 screen.

func _fail(msg: String) -> void:
	push_error("[probe] career_stats FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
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
	var pid := multiplayer.get_unique_id()
	var mine: Array = (arena.call("_build_mp_stats") as Array).filter(func(e): return int(e.get("peer_id", -1)) == pid)
	var mech_name := String(me.get_meta("spawn", [""])[0]).get_file().get_basename()
	if mine.is_empty() or not mine[0].has("deaths") or not (mine[0].get("mechs", []) as Array).has(mech_name):
		_fail("the match stats don't carry this pilot's deaths and mechs (%s, flying %s)" % [str(mine), mech_name])
		return
	var t: int = int(me.get("team"))
	var e1 := {"peer_id": pid, "team": t, "kills": 4, "deaths": 2, "dealt": 1500.0, "captures": 3, "healed": 100.0, "mechs": ["Pegasus", "Pegasus", "Hornet"]}
	var e2 := {"peer_id": pid, "team": t, "kills": 7, "deaths": 1, "dealt": 2000.0, "captures": 0, "healed": 0.0, "mechs": ["Hornet"]}
	var prof: Dictionary = Game._apply_match_to({"elo": 1000}, t, t, [e1], pid)
	Game.profile = Game._apply_match_to(prof, t, 1 - t, [e2], pid)
	var c: Dictionary = Game.profile.get("career", {})
	var want := {"matches": 2, "kills": 11, "deaths": 3, "captures": 3, "best_kills": 7}
	for k in want:
		if int(c.get(k, -1)) != int(want[k]):
			_fail("career %s = %s after two matches, want %d" % [k, str(c.get(k)), want[k]])
			return
	if roundi(float(c.get("dealt", 0.0))) != 3500 or int((c.get("lives", {}) as Dictionary).get("Pegasus", 0)) != 2:
		_fail("career damage / lives wrong: %s" % str(c))
		return
	# T670: a tutorial drill's match result is no career
	var tut := Node.new()
	tut.add_to_group("tutorial")
	add_child(tut)
	var drilled: Dictionary = Game._apply_match_to(Game.profile, t, t, [e1], pid)
	tut.queue_free()
	if int((drilled.get("career", {}) as Dictionary).get("matches", 0)) != 2:
		_fail("a tutorial drill's match counted in the career (%d matches)" % int((drilled.get("career", {}) as Dictionary).get("matches", 0)))
		return
	var txt: String = load("res://scripts/Hangar.gd").career_text(Game.profile)
	for w in ["KILLS 11", "DEATHS 3", "K/D 3.67", "DAMAGE 3500", "BEACONS 3", "BEST MATCH 7 KILLS", "FAVORITE MECH PEGASUS (2 LIVES)", "WINS 1", "LOSSES 1"]:
		if not txt.contains(w):
			_fail("the CAREER box lacks \"%s\":\n%s" % [w, txt])
			return
	arena.queue_free()
	await get_tree().process_frame
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child(h)
	for i in 3:
		await get_tree().process_frame
	h.call("_show_tab", 1)
	await get_tree().process_frame
	var btn := h.find_child("CareerBtn", true, false) as Button
	if btn == null:
		_fail("the PILOT tab has no CAREER button")
		return
	btn.pressed.emit()
	await get_tree().process_frame
	var box := h.find_child("CareerBox", true, false) as Label
	if box == null or not box.text.contains("KILLS 11"):
		_fail("CAREER didn't open the box with the numbers")
		return
	var r := box.get_global_rect()
	if r.position.x < 0.0 or r.position.y < 0.0 or r.end.x > 640.5 or r.end.y > 360.5:
		_fail("the CAREER box runs off the 640x360 screen (%s)" % r)
		return
	print("[probe] career_stats done")
	get_tree().quit(0)
