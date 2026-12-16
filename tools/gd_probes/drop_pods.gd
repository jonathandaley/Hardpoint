extends Node
# T754 probe (user 2026-12-14: drop pods -- "the mech getting closed into a pod, dropping out a retina door in the
# floor, then camera switches to riding the mech down through the atmosphere and impacting into the ground, pod
# splitting open, with sound pitch and camera shake proportional to mech health. The shake can be a lot for the
# person, but any around should only get very minor version." + asked: full at match start, short on respawns, never
# skippable, the same for everyone; others see the pod; no impact damage). SP with the drop seam on:
#  - match start: the bots drop at once (staged, a pod each); the player's first mech waits for its pick, then drops
#    the full way: its own pod with a ride camera live and the frigate bay overlay first; out of play till ~8 s
#    after the pick, then in play with its own camera back;
#  - the pod lands before the end and its pilot's camera shakes hard; a pod landing near someone else shakes them
#    only a little;
#  - a respawn drops the short way: in play ~3 s after the pick.

const DropPod := preload("res://scripts/DropPod.gd")

func _fail(msg: String) -> void:
	push_error("[probe] drop_pods FAIL: " + msg)
	get_tree().quit(1)

## Process time until `cond` holds (or `limit` s); returns the time it took (-1: never).
func _until(cond: Callable, limit: float) -> float:
	var t := 0.0
	while t < limit:
		await get_tree().process_frame
		t += get_process_delta_time()
		if cond.call():
			return t
	return -1.0

