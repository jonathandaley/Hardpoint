extends Node
# T751 probe (user 2026-12-14: "Before spawning, should not spectate a teammate who spawned first. Instead, have the
# minimap be on a background of shifting stars."): SP, team of 3 (two live bot mates). The player's mech dies with
# lives left: the camera never goes to a teammate (no spectator camera, no SPECTATING label) through the pod ride
# and the pickers, TAB does nothing; the spawn picker draws a full-screen starfield under the map and over the world.

func _fail(msg: String) -> void:
	push_error("[probe] spawn_stars FAIL: " + msg)
	get_tree().quit(1)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _spectating(arena: Node, hud: Node) -> String:
	var sc = arena.get("_spec_cam")
	if sc != null and is_instance_valid(sc) and (sc as Camera3D).current:
		return "the spectator camera is live"
	var lbl = hud.get("_spectate_label")
	if lbl != null and is_instance_valid(lbl) and (lbl as Label).visible:
		return "SPECTATING label shown"
	return ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	var hud: Node = arena.get("hud")
	if arena.get("_start_pick_open"):
		hud.squad_slot_selected.emit(0)
		await get_tree().process_frame
		hud.spawn_selected.emit(0)
	await _frames(30)
	var me: Node3D = arena.get("player_mech")
	if int(arena.get("_player").get("lives")) < 2:
		_fail("want 2+ lives, have %d" % int(arena.get("_player").get("lives")))
		return
	me.take_damage(1e9)
	for i in 120:  # the pod ride (0.75 s) and on into the mech picker
		await get_tree().physics_frame
		var why := _spectating(arena, hud)
		if why != "":
			_fail("waiting to spawn, %s (frame %d)" % [why, i])
			return
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	arena._input(tab)
	await _frames(5)
	if _spectating(arena, hud) != "":
		_fail("TAB while waiting to spawn spectates a teammate")
		return
	if hud.get("_squad_picker") == null:
		_fail("no mech picker after the death")
		return
	hud.squad_slot_selected.emit(1)
	await _frames(5)
	var stars: Control = null
	for n in hud.get("_spawn_ui"):
		if is_instance_valid(n) and String(n.name) == "SpawnStars":
			stars = n
	if stars == null:
		_fail("the spawn picker has no starfield")
		return
	var mm: Control = hud.get("minimap")
	var vp := get_viewport().get_visible_rect().size
	if stars.size.x < vp.x - 1.0 or stars.size.y < vp.y - 1.0:
		_fail("starfield not full screen (%s of %s)" % [stars.size, vp])
		return
	if mm.z_index <= stars.z_index:
		_fail("the minimap is under the starfield")
		return
	if _spectating(arena, hud) != "":
		_fail("spawn picker open, still %s" % _spectating(arena, hud))
		return
	hud.spawn_selected.emit(0)
	await _frames(30)
	for n in hud.get("_spawn_ui"):
		if is_instance_valid(n):
			_fail("spawn picker left behind after spawning")
			return
	if mm.z_index != 0:
		_fail("minimap z not restored after the pick")
		return
	print("[probe] spawn_stars done")
	get_tree().quit(0)
