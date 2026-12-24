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
	# T784: the frigate is one mesh, a surface per material (a handful of draws, not a draw per box)
	var ship := fly.find_child("Frigate", true, false) as MeshInstance3D
	if ship == null or ship.mesh == null or ship.mesh.get_surface_count() < 4 or ship.mesh.get_surface_count() > 8:
		_fail("the frigate isn't one merged mesh of 4-8 material surfaces (%s)" % [ship.mesh.get_surface_count() if ship != null and ship.mesh != null else "none"])
		return
	# T782 (user: "The ship should fly from right to left instead of rotating."): it crosses the screen leftward
	var cam := ship.get_viewport().get_camera_3d()
	var x0 := cam.unproject_position(ship.global_position).x
	var cam_at := cam.global_transform
	for i in 20:
		await get_tree().process_frame
	var x1 := cam.unproject_position(ship.global_position).x
	if x1 > x0 - 2.0 or not cam.global_transform.is_equal_approx(cam_at):
		_fail("the frigate isn't crossing right to left under a still camera (screen x %.0f -> %.0f)" % [x0, x1])
		return
	# T788 (user: "the camera zooms in on its flank, then the hangar door opens into the mech picker"): once loaded
	# the camera closes on the bay door, the door opens, and only then does the screen fade away
	ls.set("outro", true)
	ls.call("hold_until", func() -> bool: return true, "")
	var t := 0.0
	var near_door := false
	var opened := false
	var faded := false
	while is_instance_valid(ls) and t < 4.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if not is_instance_valid(ls):
			break
		var door: Vector3 = ship.to_global(fly.get("DOOR_AT"))
		near_door = near_door or cam.global_position.distance_to(door) < 4.0
		opened = opened or float(fly.call("door_open")) >= 1.0
		faded = faded or (ls.get_child(0) as CanvasItem).modulate.a < 0.9
		if t < 0.6 and faded:
			_fail("the loading screen faded before the camera reached the bay door (%.2f s)" % t)
			return
	if not near_door or not opened or not faded or is_instance_valid(ls):
		_fail("loading done: near the door %s, door opened %s, faded %s, screen gone %s (after %.1f s)" % [near_door, opened, faded, not is_instance_valid(ls), t])
		return
	# loaded just as a crossing ends: the ship flies on through the zoom (it began its next pass, 90 m away, mid-zoom)
	fly = load("res://scripts/FrigateView.gd").new("fly")
	get_tree().root.add_child(fly)
	fly.set("_t", float(fly.get("CROSS_S")) - 0.2)
	await get_tree().process_frame
	var fly_cam := fly.get("_cam") as Camera3D
	fly.call("zoom_in")
	var step_max := 0.0
	for i in 60:
		var was := fly_cam.position
		await get_tree().process_frame
		step_max = maxf(step_max, fly_cam.position.distance_to(was))
	fly.queue_free()
	if step_max > 6.0:
		_fail("the zoom on the bay door jumped %.0f m in a frame" % step_max)
		return
	print("[probe] frigate_view: zoom + door + fade, screen gone %.2f s after the load" % t)
	ls = load("res://scripts/LoadingScreen.gd").new()
	get_tree().root.add_child(ls)
	await get_tree().process_frame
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
	# T765 (user 2026-12-15: "make the bay have all five ... The picker should look like the hangar, just not a repair
	# bay and instead in the side of the frigate."): the squad stands in the launch bay (the hangar's bay, no repair
	# dressing), the window's shutter rising on the first picker; a column per bay picks it
	var pick: Node = hud.get("_squad_picker")
	var bay: Node = pick.find_child("LaunchBay", true, false) if pick != null else null
	if bay == null:
		_fail("the start mech picker isn't the launch bay")
		return
	var squad: Array = arena.call("_my_squad")
	var shown := 0
	for i in 5:
		if bay.call("mech_at", i) != null:
			shown += 1
	if shown != squad.size() or shown < 2:
		_fail("the launch bay shows %d mechs for a squad of %d" % [shown, squad.size()])
		return
	var hb: Node = bay.find_child("HangarBay", true, false)
	if hb == null or not hb.get("launch") or hb.find_children("Cables", "", true, false).size() > 0:
		_fail("the launch bay isn't the hangar's bay without its repair dressing")
		return
	if float(bay.call("shutter_open")) > 0.05:
		_fail("the window is already open at the match's first picker (%.2f)" % float(bay.call("shutter_open")))
		return
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000 and float(bay.call("shutter_open")) < 0.95:
		await get_tree().process_frame
	if float(bay.call("shutter_open")) < 0.95:
		_fail("the window's shutter didn't open (%.2f)" % float(bay.call("shutter_open")))
		return
	var picked := [-1]
	hud.squad_slot_selected.connect(func(i: int) -> void: picked[0] = i)
	(pick.find_child("Card1", true, false).find_child("Pick", true, false) as Button).pressed.emit()
	if picked[0] != 1:
		_fail("bay 1's column picked slot %d" % picked[0])
		return
	hud.squad_slot_selected.emit(0)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	hud.call("show_squad_picker_mp", squad, [true, false], "SELECT NEXT MECH")
	await get_tree().process_frame
	bay = hud.get("_squad_picker").find_child("LaunchBay", true, false)
	if bay == null or float(bay.call("shutter_open")) < 0.99:
		_fail("a later mech picker: no launch bay, or its window not already open")
		return
	if bay.call("mech_at", 0) != null or bay.call("mech_at", 1) == null:
		_fail("a later picker: the spent slot's bay isn't empty, or the next one is")
		return
	Game.settings["cinematics"] = false
	hud.call("show_squad_picker_mp", squad, [true, false], "SELECT NEXT MECH")
	await get_tree().process_frame
	if hud.get("_squad_picker").find_child("LaunchBay", true, false) != null:
		_fail("CINEMATICS off, the mech picker still built the hangar")
		return
	Game.settings["cinematics"] = true
	print("[probe] frigate_view done")
	get_tree().quit(0)
