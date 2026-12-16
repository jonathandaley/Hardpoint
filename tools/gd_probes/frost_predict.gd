extends Node
# T664 probe (FROST BEAM; the slowed owner's own prediction): a frosted mech's timer rides the server's
# snapshot ("fz", Arena.snapshot_entries) and a client's copy of that mech reads it back
# (Mech.receive_snapshot) -- the owner's prediction then walks at the server's slowed speed (walk_speed, the
# same _handle_movement the server runs). On a deck: S is frosted on the "server" (Mech.frost, as a beam tick
# does, 10 a second for 1 s); C walks and is fed S's snapshot entries at 20 Hz, as a client is fed its own
# mech's: C walks at Mech.FROST_SLOW_K while S is frosted and goes back to full speed within a snapshot of S;
# an unfrosted mech's entry carries no timer; a hostile timer (NaN, huge, a string) is dropped or clamped.
# The real two-peer path: tools/scenarios/frost_net.json.

const InputSource := preload("res://scripts/InputSource.gd")
const DECK_Y := 400.0

class Walker extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

func _fail(msg: String) -> void:
	push_error("[probe] frost_predict FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _set_input(m: Node, src: Node) -> void:
	add_child(src)
	m.call("set_input_source", src)

func _place(m: Node3D, at: Vector3) -> void:
	m.global_position = at
	m.set("velocity", Vector3.ZERO)

func _entry(arena: Node, m: Node) -> Dictionary:
	var team: int = m.get("team")
	var idx: int = (arena.get("_team_mechs")[team] as Array).find(m)
	for e in arena.call("snapshot_entries"):
		if int(e["team"]) == team and int(e["idx"]) == idx:
			return e
	return {}

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var all: Array = arena.get("_team_mechs")[0] + arena.get("_team_mechs")[1]
	for m in all:
		_set_input(m, InputSource.new())
		_place(m, Vector3(-150 + 30 * all.find(m), DECK_Y + 0.5, 150))
	var s: Node3D = arena.get("_team_mechs")[1][1]
	var c: Node3D = arena.get("_team_mechs")[1][2]
	_place(s, Vector3(0, DECK_Y + 0.5, 0))
	_place(c, Vector3(40, DECK_Y + 0.5, 0))
	for i in 3:
		await get_tree().physics_frame
	var bad: Array = []
	if _entry(arena, s).is_empty():
		_fail("setup: no snapshot entry for S")
		return
	if _entry(arena, s).has("fz"):
		bad.append("an unfrosted mech's snapshot carries a frost timer")
	_set_input(c, Walker.new())
	var wf := float(Engine.physics_ticks_per_second)
	for k in int(0.5 * wf):
		await get_tree().physics_frame
	var ws_c: float = c.get("walk_speed")
	# the "server" frosts S 10x a second for 1 s; C gets S's entry every 3 ticks (20 Hz snapshots)
	var p_mid := Vector3.ZERO
	var fz_seen := 0.0
	var last_frost_k := 0
	var c_end_k := -1
	var s_end_k := -1
	var p_after := Vector3.ZERO
	var held_v := 0.0
	var total := int((2.5 + Mech.FROST_THAW_S) * wf)  # T682: 1 s frosting, 0.5 s held, FROST_THAW_S, 1 s after
	for k in total:
		if k < int(1.0 * wf) and k % 6 == 0:
			s.call("frost", 1.0, 0.5)  # T682: full at once (the build-up: probe frost_beam)
			last_frost_k = k
		if k % 3 == 0:
			var e := _entry(arena, s)
			fz_seen = maxf(fz_seen, float(e.get("fz", 0.0)))
			c.call("receive_snapshot", e)
		if k == int(0.4 * wf):
			p_mid = c.global_position
		if k == int(1.0 * wf):
			held_v = Vector3(c.global_position.x - p_mid.x, 0.0, c.global_position.z - p_mid.z).length() / 0.6
			if absf(held_v - ws_c * Mech.FROST_SLOW_K) > 0.12 * ws_c:
				bad.append("fed S's frosted snapshots, C walked %.2f m/s (want ~%.2f x %.2f)" % [held_v, ws_c, Mech.FROST_SLOW_K])
		if s_end_k < 0 and k >= int(1.0 * wf) and float(s.get("frost_lv")) <= 0.0:
			s_end_k = k
		if c_end_k < 0 and k >= int(1.0 * wf) and float(c.get("frost_lv")) <= 0.0:
			c_end_k = k
		if k == int((2.0 + Mech.FROST_THAW_S) * wf):
			p_after = c.global_position
		await get_tree().physics_frame
	var after_v: float = Vector3(c.global_position.x - p_after.x, 0.0, c.global_position.z - p_after.z).length() / ((total - int((2.0 + Mech.FROST_THAW_S) * wf)) / wf)
	if fz_seen < 0.99:
		bad.append("S's snapshot carried frost %.2f (want the level, 1)" % fz_seen)
	if s_end_k < 0 or c_end_k < 0:
		bad.append("the slow never ended (S at tick %d, C at %d)" % [s_end_k, c_end_k])
	elif absf(c_end_k - s_end_k) > 4 or (c_end_k - last_frost_k) < int((Mech.FROST_THAW_S + 0.2) * wf):
		bad.append("C's slow ended %d ticks after the last frost (S's: %d) -- want S's, within a snapshot" % [c_end_k - last_frost_k, s_end_k - last_frost_k])
	if absf(after_v - ws_c) > 0.12 * ws_c:
		bad.append("after the slow, C walked %.2f m/s (want ~%.2f)" % [after_v, ws_c])
	for v in [NAN, 1.0e9, "x", -3.0]:
		c.call("receive_snapshot", {"fz": v})
		var got: float = c.get("frost_lv")
		if not is_finite(got) or got < 0.0 or got > 1.0:
			bad.append("a hostile frost timer %s left %s" % [v, got])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] frost_predict done (C %.2f m/s held, %.2f after of %.2f; slow ended %d / %d ticks after the last frost)" % [
		held_v, after_v, ws_c, c_end_k - last_frost_k, s_end_k - last_frost_k])
	_quit(0)
