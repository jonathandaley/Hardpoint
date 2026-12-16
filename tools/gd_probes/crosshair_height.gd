extends Node
# T761 probe (user 2026-12-15: "Crosshair is too low, right on or inside the top of the mech."): the centered view's
# pivot (Mech._center_pivot_y, cached once) is measured from the mech's visible meshes -- measured while the mech is
# still hidden (staged for the start pick, or riding a drop pod) it found none and cached a pivot at its feet, so
# the crosshair (screen center) sat on the mech's top. After a start pick that kept the mech hidden a while, and
# after a drop pod, the pivot is where a fresh measure of the shown mech puts it.

func _fail(msg: String) -> void:
	push_error("[probe] crosshair_height FAIL: " + msg)
	get_tree().quit(1)

func _pivot_gap(me: Node) -> float:  # cached pivot minus a fresh measure (negative: too low)
	var cached: float = me.call("_center_pivot_y")
	var keep: float = me.get("_center_y")
	me.set("_center_y", -1.0)
	var fresh: float = me.call("_center_pivot_y")
	me.set("_center_y", keep)
	return cached - fresh

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.shoulder = 0.0  # the centered view (T252's default)
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.force_drops = true
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	Game.force_drops = false
	if not arena.get("_start_pick_open"):
		_fail("setup: no start pick")
		return
	for i in 40:  # the pick open a while: the staged mech's camera runs
		await get_tree().process_frame
	var me: Node = arena.get("player_mech")
	arena.get("hud").squad_slot_selected.emit(0)
	await get_tree().process_frame
	arena.get("hud").spawn_selected.emit(0)
	var t0 := Time.get_ticks_msec()
	while me.get_meta("staged", false) and Time.get_ticks_msec() - t0 < 12000:
		await get_tree().process_frame
	for i in 30:
		await get_tree().process_frame
	var gap := _pivot_gap(me)
	if gap < -0.1:
		_fail("the camera pivot is %.2f m below the mech's top clearance (measured while it was hidden)" % -gap)
		return
	print("[probe] crosshair_height done (pivot gap %.2f m)" % gap)
	get_tree().quit(0)
