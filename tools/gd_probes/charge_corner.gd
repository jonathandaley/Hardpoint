extends Node
# T840 probe (match8 of the 2026-12-30 recordings: an Elite Taurus stood in its spawn corner on Quarry for 90 s, full
# health, never shooting): a charge ended only at a wall it met near head-on (T473: normal within ~53 deg). Wedged
# where two slanted walls meet it met neither that way, so the charge ran on at 0 m/s, and a charging mech can't step
# out. A charge that has stopped moving is over: no longer than MAX_STALL_S charging at a standstill.
#  V: into a V of two walls, 60 deg off head-on each;  S: a glancing slide along ONE such wall goes on charging.

const InputSource := preload("res://scripts/InputSource.gd")
const DECK := Vector3(0, 400.0, 0)
const MAX_STALL_S := 0.6

func _fail(msg: String) -> void:
	push_error("[probe] charge_corner FAIL: " + msg)
	get_tree().quit(1)

func _box(size: Vector3, at: Vector3, yaw := 0.0) -> void:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	add_child(b)
	b.global_position = at
	b.rotation.y = yaw

func _ready() -> void:
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.loadout["sp_bots"] = [0, 1]
	Game.loadout["map_def"] = load("res://resources/maps/Quarry.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) == 0:
			e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Taurus.tres", "weapons": ["res://scenes/weapons/ShotgunLight.tscn", "res://scenes/weapons/ShotgunLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var m: CharacterBody3D = arena.get("_team_mechs")[1][0]
	var src: Node = InputSource.new()  # no AI: it only charges
	add_child(src)
	m.call("set_input_source", src)
	m.set("invincible", true)
	_box(Vector3(200, 1, 60), DECK - Vector3(0, 0.5, 0))
	for x in [0.0, 60.0]:  # x 0: the V, apex 12 m ahead (-z); x 60: one of its walls
		for s in ([-1.0, 1.0] if x == 0.0 else [1.0]):
			var n := Vector3(-s * sin(PI / 3.0), 0, cos(PI / 3.0))
			var along := Vector3(s * cos(PI / 3.0), 0, sin(PI / 3.0))
			_box(Vector3(30, 8, 1), DECK + Vector3(x, 4, -12) + along * 14.0 - n * 0.5, atan2(n.x, n.z))
	var bad: Array = []
	for x in [0.0, 60.0]:
		m.global_position = DECK + Vector3(x + (0.0 if x == 0.0 else 4.0), 0.2, 6.0)
		m.velocity = Vector3.ZERO
		(m.get("torso") as Node3D).global_rotation = Vector3.ZERO
		for i in 20:
			await get_tree().physics_frame
		m.call("_charge_press")
		var stall := 0
		var worst := 0
		var far := 0.0
		var ended := -1.0
		var last := m.global_position
		for k in 60 * 8:
			await get_tree().physics_frame
			var v := (m.global_position - last).length() * 60.0
			last = m.global_position
			var on: bool = m.call("charging")
			stall = stall + 1 if on and k > 20 and v < 0.2 else 0
			worst = maxi(worst, stall)
			if not on and ended < 0.0:
				ended = k / 60.0
			if on:
				far = 6.0 - m.global_position.z
		print("  x %.0f: went %.1f m, charge ended at %.1f s, longest charging at a standstill %.2f s" % [x, far, ended, worst / 60.0])
		if far < 3.0:
			bad.append("x %.0f: it never charged (%.1f m)" % [x, far])
		if worst / 60.0 > MAX_STALL_S:
			bad.append("x %.0f: charged on at a standstill for %.1f s" % [x, worst / 60.0])
		if x > 0.0 and ended >= 0.0 and ended < 3.0:
			bad.append("a slide along one slanted wall ended the charge at %.1f s" % ended)
		m.call("_lunge_stop")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] charge_corner done")
	get_tree().quit(0)
