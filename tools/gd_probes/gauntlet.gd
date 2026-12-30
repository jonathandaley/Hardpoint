extends Node
# T658 probe (user 2026-12-09: "Elite gauntlet is great, have it be maps and modes that favor each elite."):
# every named Elite has its gauntlet ground (a real map, a real mode; a defender's is a death match); a gauntlet match is you on A and
# that Elite alone on B, in its own hangar for the mode, on that map; a win saves it as beaten (a loss
# doesn't); the hangar's FIND MATCH has the ELITE GAUNTLET list with the score.

const BotNames := preload("res://scripts/BotNames.gd")

func _fail(msg: String) -> void:
	push_error("[probe] gauntlet FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	var modes: Array = load("res://scripts/Lobby.gd").MODES.map(func(m): return m[0])
	for pilot in BotNames.ELITE_KIT:
		var g = BotNames.GAUNTLET.get(pilot)
		if not (g is Array) or not ResourceLoader.exists("res://resources/maps/%s.tres" % g[0]) or not modes.has(g[1]):
			_fail("%s has no gauntlet ground (%s)" % [pilot, str(g)])
			return
		# user 2026-12-09: "In a 1v1, defending beacons is a waste of time -- just stay out of range and go
		# capture the others."
		if BotNames.ELITE_KIT[pilot]["personality"]["role"] == "defender" and g[1] != "deathmatch":
			_fail("%s defends, but its 1 v 1 gauntlet ground is %s (beacons: just walk round it)" % [pilot, g[1]])
			return
	Game.profile["gauntlet"] = []
	Game.setup_sp_match("Wraith")
	var m: Dictionary = Game.mp_active_match
	if m["map_path"] != "res://resources/maps/Corvette.tres" or m["mode"] != "beacons" or m.get("gauntlet") != "Wraith":
		_fail("Wraith's match is %s / %s (want Corvette, beacons)" % [m["map_path"], m["mode"]])
		return
	var bots: Array = (m["roster"] as Array).filter(func(e): return int(e["peer_id"]) == 0)
	var me: Array = (m["roster"] as Array).filter(func(e): return int(e["peer_id"]) != 0)
	if bots.size() != 1 or bots[0].get("name") != "Wraith" or int(bots[0].get("difficulty", -1)) != 4 \
			or int(bots[0]["team"]) == int(me[0]["team"]):
		_fail("the gauntlet roster isn't you against Wraith alone: %s" % str(bots.map(func(e): return [e.get("name"), e.get("team")])))
		return
	# T833 (user 2026-12-30: "Wraith's gauntlet makes no sense as a deathmatch.")
	var own_kit: Array = load("res://scripts/Lobby.gd").kit_squad(BotNames.ELITE_KIT["Wraith"]["squad"])
	if (bots[0]["squad"] as Array).map(func(s): return s["mech"]) != own_kit.map(func(s): return s["mech"]):
		_fail("Wraith didn't bring its beacons hangar")
		return
	var t: int = int(me[0]["team"])
	var lost: Dictionary = Game._apply_match_to(Game.profile, t, 1 - t, [], 1)
	if (lost.get("gauntlet", []) as Array).has("Wraith"):
		_fail("a loss marked Wraith beaten")
		return
	Game.profile = Game._apply_match_to(Game.profile, t, t, [], 1)
	if not (Game.profile.get("gauntlet", []) as Array).has("Wraith"):
		_fail("a win didn't mark Wraith beaten")
		return
	Game.setup_sp_match()  # a plain match after it is no gauntlet
	if Game.mp_active_match.get("gauntlet", "") != "":
		_fail("a plain match after a gauntlet one still counts as the gauntlet")
		return
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	var btn := h.find_child("GauntletBtn", true, false) as Button
	if btn == null:
		_fail("FIND MATCH has no ELITE GAUNTLET button")
		return
	btn.pressed.emit()
	await get_tree().process_frame
	var box: Node = h.find_child("GauntletChoices", true, false)
	if box == null or box.find_children("G_*", "Button", true, false).size() != BotNames.GAUNTLET.size():
		_fail("the gauntlet list doesn't show every Elite")
		return
	var head: String = (box.get_node("Head") as Label).text
	if not head.contains("1 / %d" % BotNames.GAUNTLET.size()):
		_fail("the gauntlet heading reads \"%s\" (want 1 beaten)" % head)
		return
	print("[probe] gauntlet done")
	get_tree().quit(0)
