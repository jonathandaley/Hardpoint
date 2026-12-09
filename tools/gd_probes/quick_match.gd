extends Node
# T662 probe (user 2026-12-09, spare-usage plan item 4b: quick match): the pick covers every map and every
# mode; a quick match is set up on its picked map + mode with the SP picker's bots; FIND MATCH has the
# QUICK MATCH button, and the choices stay on the 640x360 screen.

func _fail(msg: String) -> void:
	push_error("[probe] quick_match FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	var lobby: GDScript = load("res://scripts/Lobby.gd")
	var maps := {}
	var modes := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 662
	for i in 400:
		var p: Array = Game.quick_pick(rng)
		maps[p[0]] = true
		modes[p[1]] = true
	if maps.size() != (lobby._MAP_OPTIONS as Array).size() or modes.size() != (lobby.MODES as Array).size():
		_fail("400 quick picks hit %d / %d maps and %d / %d modes" % [maps.size(), (lobby._MAP_OPTIONS as Array).size(), modes.size(), (lobby.MODES as Array).size()])
		return
	Game.loadout["sp_bots"] = [1, 2]
	Game.loadout["map_def"] = load("res://resources/maps/Giza.tres")  # the SP picker's own pick
	Game.setup_sp_match("", ["res://resources/maps/Swamp.tres", "rush"])
	var m: Dictionary = Game.mp_active_match
	var bots: int = (m["roster"] as Array).filter(func(e): return int(e["peer_id"]) == 0).size()
	if m["map_path"] != "res://resources/maps/Swamp.tres" or m["mode"] != "rush" or bots != 3:
		_fail("a quick match on Swamp / rush set up %s / %s with %d bots (want the SP picker's 1 + 2)" % [m["map_path"], m["mode"], bots])
		return
	# T670: the picker's own map comes back for the next plain match
	Game.setup_sp_match()
	if Game.mp_active_match["map_path"] != "res://resources/maps/Giza.tres":
		_fail("after a quick match the next plain match ran on %s, not the SP picker's Giza" % Game.mp_active_match["map_path"])
		return
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	var btn := h.find_child("QuickBtn", true, false) as Button
	if btn == null:
		_fail("FIND MATCH has no QUICK MATCH button")
		return
	h.get_node("FindMatchPanel").visible = true
	await get_tree().process_frame
	var r := (h.get_node("FindMatchPanel/Choices") as Control).get_global_rect()
	if r.end.y > 360.5:
		_fail("the FIND MATCH choices run off the screen (%s)" % r)
		return
	print("[probe] quick_match done")
	get_tree().quit(0)
