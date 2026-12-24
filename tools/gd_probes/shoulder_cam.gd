extends Node
# T196 probe (HUMAN_FOUND_ISSUES: "the mech blocks too much of the view while aiming";
# user picked over-the-shoulder): the player's camera sits beside the torso, so the mech
# is left of the crosshair (screen center); V (swap_shoulder) moves it to the other side.
# T802: and on to first person (the guns' mean height), then back to center. The own body is out of sight only while the
# camera is about at the eye (it vanished at once with the camera still 5 m back, and came back around the camera).

func _fail(msg: String) -> void:
	push_error("[probe] shoulder_cam: " + msg)

func _side(m: Node) -> float:  # mech's screen x relative to the crosshair, in viewport widths
	var cam: Camera3D = m.get("camera")
	var w := get_viewport().get_visible_rect().size.x
	return (cam.unproject_position((m.get("torso") as Node3D).global_position) .x - w * 0.5) / w

func _press_v() -> void:
	var ev := InputEventAction.new()
	ev.action = "swap_shoulder"
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	ev = InputEventAction.new()
	ev.action = "swap_shoulder"
	ev.pressed = false
	Input.parse_input_event(ev)

## `n` frames: the own body is hidden while the camera is near the eye, and only then.
func _watch_body(m: Node, n: int) -> void:
	var arm: SpringArm3D = m.get("camera_arm")
	for i in n:
		await get_tree().process_frame
		var hidden: bool = not (m.get("camera") as Camera3D).get_cull_mask_value(20)
		if hidden and arm.spring_length > 1.1:
			_fail("own body hidden with the camera still %.1f m back" % arm.spring_length)
			break
		if not hidden and arm.spring_length < 0.3:
			_fail("own body shown with the camera %.1f m from the eye" % arm.spring_length)
			break
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.shoulder = 1.0
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 60:
		await get_tree().process_frame
	var m: Node = arena.get("player_mech")
	m.invincible = true
	var arm: Node3D = m.get("camera_arm")
	var right_x := arm.position.x
	var right_side := _side(m)
	if right_x < 1.0 or right_side > -0.03:
		_fail("camera not over the right shoulder (arm x %.2f, mech at %.2f of the screen from center)" % [right_x, right_side])
	await _press_v()
	for i in 60:
		await get_tree().process_frame
	var left_x := arm.position.x
	var left_side := _side(m)
	if left_x > -1.0 or left_side < 0.03:
		_fail("V did not swap to the left shoulder (arm x %.2f, mech at %.2f)" % [left_x, left_side])
	# T802: V goes on to first person -- arm length 0, the camera centered at the guns' mean height -- then to center
	await _press_v()
	await _watch_body(m, 60)
	var guns := Vector3.ZERO
	var n := 0
	for hp in (m.get("torso") as Node3D).get_children():
		if String(hp.name).begins_with("Hardpoint"):
			guns += (hp as Node3D).global_position
			n += 1
	guns /= n
	var cam: Camera3D = m.get("camera")
	var arm_len: float = (arm as SpringArm3D).spring_length
	if arm_len > 0.05 or absf(cam.global_position.y - guns.y) > 0.05 or Game.settings.get("view") != "first":
		_fail("V did not go to first person (arm %.2f m, camera %.2f m up vs the guns' mean %.2f, view %s)" % [
			arm_len, cam.global_position.y, guns.y, Game.settings.get("view")])
	for a in OS.get_cmdline_user_args():  # --shot=<png>: what first person sees (under xvfb)
		if a.begins_with("--shot="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.substr(7))
	await _press_v()
	await _watch_body(m, 60)
	if absf(arm.position.x) > 0.05 or (arm as SpringArm3D).spring_length < 4.0 or Game.settings.get("view") != "center":
		_fail("V did not come back to center (arm x %.2f, length %.2f, view %s)" % [arm.position.x, (arm as SpringArm3D).spring_length, Game.settings.get("view")])
	print("[probe] shoulder_cam done (arm x %.2f -> %.2f, mech %.2f -> %.2f of the screen; first person %.2f m up, arm %.2f m; back to center)" % [
		right_x, left_x, right_side, left_side, cam.global_position.y - (m as Node3D).global_position.y, arm_len])
	Game.shoulder = 1.0
	get_tree().quit(0)
