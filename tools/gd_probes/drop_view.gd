extends Node
# Probe (HUMAN_FOUND 2026-12: "the starting view is not always aligned with how it'll end (middle beacon spawn point
# looking back toward his own side, for example)"; motion audit 2026-12-24): what the pilot sees riding a drop pod down
# is what it gets in play.
#  - a beacon respawn: the ride looks the way the landed mech faces, and mouse movement on the way down is dropped, not
#    saved up and applied at the landing.
#  - the landed pod fades out before it goes, its cap flies off and its fire trail burns out (HUMAN_FOUND 2026-12: "Drop
#    pods should fade instead of vanishing.").
#  - a mech that dies on the way down stays dead (it stood there again once its pod landed), and its pilot has the HUD
#    back for the next pick (it stayed hidden till the pod was gone).
# SP with the drop seam on, rush (the beacons are spawn points).

const DropPod := preload("res://scripts/DropPod.gd")
var _failed := false

class Mouse extends PlayerInputSource:  # a player's own input, moved here (headless never captures the mouse)
	func get_look_delta() -> Vector2:
		var d := _look_delta
		_look_delta = Vector2.ZERO
		return d

func _fail(msg: String) -> void:
	push_error("[probe] drop_view FAIL: " + msg)
	_failed = true

func _until(cond: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit and not cond.call():
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()

func _pod_of(arena: Node, m: Node) -> Node:
	for c in arena.get_children():
		if c.get_script() == DropPod and c.get("mech") == m and not c.is_queued_for_deletion():
			return c
	return null

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.force_drops = true
	Game.settings["cinematics"] = false
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "rush"
	Game.loadout["map_def"] = load("res://resources/maps/Badlands.tres")
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	Game.force_drops = false
	arena.get("hud").squad_slot_selected.emit(0)
	await get_tree().process_frame
	arena.get("hud").spawn_selected.emit(0)
	var me: Node3D = arena.get("player_mech")
	if not await _until(func() -> bool: return not me.get_meta("staged", false), 9.0):
		_fail("setup: the first mech never landed")
	for b in arena.get("_players"):  # the bots stay out of it
		if String(b.name).begins_with("Bot"):
			b.process_mode = Node.PROCESS_MODE_DISABLED
	me.call("_apply_damage", 1e9)
	await get_tree().create_timer(1.0).timeout
	var home: int = arena.get("_map").spawn_points(0).size()
	arena.call("_rpc_spawn_next_mech", 1, 1, int(me.get("team")), home + 2)
	me = arena.get("player_mech")
	var pod := _pod_of(arena, me)
	if pod == null or not me.get_meta("staged", false):
		_fail("setup: no drop at the beacon")
		get_tree().quit(1)
		return
	var src := Mouse.new()
	add_child(src)
	me.set("_input_source", src)
	var shown := Vector3.FORWARD
	var k := 0
	var down := 0.0  # T810: how far down the ride looks, deg
	while me.get_meta("staged", false) and k < 400:
		if k == 60:
			src.set("_look_delta", Vector2(400, 0))  # mouse movement mid-ride
			down = -rad_to_deg((pod.get("_cam") as Camera3D).global_rotation.x)
		shown = _flat(-(pod.get("_cam") as Camera3D).global_basis.z)
		k += 1
		await get_tree().process_frame
	var faces := rad_to_deg(shown.angle_to(_flat(-me.global_basis.z)))
	if down < 24.0 or down > 45.0:  # 16 before; past ~45 the way ahead is gone
		_fail("the ride looks %.0f deg down" % down)
	if faces > 10.0:
		_fail("the ride looked %.0f deg off the way the landed mech faces" % faces)
	for i in 3:
		await get_tree().physics_frame
	var left: Vector2 = src.get("_look_delta")
	var turned := rad_to_deg(_flat(-(me.get("torso") as Node3D).global_basis.z).angle_to(_flat(-me.global_basis.z)))
	if turned > 1.0 or left != Vector2.ZERO:
		_fail("mouse movement during the ride was applied at the landing (%.0f deg, %s left)" % [turned, left])
	# ---- the landed pod
	var cap := (pod.get("_pod") as Dictionary)["cap"] as Node3D
	var flew := await _until(func() -> bool: return not is_instance_valid(cap) or not cap.visible or cap.position.length() >= 5.0, 1.0)
	if not flew or not is_instance_valid(cap) or not cap.visible:  # by the clock, not at one frame: 5 m took longer in some runs
		_fail("the pod's cap vanished at impact")
	# T819: the walls come off too, not as far as the cap, the one toward the pilot's camera hardly at all, none underground
	var walls: Array = (pod.get("_pod") as Dictionary)["panels"]
	var from: Array = [Vector3(1.2, 0, 0), Vector3(-1.2, 0, 0), Vector3(0, 0, 1.2), Vector3(0, 0, -1.2)]
	var back := _flat(me.global_basis.z)
	await _until(func() -> bool: return not is_instance_valid(pod) or float(pod.get("_t")) - float(pod.get("_impact_t")) > 1.0, 2.0)
	for i in walls.size():
		if not is_instance_valid(pod) or not is_instance_valid(walls[i]):
			_fail("the pod's walls were gone 1 s after impact")
			break
		var at: Vector3 = (walls[i] as Node3D).position
		var off: float = (at - from[i]).length()
		var behind: bool = (from[i] as Vector3).normalized().dot(back) > 0.7
		if off > 6.0 or at.y < -0.01 or (off > 1.5 if behind else off < 2.0):
			_fail("wall %d lies %.1f m from where it stood (%s, y %.2f)" % [i, off, "behind the mech" if behind else "clear of the camera", at.y])
	if is_instance_valid(pod) and pod.get("_trail").visible and pod.get("_trail").scale.y > 20.0:
		_fail("the fire trail didn't burn down")
	var shell := pod.get("_shell_m") as StandardMaterial3D
	var gone := 0.0
	k = 0
	while is_instance_valid(pod) and not pod.is_queued_for_deletion() and k < 300:
		gone = shell.alpha_scissor_threshold if shell.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.0
		k += 1
		await get_tree().process_frame
	if gone < 0.9 or k >= 300:
		_fail("the landed pod vanished %.0f%% faded (after %d frames)" % [gone * 100.0, k])
	# ---- a self-destruct on the way down
	me.call("_apply_damage", 1e9)
	await get_tree().create_timer(1.0).timeout
	arena.call("_rpc_spawn_next_mech", 1, 2, int(me.get("team")), 0)
	me = arena.get("player_mech")
	await get_tree().create_timer(1.0).timeout
	pod = _pod_of(arena, me)
	if pod == null or not me.get_meta("staged", false) or arena.get("hud").visible:
		_fail("setup: no second drop")
	me.call("_apply_damage", 1e9)
	var hud_back := false
	k = 0
	while k < 240:  # past the time its pod would have landed
		await get_tree().process_frame
		k += 1
		if arena.get("hud").visible and k <= 2:
			hud_back = true
		if me.visible:
			_fail("a mech that died on the way down reappeared %d frames later" % k)
			break
	if not hud_back:
		_fail("the HUD stayed hidden after a death on the way down")
	if is_instance_valid(pod) or get_viewport().get_camera_3d() == null or not arena.get("hud").visible:
		_fail("after a death on the way down: pod left %s, camera %s" % [is_instance_valid(pod), get_viewport().get_camera_3d()])
	print("[probe] drop_view done (ride vs mech %.1f deg, torso turned %.1f deg)" % [faces, turned])
	get_tree().quit(1 if _failed else 0)
