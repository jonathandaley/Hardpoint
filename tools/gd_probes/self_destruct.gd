extends Node
# T278 probe (HUMAN_FOUND 2026-11-05: "Self destruct option in esc menu, just kill the current
# mech"): Esc -> SELF DESTRUCT closes the menu (and unpauses SP), our mech dies a normal death
# (a life spent, the mech picker follows); a self-destruct request from another peer can only
# ever kill that peer's own mech.
# T584 (HUMAN_FOUND 2026-11-28: "Death animation only shows on self-destruct if it's your first robot."):
# the death shows -- explosion, the escape pod, the camera riding it -- on the first AND the second
# squad mech's self-destruct, the second one hurt first (user: "Might be only before taking damage.").
# T770: the first one anchored behind a full energy shield.

## The death's show right after `me` died: [explosion pieces in the FX pool, a pod, the ride camera current].
func _death_show(arena: Node, me: Node, fx0: int) -> Array:
	var fx: Node = VFX._fx()
	var pieces: int = (fx.call("spheres").size() if fx != null else 0) - fx0
	var pod = me.get("ejected_pod")
	var cam_on := false
	for i in 10:
		await get_tree().process_frame
		var rc = arena.get("_ride_cam")
		cam_on = cam_on or (rc != null and is_instance_valid(rc) and (rc as Camera3D).current)
	return [pieces, pod != null and is_instance_valid(pod), cam_on]

func _fail(msg: String) -> void:
	push_error("[probe] self_destruct FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 20:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	var others: Array = []
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			if m != me:
				others.append(m)
	# someone else's request (pid 99) kills nobody -- not us, not a bot
	arena.call("_self_destruct", 99)
	if me.get("is_dead") or others.any(func(m): return m.get("is_dead")):
		_fail("a stranger's self-destruct killed a mech")
		return
	# T770 (HUMAN_FOUND 2026-12-15: "Denali while anchored doesn't self destruct."): planted (half damage in) with a
	# full energy shield, at full health -- self-destruct still kills it
	me.set("anchored", true)
	me.call("configure_energy_shield", true, 400.0, 0.0, 5.0)
	var lives0: int = arena.get("_player").get("lives")
	arena.call("_toggle_pause")
	var btn := arena.get("pause_menu").find_child("SelfDestructButton", true, false) as Button
	if btn == null:
		_fail("no SELF DESTRUCT in the pause menu")
		return
	var fx: Node = VFX._fx()
	var fx0: int = fx.call("spheres").size() if fx != null else 0
	btn.pressed.emit()
	await get_tree().process_frame
	var show1: Array = await _death_show(arena, me, fx0)
	if arena.get("pause_menu").visible or get_tree().paused:
		_fail("the pause menu stayed open / the game stayed paused")
		return
	if not me.get("is_dead"):
		_fail("SELF DESTRUCT didn't kill our mech")
		return
	var t0 := Time.get_ticks_msec()
	var picker = null
	while Time.get_ticks_msec() - t0 < 6000 and not (picker != null and is_instance_valid(picker)):  # T465: wait-until deadlines generous (exit on the event; a loaded machine runs fewer ticks a second)
		await get_tree().process_frame
		picker = arena.get("hud").get("_squad_picker")
	if not (picker != null and is_instance_valid(picker)) or int(arena.get("_player").get("lives")) != lives0 - 1:
		_fail("not a normal death (picker %s, lives %d -> %d)" % [picker != null, lives0, int(arena.get("_player").get("lives"))])
		return
	# T584: the next squad mech, self-destructed the same way
	arena.get("hud").squad_slot_selected.emit(1)
	arena.get("hud").spawn_selected.emit(0)
	var me2: Node = null
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 6000:
		await get_tree().process_frame
		var pm = arena.get("player_mech")
		if pm != null and is_instance_valid(pm) and pm != me and not pm.get("is_dead"):
			me2 = pm
			break
	if me2 == null:
		_fail("setup: no second squad mech after the pick")
		return
	for i in 30:
		await get_tree().physics_frame
	# user: "it doesn't always go on the first one, either. Might be only before taking damage."
	me2.call("request_damage", 10.0, null)
	for i in 30:
		await get_tree().physics_frame
	arena.call("_toggle_pause")
	fx0 = fx.call("spheres").size() if fx != null else 0
	btn.pressed.emit()
	await get_tree().process_frame
	if not me2.get("is_dead"):
		_fail("SELF DESTRUCT didn't kill the second squad mech")
		return
	var show2: Array = await _death_show(arena, me2, fx0)
	for c in [[show1, "first"], [show2, "second"]]:
		var s: Array = c[0]
		if int(s[0]) < 10 or not s[1] or not s[2]:
			_fail("the %s squad mech's self-destruct: explosion pieces %d, pod %s, ride camera %s (first: %s)" % [
				c[1], s[0], s[1], s[2], show1])
			return
	print("[probe] self_destruct done (death shown on the first and second squad mech: %s / %s)" % [show1, show2])
	get_tree().quit(0)
