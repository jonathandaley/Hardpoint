extends Node
# T694 probe (user 2026-12-10: "Camera switches instantly upon last death instead of riding the escape pod."):
# our last squad mech dies (no lives left) -- the camera rides the canister up for the ride (POD_RIDE_S), then
# spectates a live teammate. The ride eases the view onto the canister (it snapped 15 degrees in its first frame).

func _fail(msg: String) -> void:
	push_error("[probe] pod_last_death FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	(arena.get("_player") as Node).set("lives", 0)
	me.set("invincible", false)
	me.call("take_damage", 99999.0, null)
	var ride_s: float = arena.get("POD_RIDE_S")
	var t0 := Time.get_ticks_msec()
	var rode_ms := 0
	var spec_at := -1
	while Time.get_ticks_msec() - t0 < 3000 and spec_at < 0:
		await get_tree().process_frame
		var cam := get_viewport().get_camera_3d()
		var ms := Time.get_ticks_msec() - t0
		if cam != null and String(cam.name) == "PodRideCam":
			rode_ms = ms
		elif cam != null and cam == arena.get("_spec_cam"):
			spec_at = ms
	if rode_ms < int(ride_s * 1000.0) - 150:
		_fail("the camera rode the canister %d ms after our last death (want ~%d)" % [rode_ms, int(ride_s * 1000.0)])
		return
	if spec_at < 0:
		_fail("not spectating a teammate within 3 s of the ride (camera %s)" % get_viewport().get_camera_3d())
		return
	var can := Node3D.new()  # stepped by hand: the first frames after a real death are long ones
	arena.add_child(can)
	var from: Transform3D = (me.get("camera") as Camera3D).global_transform
	can.global_position = from.origin - from.basis.z.normalized() * 5.0 + Vector3.UP * 3.0
	arena.call("_ride_pod", can)
	var ride_cam: Camera3D = arena.get("_ride_cam")
	var snap := 0.0
	for i in 30:
		var fwd := -ride_cam.global_basis.z
		arena.call("_ride_step", 1.0 / 60.0)
		snap = maxf(snap, rad_to_deg(fwd.angle_to(-ride_cam.global_basis.z)))
	if snap > 6.0 or rad_to_deg((-ride_cam.global_basis.z).angle_to(can.global_position - ride_cam.global_position)) > 1.0:
		_fail("the ride's view snapped %.0f deg in one frame, or never got to the canister" % snap)
		return
	print("[probe] pod_last_death done (rode %d ms, then %s)" % [rode_ms, get_viewport().get_camera_3d().name])
	get_tree().quit(0)
