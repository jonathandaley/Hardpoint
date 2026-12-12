extends Node
# T715 probe (handoff s8; user: decoration only): an Eiger WALL rising throws dust and chunks of the floor
# (WallRubble, one MultiMesh) that settle near its base within a few s and stay; it shudders while it rises
# and stops after; sinking shakes a few more loose; the wall still blocks like before (wall probes).

func _fail(msg: String) -> void:
	push_error("[probe] wall_debris: " + msg)

func _ready() -> void:
	var md: Resource = load("res://resources/mechs/Eiger.tres")
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = [md.resource_path]
	Game.loadout["team_size"] = 1
	Game.settings["casings_long"] = true
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 90:
		await get_tree().physics_frame
	var m: Node = arena.get("player_mech")
	m.invincible = true
	var fx: Node = VFX.call("_fx")
	var puffs0: int = fx.puffs() if fx != null else 0
	m.call("_raise_wall", 8.0)
	await get_tree().process_frame
	var walls: Array = m.get("walls")
	if walls.is_empty():
		_fail("the Eiger raised no wall")
		get_tree().quit(0)
		return
	var w: Node3D = walls[0]
	var rubble: Node = get_tree().current_scene.get_node_or_null("WallRubble")
	if rubble == null:
		_fail("no WallRubble after the wall rose")
		get_tree().quit(0)
		return
	var thrown: int = rubble.used()
	if thrown < 4:
		_fail("the rising wall threw %d chunks (want several)" % thrown)
	if fx == null or fx.puffs() <= puffs0:
		_fail("no dust as the wall rose")
	var shook := 0.0
	for i in 10:
		await get_tree().process_frame
		shook = maxf(shook, absf((w.get_node("Vis") as Node3D).position.x))
	if shook <= 0.0:
		_fail("the wall didn't shudder as it rose")
	var t0 := Time.get_ticks_msec()
	while rubble.airborne() > 0 and Time.get_ticks_msec() - t0 < 6000:
		await get_tree().process_frame
	if rubble.airborne() > 0:
		_fail("%d chunks still moving 6 s on" % rubble.airborne())
	if absf((w.get_node("Vis") as Node3D).position.x) > 0.0:
		_fail("the wall still shudders after it stood up")
	var far := 0.0
	for i in thrown:
		var p: Vector3 = rubble._pos[i]
		far = maxf(far, Vector2(p.x - w.global_position.x, p.z - w.global_position.z).length())
	if far > 10.0:
		_fail("a chunk landed %.1f m from the wall" % far)
	w.call("sink")
	await get_tree().process_frame
	if rubble.used() <= thrown:
		_fail("sinking shook no rocks loose")
	print("[probe] wall_debris done (%d chunks up, %d down, out to %.1f m, shudder %.3f m)" % [thrown, rubble.used() - thrown, far, shook])
	get_tree().quit(0)
