extends Node
# T790 probe: a client's own AVALANCHE against a server that sets off LATE ticks later on the input timeline (a resend
# stall), its snapshots RTT ticks old. C is the owner (its own records, Mech._pred_record / _reconcile), S the server's
# copy, both on one deck. C must fly its arc once -- no snaps back and forth -- never go through the deck, and end
# where S does. Before, records were matched by input tick only: the same arc a few ticks apart read as an error of
# meters, and each snap took S's round-trip-old velocity (8-9 snaps a leap, up to 5 m too high, or under the floor).
# The real two-peer path: tools/scenarios/avalanche_net.json, jump_net.json.

const DECK_Y := 400.0
const APART := Vector3(60, 0, 0)
const RTT := 24        # ticks
const LEAP_AT := 60    # tick C leaps (its windup starts)

class Walker extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

var _bad: Array = []

func _mech(arena: Node, at: Vector3) -> CharacterBody3D:
	var m: CharacterBody3D = arena.call("_spawn_one_mech", load("res://resources/mechs/Kanchenjunga.tres"), 1, 0, 1)
	m.global_position = at
	m.rotation = Vector3.ZERO
	m.velocity = Vector3.ZERO
	var src := Walker.new()
	add_child(src)
	m.call("set_input_source", src)
	return m

func _run(arena: Node, late: int) -> void:
	var c := _mech(arena, Vector3(0, DECK_Y + 0.1, 100))
	var s := _mech(arena, Vector3(0, DECK_Y + 0.1, 100) + APART)
	arena.call("_refresh_team_bars", 1)
	for i in 30:
		await get_tree().physics_frame
	s.global_position = c.global_position + APART
	s.velocity = c.velocity
	c.set("_pred_live", true)
	c.set("_pred_synced", true)
	var wire: Array = []  # [tick due at C, entry]
	var snaps := 0
	var low := INF
	var top_c := 0.0
	var top_s := 0.0
	for k in 320:
		if k == LEAP_AT:
			c.call("_aval_begin")
		if k == LEAP_AT + late:
			s.call("_aval_begin")
		while not wire.is_empty() and int(wire[0][0]) <= k:
			var from := c.global_position
			c.call("_reconcile", wire.pop_front()[1])
			if from.distance_to(c.global_position) > 0.9:
				snaps += 1
		c.set("_net_input_seq", 1 + k / 2)
		await get_tree().physics_frame  # (the probe runs before this tick's physics)
		await get_tree().process_frame
		c.call("_pred_record")
		if k % 3 == 0:
			var e := {"pos": s.global_position - APART, "vel": s.velocity, "ack": 1 + k / 2, "ackt": 1 + k % 2}
			if s.get("flight_t") != null and float(s.get("flight_t")) >= 0.0:
				e["af"] = s.get("flight_t")
			elif float(s.get("_aval_in")) >= 0.0:
				e["aw"] = true
			wire.append([k + RTT, e])
		low = minf(low, c.global_position.y)
		top_c = maxf(top_c, c.global_position.y)
		top_s = maxf(top_s, s.global_position.y)
	var off := (c.global_position + APART).distance_to(s.global_position)
	print("[leap] server %d ticks late: %d snaps, C up to %.1f (S %.1f), down to %.2f, %.2f m apart after" % [late, snaps,
		top_c - DECK_Y, top_s - DECK_Y, low - DECK_Y, off])
	if snaps > 0 or top_c > top_s + 0.7 or low < DECK_Y - 0.3 or off > 0.5:
		_bad.append("%d ticks late: %d snaps, top %.1f / %.1f, low %.2f, %.2f m apart" % [late, snaps, top_c - DECK_Y, top_s - DECK_Y,
			low - DECK_Y, off])
	for m in [c, s]:
		m.global_position = Vector3(0, DECK_Y + 40, -150)
		m.process_mode = Node.PROCESS_MODE_DISABLED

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
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	for i in 3:
		await get_tree().physics_frame
	for late in [0, 4, 6, 12, 20]:
		await _run(arena, late)
	if not _bad.is_empty():
		push_error("[probe] leap_predict FAIL: " + "; ".join(_bad))
		get_tree().quit(1)
		return
	print("[probe] leap_predict done")
	get_tree().quit(0)
