extends Node
# T668 probe (review of T663, 2026-12-09: a WALL could be raised on a mech -- the capsule ended inside the slab
# -- or over a drop deeper than the ground probe reaches, where it floated): on the deck, with enemy S standing
# where the wall would go (4 m ahead) the wall goes up further out, clear of S; with mechs at 4, 6 and 8 m there's
# no wall; at the deck's edge facing out (nothing under it for 400 m) there's no wall; on open deck it goes up 4 m
# ahead as before.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const DECK_Y := 400.0

class Drive extends InputSource:
	var move := Vector2.ZERO
	var press := false
	func get_move_direction() -> Vector2:
		return move
	func is_ability_pressed() -> bool:
		return press

func _fail(msg: String) -> void:
	push_error("[probe] wall_place FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _drive(m: Node) -> Drive:
	var d := Drive.new()
	add_child(d)
	m.call("set_input_source", d)
	return d

func _plain(m: Node) -> void:  # no shields soaking the hit, plenty of health
	var es: Node = m.get("_energy_shield")
	if es != null:
		es.set("_active", false)
	var ps: Node = m.get("_shield")
	if is_instance_valid(ps) and ps.visible:
		ps.call("_break")
	m.set("invincible", false)
	m.set("max_health", 1.0e5)
	m.set("health", 1.0e5)

func _arm(m: Node, path: String) -> Node:
	var slot := SlotDef.new()
	slot.slot_size = 0
	slot.position = Vector3(0, 2.0, 0)
	slot.weapon_scene = load(path)
	m.call("configure_weapons", [slot])
	return (m.call("get_weapons") as Array)[0]

func _frames(s: float) -> void:
	for k in int(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame

## One shot from `shooter` at `target`'s center (the camera aimed there, as a player's crosshair): the damage it did.
## T674: a mech's newest standing wall (walls is a list since WALL has 2 charges), null for none.
static func _wall_of(m: Node3D) -> Node3D:
	var ws: Array = (m.get("walls") as Array).filter(func(x): return is_instance_valid(x) and x.is_in_group("walls"))
	return ws.back() if not ws.is_empty() else null

func _ready() -> void:
	Game.fixed_bots = "Eiger"
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 4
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
	box.size = Vector3(2400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(600, DECK_Y - 1.0, 0)
	var t1: Array = arena.get("_team_mechs")[1]
	var t0: Array = arena.get("_team_mechs")[0]
	var e: Node3D = t1[0]
	var s: Node3D = t0[1]
	var w: Node3D = t0[2]
	var ai: Node = t1[3].get("_input_source")  # a bot's own sight check (_los_to)
	var ab: Resource = null
	for a in e.get("_abilities"):
		if a.effect_key == "wall":
			ab = a
	if ab == null or absf(float(e.get("base_walk_speed")) - 1.3) > 0.001:
		_fail("the bots don't fly the Eiger with its WALL (walk %.2f, wall %s)" % [float(e.get("base_walk_speed")), ab != null])
		return
	var drive := {}
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			drive[m] = _drive(m)
	for m in [e, s, w]:
		_plain(m)
	var far := 0
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			if not m in [e, s, w]:
				m.global_position = Vector3(300.0 + 40.0 * far, DECK_Y + 0.5, 150.0)
				far += 1
	e.global_position = Vector3(0, DECK_Y + 0.5, 0)
	for k in 3:
		await get_tree().physics_frame
	var fwd: Vector3 = -(e.call("get_aim_basis") as Basis).z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var across := Vector3(-fwd.z, 0.0, fwd.x)
	s.global_position = e.global_position + fwd * 12.0
	w.global_position = e.global_position + across * 40.0  # out of the line of fire till its walk
	for m in [e, s, w]:
		m.set("velocity", Vector3.ZERO)
	for k in 3:
		await get_tree().physics_frame
	var bad: Array = []
	var ahead := func() -> float:
		var wl: Node3D = _wall_of(e)
		return -1.0 if not is_instance_valid(wl) else Vector2(wl.global_position.x - e.global_position.x, wl.global_position.z - e.global_position.z).length()
	# open deck: 4 m ahead, as before
	s.global_position = e.global_position + across * 40.0
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if absf(float(ahead.call()) - 4.0) > 0.05:
		bad.append("on open deck the wall stood %.2f m ahead (want 4)" % float(ahead.call()))
	# T674: a second wall (2 charges) never goes inside the first: the next clear spot, 6 m
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if absf(float(ahead.call()) - 6.0) > 0.05 or (e.get("walls") as Array).size() != 2:
		bad.append("a second wall with the first 4 m ahead stood %.2f m ahead, %d walls (want 6, 2)" % [float(ahead.call()), (e.get("walls") as Array).size()])
	e.call("_drop_walls")
	# S where the wall would go
	s.global_position = e.global_position + fwd * 4.0
	for k in 2:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	var a: float = ahead.call()
	if a < 5.5:
		bad.append("with a mech 4 m ahead the wall went up %.2f m ahead (on it)" % a)
	e.call("_drop_walls")
	# the same on ground that answers a box query many times over (terrain is a trimesh; here, small slabs sunk in the
	# deck along the wall's foot): the mech was never listed and the wall went up on it. Then a mech in its drop pod.
	var many: Array = []
	for i in 14:
		var b := StaticBody3D.new()
		var bc := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(0.3, 0.3, 0.3)
		bc.shape = bx
		b.add_child(bc)
		arena.add_child(b)
		b.global_position = Vector3(e.global_position.x, DECK_Y - 0.12, e.global_position.z) + fwd * 4.0 + across * (0.42 * (i - 6.5))
		many.append(b)
	for k in 2:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if float(ahead.call()) < 5.5:
		bad.append("with a mech 4 m ahead on many-piece ground the wall went up %.2f m ahead (on it)" % float(ahead.call()))
	e.call("_drop_walls")
	for b in many:
		b.queue_free()
	(s as CollisionObject3D).collision_layer = 0
	for k in 2:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if float(ahead.call()) < 5.5:
		bad.append("with a mech in its pod 4 m ahead the wall went up %.2f m ahead (on it)" % float(ahead.call()))
	e.call("_drop_walls")
	(s as CollisionObject3D).collision_layer = 1
	# mechs at every spot it tries
	w.global_position = e.global_position + fwd * 6.0
	var x: Node3D = t1[1]
	x.global_position = e.global_position + fwd * 8.0
	for k in 2:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if float(ahead.call()) >= 0.0:
		bad.append("with mechs at 4, 6 and 8 m a wall still went up %.2f m ahead" % float(ahead.call()))
	e.call("_drop_walls")
	for m in [s, w, x]:
		m.global_position = e.global_position + across * (40.0 + 10.0 * [s, w, x].find(m))
	# the deck's edge, facing out: nothing within reach below
	var t_out := INF
	for ax in [0, 2]:
		if absf(fwd[ax]) > 0.001:
			var lim: float = (1800.0 if ax == 0 else 200.0) if fwd[ax] > 0.0 else (-600.0 if ax == 0 else -200.0)
			t_out = minf(t_out, lim / fwd[ax])
	e.global_position = Vector3(0, DECK_Y + 0.5, 0) + fwd * (t_out - 1.5)
	for k in 2:
		await get_tree().physics_frame
	e.call("_raise_wall", 8.0)
	await get_tree().physics_frame
	if float(ahead.call()) >= 0.0:
		bad.append("at the deck's edge facing out a wall still went up (floating, %.2f m ahead)" % float(ahead.call()))
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] wall_place done (slid clear to %.1f m)" % a)
	_quit(0)