func _pod_of(arena: Node, m: Node) -> Node:  # its newest pod (an older one lingers a moment after landing)
	var kids := arena.get_children()
	kids.reverse()
	for c in kids:
		if c.get_script() == DropPod and c.get("mech") == m and not c.is_queued_for_deletion():
			return c
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.force_drops = true
	Game.settings["cinematics"] = true
	Game.settings["camera_shake"] = true
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	Game.force_drops = false
	if not arena.get("drops"):
		_fail("the drop seam didn't arm this arena's drops")
		return
	var me: Node3D = arena.get("player_mech")
	var team := int(me.get("team"))
	var bot: Node3D = null
	for m in arena.get("_team_mechs")[1 - team]:
		bot = m
	if not bot.get_meta("dropping", false) or not bot.get_meta("staged", false) or _pod_of(arena, bot) == null:
		_fail("a bot's first mech isn't dropping in at the start")
		return
	if not arena.get("_start_pick_open"):
		_fail("no start pick (setup)")
		return
	if me.get_meta("dropping", false):
		_fail("the player's first mech dropped before its pick")
		return
	var hud: Node = arena.get("hud")
	hud.squad_slot_selected.emit(0)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	var started := await _until(func() -> bool: return me.get_meta("dropping", false), 2.0)
	if started < 0.0:
		_fail("keeping the first mech didn't start its drop")
		return
	var pod: Node = _pod_of(arena, me)
	if pod == null or not pod.get("local") or not pod.get("full"):
		_fail("no full, own drop pod for the player")
		return
	if get_viewport().get_camera_3d() == null or get_viewport().get_camera_3d().get_parent() != pod:
		_fail("the player's view isn't riding its pod")
		return
	var bay: Node = pod.find_child("DropBay", true, false)
	if bay == null:
		_fail("no frigate bay (pod closing, hatch) before the fall")
		return
	# T765 (user: "make the bay have all five, then whichever you pick gets enclosed and dropped"): the squad's bay,
	# the picked slot's pod launching
	await get_tree().process_frame
	if int(bay.get("_launch_i")) != 0 or bay.call("mech_at", 0) == null:
		_fail("the launch bay isn't dropping the picked slot (bay %d)" % int(bay.get("_launch_i")))
		return
	var peak := 0.0
	var fell_checked := false
	var bay_faded := false
	var cam_before := Transform3D()
	var t_land := 0.0
	var t_impact := -1.0
	var t := 0.0
	while t < 10.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if is_instance_valid(pod):
			peak = maxf(peak, float(pod.call("rider_shake")))
			var stars := pod.find_child("DropBayStars", true, false) as CanvasItem
			if stars != null and stars.visible and stars.modulate.a > 0.05 and stars.modulate.a < 0.95:
				bay_faded = true  # T787: the bay view fades into the ride (it was cut)
			# T781 (user: "Screen streaks as pod is falling don't line up with the falling direction."): mid-fall the
			# re-entry streaks flow from the screen point straight below (the fall), not up the screen
			var heat_r := pod.get("_heat") as ColorRect
			var cam := pod.get("_cam") as Camera3D
			if not fell_checked and heat_r != null and float((heat_r.material as ShaderMaterial).get_shader_parameter("heat")) > 0.3:
				fell_checked = true
				var f = (heat_r.material as ShaderMaterial).get_shader_parameter("focus")
				var want := cam.unproject_position(cam.global_position + Vector3.DOWN * 500.0) / cam.get_viewport().get_visible_rect().size
				if not f is Vector2 or (f as Vector2).distance_to(want) > 0.03 or want.distance_to(Vector2(0.5, 0.5)) < 0.05:
					_fail("re-entry streaks don't flow from the fall direction (focus %s, the fall at %s on screen)" % [f, want])
					return
			if t < 4.5 and pod.call("landed"):
				_fail("the pod landed early (%.1f s)" % t)
				return
			if t_impact < 0.0 and pod.call("landed"):
				t_impact = t
		if not me.get_meta("staged", false):
			t_land = t
			break
		cam_before = get_viewport().get_camera_3d().global_transform  # (the frame before it comes into play)
		if t > 1.0 and me.get_meta("staged", false) == false:
			break
	if t_land < 5.0 or t_land > 6.1:  # T765: "Both of those animations are a bit too long." (was ~8)
		_fail("the player's mech came into play %.2f s after its pick (want ~5.5)" % t_land)
		return
	if t_impact < 0.0 or t_land - t_impact > 0.4:  # T755: "Time from impact to control should be very short"
		_fail("%.2f s from impact to control (want <= 0.4)" % (t_land - t_impact))
		return
	if float(me.get("_shake_intensity")) <= 0.0:
		_fail("the impact shake stopped when control came back")
		return
	if float(me.get("_shake_len")) > 0.45:  # T785 ("Camera shake from drop pod should fall off faster.")
		_fail("the impact shake lasts %.2f s (want <= 0.4)" % float(me.get("_shake_len")))
		return
	if peak < DropPod.RIDER_SHAKE_MIN * 0.9:
		_fail("its pilot's camera hardly shook on impact (%.3f)" % peak)
		return
	if not bay_faded:
		_fail("the launch bay view cut to the ride (no fade)")
		return
	# T787 (user: "make the camera transition from pod to mech smoother -- it currently jumps"): the view glides from the
	# pod's camera into the mech's -- no frame moves it more than a step -- then the mech's camera is the one on screen
	var last := cam_before.origin
	var last_fwd := -cam_before.basis.z
	var worst := 0.0
	var worst_deg := 0.0
	var waited := 0.0
	while waited < DropPod.HANDOVER_S + 0.3:
		await get_tree().process_frame
		waited += get_process_delta_time()
		var now := get_viewport().get_camera_3d().global_position
		worst = maxf(worst, now.distance_to(last))
		var fwd := -get_viewport().get_camera_3d().global_basis.z
		worst_deg = maxf(worst_deg, rad_to_deg(fwd.angle_to(last_fwd)))
		last = now
		last_fwd = fwd
	print("[probe] drop_pods handover worst step %.2f m, %.1f deg" % [worst, worst_deg])
	if worst > 1.5:
		_fail("the view jumped %.1f m in one frame going from the pod to the mech" % worst)
		return
	if get_viewport().get_camera_3d() != me.get("camera"):
		_fail("the camera stayed on the pod after landing")
		return
	# T766 (user 2026-12-15: "Pod fragments move with the mech."): the open pod stays where it landed as the mech walks off
	if is_instance_valid(pod) and pod.call("landed"):
		var body: Node3D = pod.get("_body")
		var at := body.global_position
		me.global_position += Vector3(6, 0, 0)
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(pod) and body.global_position.distance_to(at) > 0.05:
			_fail("the opened pod followed the mech (%.1f m)" % body.global_position.distance_to(at))
			return
	else:
		_fail("setup: the pod was gone right after landing")
		return
	# a pod landing near someone else: a small shake only
	await get_tree().create_timer(1.0).timeout
	me.set("_shake_timer", 0.0)
	me.set("_shake_intensity", 0.0)
	var mate: Node3D = (arena.get("_team_mechs")[team] as Array).filter(func(m): return m != me)[0]
	mate.global_position = me.global_position + Vector3(10, 0, 0)
	arena.call("_begin_drop", mate, arena.DROP_RESPAWN_S)
	var near_pod: Node = _pod_of(arena, mate)
	await _until(func() -> bool: return not is_instance_valid(near_pod) or near_pod.call("landed"), 5.0)
	await get_tree().process_frame
	var near_shake := float(me.get("_shake_intensity"))
	if near_shake <= 0.0:
		_fail("a pod landing 10 m away didn't shake the player at all")
		return
	if near_shake > DropPod.NEAR_SHAKE * 0.6:  # T785: ~10 m off, it has faded to about half (squared distance falloff)
		_fail("a pod landing nearby shook the player hard (%.4f)" % near_shake)
		return
	await _until(func() -> bool: return not mate.get_meta("dropping", false), 3.0)
	# a respawn: the short drop
	me.call("_apply_damage", 1e9)
	await _until(func() -> bool: return hud.get("_squad_picker") != null, 3.0)
	hud.squad_slot_selected.emit(1)
	await get_tree().process_frame
	hud.spawn_selected.emit(0)
	var nm: Node3D = null
	await _until(func() -> bool: return arena.get("player_mech") != me, 2.0)
	nm = arena.get("player_mech")
	if nm == me or not nm.get_meta("dropping", false):
		_fail("the respawned mech didn't drop in")
		return
	var rp: Node = _pod_of(arena, nm)
	if rp == null or rp.get("full"):
		_fail("a respawn got the full drop (want the short one)")
		return
	var t_in := await _until(func() -> bool: return not nm.get_meta("staged", false), 6.0)
	if t_in < 2.6 or t_in > 3.6:
		_fail("the respawned mech came into play after %.2f s (want ~3)" % t_in)
		return
	if not fell_checked:
		_fail("never saw the hot middle of the fall (re-entry heat > 0.3)")
		return
	print("[probe] drop_pods done (impact->control %.2f s, start %.2f s, respawn %.2f s, rider shake %.3f, nearby %.4f)" % [t_land - t_impact, t_land, t_in, peak, near_shake])
	get_tree().quit(0)
