extends Node
# T753 probe (user 2026-12-14: "Animate the start of match with a frigate flying through space, the hangar door
# opening, and the mech selector being the visual (basically just changing the background in the mech picker)." +
# asked: respawns show the hangar, no fly-in): the loading screen has the frigate cruising (it moves); the match's
# first mech picker sits over the hangar bay with its door opening (closed -> open), the next picker over the bay
# with the door already open; GRAPHICS > CINEMATICS off: neither scene is built.

func _fail(msg: String) -> void:
	push_error("[probe] frigate_view FAIL: " + msg)
	get_tree().quit(1)

func _find_view(n: Node) -> Node:
	var found := n.find_children("FrigateView", "", true, false)
	return found[0] if not found.is_empty() else null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings["cinematics"] = true
	await get_tree().process_frame  # the root is still setting up its children
	# 1. the loading screen: the frigate, moving
	var ls: Node = load("res://scripts/LoadingScreen.gd").new()
	get_tree().root.add_child(ls)
	await get_tree().process_frame
	var fly := _find_view(ls)
	if fly == null or fly.get("view") != "fly":
		_fail("no frigate behind the loading bar")
		return
	var ship: Node3D = fly.find_child("Frigate", true, false)
	if ship == null or ship.find_children("*", "MeshInstance3D", true, false).size() < 10:
		_fail("no frigate model (want 10+ parts)")
		return
	var at := ship.global_position
	for i in 20:
		await get_tree().process_frame
	if ship.global_position.distance_to(at) < 0.5:
		_fail("the frigate isn't flying")
		return
	ls.queue_free()
	Game.settings["cinematics"] = false
	ls = load("res://scripts/LoadingScreen.gd").new()
	get_tree().root.add_child(ls)
	await get_tree().process_frame
	if _find_view(ls) != null:
		_fail("CINEMATICS off, the loading screen still built the frigate")
		return
	ls.queue_free()
	Game.settings["cinematics"] = true
	# 2. the match: the start picker over the hangar, door opening; the next picker door already open
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	var hud: Node = arena.get("hud")
	if not arena.get("_start_pick_open"):
		_fail("no start pick (squad of 1?) -- setup")
		return
	var pick: Node = hud.get("_squad_picker")
	var hangar := _find_view(pick) if pick != null else null
	if hangar == null or hangar.get("view") != "hangar":
		_fail("the start mech picker isn't over the hangar")
		return
	if float(hangar.call("door_open")) > 0.05:
		_fail("the bay door is already open at the match's first picker (%.2f)" % float(hangar.call("door_open")))
		return
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000 and float(hangar.call("door_open")) < 0.95:  # DOOR_DELAY_S 0.4 + DOOR_OPEN_S 1.6
		await get_tree().process_frame
	if float(hangar.call("door_open")) < 0.95:
		_fail("the bay door didn't open (%.2f)" % float(hangar.call("door_open")))
		return
	hud.squad_slot_selected.emit(0)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	hud.call("show_squad_picker_mp", arena.call("_my_squad"), [true, false], "SELECT NEXT MECH")
	await get_tree().process_frame
	hangar = _find_view(hud.get("_squad_picker"))
	if hangar == null or float(hangar.call("door_open")) < 0.99:
		_fail("a later mech picker: no hangar, or its door not already open")
		return
	Game.settings["cinematics"] = false
	hud.call("show_squad_picker_mp", arena.call("_my_squad"), [true, false], "SELECT NEXT MECH")
	await get_tree().process_frame
	if _find_view(hud.get("_squad_picker")) != null:
		_fail("CINEMATICS off, the mech picker still built the hangar")
		return
	Game.settings["cinematics"] = true
	print("[probe] frigate_view done")
	get_tree().quit(0)
