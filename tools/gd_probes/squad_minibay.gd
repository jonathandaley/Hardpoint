extends Node
# T323 probe (HUMAN_FOUND 2026-11-05 late: "The mech picker for matches should look like a
# miniature version of the hangar ... Just enough to see what weapons they have equipped so you
# can tell the difference between mechs with the same name in the squad"): the in-match picker
# shows one card per available mech with a 3D model carrying that slot's weapons -- two Pegasus
# with different guns show different guns -- and a card's button picks that slot.

func _fail(msg: String) -> void:
	push_error("[probe] squad_minibay FAIL: " + msg)
	get_tree().quit(1)

func _guns(card: Node) -> Array:
	var out := []
	for w in card.find_children("*", "", true, false):
		if w.has_method("fire") and w.get("owner_mech") != null:
			out.append(String(w.scene_file_path).get_file())
	out.sort()
	return out

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.loadout["team_size"] = 1
	Game.loadout["sp_bots"] = [0, 1]
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	var peg := "res://resources/mechs/Pegasus.tres"
	var a := ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]
	var b := ["res://scenes/weapons/LaserCannonLight.tscn", "res://scenes/weapons/LaserCannonLight.tscn"]
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) != 0:
			e["squad"] = [{"mech": peg, "weapons": a}, {"mech": peg, "weapons": b}]
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 4:
		await get_tree().process_frame
	var hud: Node = arena.get("hud")
	var row: Node = hud.find_child("MechCards", true, false)
	if row == null:
		_fail("the picker has no mech cards (plain buttons?)")
		return
	# T765: with CINEMATICS on (the default) the cards are the launch bay's columns -- the mechs stand in the bay
	var bay: Node = hud.get("_squad_picker").find_child("LaunchBay", true, false)
	if bay == null:
		_fail("the picker isn't the launch bay (CINEMATICS on)")
		return
	# T783 (user 2026-12-16: "Resolution in the new hangar mech picker dropped."): the bay renders at the window's pixels,
	# not the 640x360 canvas (a 1280x720 window here)
	get_tree().root.size = Vector2i(1280, 720)
	await get_tree().process_frame
	var px: Vector2i = (bay.get_child(0) as SubViewport).size
	if px.x < 1270 or px.y < 710:
		_fail("the launch bay renders at %s, not the 1280x720 window" % px)
		return
	var cards: Array = row.get_children().filter(func(c: Node) -> bool: return String(c.name).begins_with("Card"))
	if cards.size() != 2:
		_fail("%d cards for a 2-mech squad" % cards.size())
		return
	var g0 := _guns(bay.call("mech_at", 0))
	var g1 := _guns(bay.call("mech_at", 1))
	if g0.is_empty() or g1.is_empty():
		_fail("a bay's mech shows no weapons (%s / %s)" % [g0, g1])
		return
	if g0 == g1:
		_fail("two Pegasus with different guns look the same (%s)" % [g0])
		return
	if not g0.has("RifleLight.tscn") or not g1.has("LaserCannonLight.tscn"):
		_fail("bays carry %s / %s, not their slots' weapons" % [g0, g1])
		return
	# T641: a display mech stays out of physics -- Jolt builds a whole physics system (~34 MB) for any world a
	# body joins
	for co in bay.find_children("*", "CollisionObject3D", true, false):
		var rid: RID = (co as CollisionObject3D).get_rid()
		var sp: RID = PhysicsServer3D.area_get_space(rid) if co is Area3D else PhysicsServer3D.body_get_space(rid)
		if sp.is_valid():
			_fail("the bay's %s joined a physics world (~34 MB of Jolt per world)" % co.name)
			return
	var picked := [-1]
	hud.squad_slot_selected.connect(func(i: int) -> void: picked[0] = i)
	for nb in cards[1].get_children():  # the name button
		if nb is Button and nb.name != "Pick":
			(nb as Button).pressed.emit()
	if picked[0] != 1:
		_fail("card 1's button picked slot %d" % picked[0])
		return
	# T344: clicking a mech's picture picks that slot too
	picked[0] = -1
	var pic := cards[0].find_child("Pick", true, false) as Control
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = pic.get_global_rect().get_center()
		ev.global_position = ev.position
		get_viewport().push_input(ev, true)
	if picked[0] != 0:
		_fail("clicking mech 0 in the bay picked slot %d (want 0)" % picked[0])
		return
	print("[probe] squad_minibay done (%s | %s)" % [g0, g1])
	get_tree().quit(0)
