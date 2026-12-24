extends Node
# A frozen mech whose pilot lets go of the keys stops as short as an unfrozen one (audit 2026-12-24): it braked from its
# walk speed, which is 0 frozen solid (T771), so it slid on like on ice -- 0.55 m from a walk against 0.04 m, and 15 m in
# 2 s from a jump's landing speed. Holding a key braked it, which was backwards.

const DECK_Y := 400.0

func _t(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	await _t(10)
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = Vector3(400, 2, 400)
	c.shape = x
	b.add_child(c)
	arena.add_child(b)
	b.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var t: Node3D = arena.get("_team_mechs")[1][0]
	var idle := InputSource.new()
	add_child(idle)
	t.call("set_input_source", idle)
	var slid := {}
	for speed: float in [float(t.get("base_walk_speed")), 7.5]:
		for lv: float in [0.0, 1.0]:
			t.global_position = Vector3(0, DECK_Y + 0.05, 0)
			t.set("velocity", Vector3.ZERO)
			t.set("frost_lv", 0.0)
			await _t(20)
			t.set("velocity", Vector3(speed, 0, 0))
			var x0 := t.global_position.x
			for k in 120:
				t.set("frost_lv", lv)
				await _t(1)
			slid[[speed, lv]] = t.global_position.x - x0
	for speed: float in [float(t.get("base_walk_speed")), 7.5]:
		if slid[[speed, 1.0]] > slid[[speed, 0.0]] + 0.05:
			push_error("[probe] frozen_stop FAIL: let go at %.1f m/s, frozen it slid %.2f m, unfrozen %.2f m" % [speed, slid[[speed, 1.0]], slid[[speed, 0.0]]])
			get_tree().quit(1)
			return
	print("[probe] frozen_stop done (%s)" % [slid])
	get_tree().quit(0)
