extends Node
# T663 probe (Eiger WALL; user 2026-12-09: "Heavy. WALL: drops a 6 m barrier in front for 8 s that blocks shots
# both ways. Lets slow heavies hold beacons on open maps (Giza, Glacier) against snipers."). Every bot flies an
# Eiger. On a deck, with no wall first (controls): enemy S 12 m ahead of Eiger E hurts it with a laser (hitscan
# beam), a rifle round (projectile) and an arc locked on it, E's laser hurts S, a bot's sight line S -> E is clear.
# Then E raises its WALL: 4 m ahead along its aim, standing on the deck, 6 m x 3.5 m, its frame in E's team color;
# none of those shots gets through, from either side; the sight line is blocked; enemy W walking straight at E
# from 8 m stops at it. At 8 s it is gone, its charge ~12 s from back (20 s from the press).
# T674 (user: "two charges, like how Swift's does"; both walls stand): the second charge raises a second wall at
# once while the first stands -- not inside it -- both stand together; with none left a press does nothing and
# the recharge counts down; E's death drops both.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const DECK_Y := 400.0
const WallS := preload("res://scripts/Wall.gd")

class Drive extends InputSource:
	var move := Vector2.ZERO
	var press := false
	func get_move_direction() -> Vector2:
		return move
	func is_ability_pressed() -> bool:
		return press

func _fail(msg: String) -> void:
	push_error("[probe] wall FAIL: " + msg)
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
func _shot(shooter: Node3D, target: Node3D, path: String, lock := false) -> float:
	var w: Node = _arm(shooter, path)
	await get_tree().physics_frame
	var hp0: float = target.get("health")
	if lock:
		shooter.set("locked_target", target)
	(shooter.get("camera") as Camera3D).look_at(target.call("center_mass"))
	w.call("_do_fire")
	await _frames(0.6)  # a rifle round is ~0.3 s from the deck's far side
	return hp0 - float(target.get("health"))

func _shots(s: Node3D, e: Node3D) -> Dictionary:
	return {"laser S->E": await _shot(s, e, "res://scenes/weapons/LaserCannonLight.tscn"),
		"rifle S->E": await _shot(s, e, "res://scenes/weapons/RifleLight.tscn"),
		"arc S->E": await _shot(s, e, "res://scenes/weapons/ArcWeaponLight.tscn", true),
		"laser E->S": await _shot(e, s, "res://scenes/weapons/LaserCannonLight.tscn")}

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
	# controls: no wall
	var los0: bool = ai.call("_los_to", s, e)
	var ctrl: Dictionary = await _shots(s, e)
	for k in ctrl:
		if float(ctrl[k]) <= 0.0:
			bad.append("control %s did no damage with no wall (setup)" % k)
	if not los0:
		bad.append("control: no sight line S -> E with no wall (setup)")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	# the wall
	var cd_full: float = e.call("ability_cooldown", ab)
	e.call("_activate_ability", ab)
	var t_up := Engine.get_physics_frames()
	var wl: Node3D = (e.get("walls") as Array).back() if not (e.get("walls") as Array).is_empty() else null
	var walls := get_tree().get_nodes_in_group("walls")
	if not is_instance_valid(wl) or walls.size() != 1 or walls[0] != wl:
		_fail("no wall after E's WALL (%d in the walls group)" % walls.size())
		return
	var shape := (wl.get_child(0) as CollisionShape3D).shape as BoxShape3D
	var c: Vector3 = wl.global_position
	var ahead: float = (c - e.global_position).dot(fwd)
	var off: float = absf((c - e.global_position).dot(across))
	var face: float = absf((-wl.global_transform.basis.z).dot(fwd))
	var foot: float = c.y - 0.5 * shape.size.y
	var top: float = c.y + 0.5 * shape.size.y
	if absf(ahead - Mech.WALL_AHEAD) > 0.05 or off > 0.05 or face < 0.999:
		bad.append("the wall stands %.2f m ahead, %.2f m off the aim line, facing %.3f (want %.1f m, 0, 1)" % [ahead, off, face, Mech.WALL_AHEAD])
	if foot > DECK_Y or foot < DECK_Y - 1.0 or absf(top - (DECK_Y + Mech.WALL_H)) > 0.05:
		bad.append("the wall runs from y %.2f to %.2f (want from under the deck at %.0f to %.1f)" % [foot, top, DECK_Y, DECK_Y + Mech.WALL_H])
	if absf(shape.size.x - Mech.WALL_W) > 0.01 or absf(shape.size.z - Mech.WALL_T) > 0.01:
		bad.append("the wall is %s (want %.1f wide, %.1f thick)" % [shape.size, Mech.WALL_W, Mech.WALL_T])
	var edge := wl.find_child("Edge", true, false) as MeshInstance3D
	var ecol: Color = (edge.material_override as StandardMaterial3D).albedo_color if edge != null and edge.material_override != null else Color.BLACK
	if not ecol.is_equal_approx(Game.team_color(int(e.get("team")))):
		bad.append("the wall's frame is %s, not E's team color %s" % [ecol, Game.team_color(int(e.get("team")))])
	await get_tree().physics_frame
	if ai.call("_los_to", s, e):
		bad.append("a bot still sees E from S through the wall")
	var blk0: Array = (e.get("wall_blocks") as Array).duplicate()
	var thru: Dictionary = await _shots(s, e)
	for k in thru:
		if float(thru[k]) > 0.0:
			bad.append("%s went through the wall (%.2f damage)" % [k, thru[k]])
	# T679 balance log: E's wall counts what it stopped -- S's (an enemy's) shots, E's own (friendly)
	var blk: Array = e.get("wall_blocks")
	if int(blk[0]) - int(blk0[0]) < 1 or int(blk[1]) - int(blk0[1]) < 1:
		bad.append("E's wall_blocks went %s -> %s over S's shots and E's own (want both up)" % [str(blk0), str(blk)])
	# W walks straight at E from 8 m (S stands behind it): it stops at the wall's far face
	w.global_position = e.global_position + fwd * 8.0 + across * 1.0
	w.set("velocity", Vector3.ZERO)
	await get_tree().physics_frame
	var wd: Drive = drive[w]
	var wa: Basis = w.call("get_aim_basis")
	var go := -fwd
	wd.move = Vector2(go.dot(wa.x.normalized()), go.dot(wa.z.normalized()))
	w.set("base_walk_speed", 2.0)
	var w0: float = (w.global_position - e.global_position).dot(fwd)
	var w_min := w0
	for k in int(3.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		w_min = minf(w_min, (w.global_position - e.global_position).dot(fwd))
	wd.move = Vector2.ZERO
	if w0 - w_min < 1.5:
		bad.append("W never walked up to the wall (%.2f -> %.2f m ahead of E)" % [w0, w_min])
	elif w_min < Mech.WALL_AHEAD + 0.5 * Mech.WALL_T:
		bad.append("W walked through the wall (%.2f m ahead of E; its far face is %.2f)" % [w_min, Mech.WALL_AHEAD + 0.5 * Mech.WALL_T])
	# 8 s up, on the wall's own timer
	var tps := float(Engine.physics_ticks_per_second)
	while Engine.get_physics_frames() - t_up < int((float(ab.duration) - 0.3) * tps):
		await get_tree().physics_frame
	if not is_instance_valid(wl) or not wl.is_in_group("walls"):
		bad.append("the wall was gone before its %.0f s" % ab.duration)
	# T675 (user: "make the wall sink into the ground, reversing the startup animation"): just past its time it is
	# sinking -- still drawn, lower, blocking nothing -- and gone once the sink (the rise's length) is over
	while Engine.get_physics_frames() - t_up < int((float(ab.duration) + 0.1) * tps):
		await get_tree().physics_frame
	var vis := wl.get_node_or_null("Vis") as Node3D if is_instance_valid(wl) else null
	if vis == null or not wl.is_inside_tree() or vis.scale.y > 0.95 or vis.scale.y < 0.1:
		bad.append("0.1 s past its time the wall isn't sinking (%s)" % ("gone" if vis == null or not wl.is_inside_tree() else "Vis scale.y %.2f" % vis.scale.y))
	while Engine.get_physics_frames() - t_up < int((float(ab.duration) + 0.2) * tps):
		await get_tree().physics_frame
	if not (e.get("walls") as Array).filter(func(x): return is_instance_valid(x) and x.is_in_group("walls")).is_empty() \
			or not get_tree().get_nodes_in_group("walls").is_empty():
		bad.append("the wall still stands after %.1f s" % ((Engine.get_physics_frames() - t_up) / tps))
	var q := PhysicsRayQueryParameters3D.create(c - fwd * 1.0, c + fwd * 1.0)
	q.exclude = e.call("get_exclude_rids")
	if not e.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		bad.append("something still blocks where the wall stood")
	await _frames(0.3)
	if is_instance_valid(wl):
		bad.append("the wall was still there %.1f s after its press (sinks for %.2f s from %.0f s)" % [(Engine.get_physics_frames() - t_up) / tps, WallS.RISE_S, ab.duration])
	var ch: Array = (e.get("_ability_charges") as Dictionary).get("wall", [])
	var since := (Engine.get_physics_frames() - t_up) / tps
	if ch.size() != 4 or int(ch[0]) != 1 or int(ch[2]) != 2 or absf(float(ch[1]) - (cd_full - since)) > 0.3:
		bad.append("after one wall the charges are %s (want 1 of 2 ready, the other back in ~%.1f s)" % [str(ch), cd_full - since])
	# T674: both charges -- two walls at once, the second not inside the first
	var ed: Drive = drive[e]
	ed.press = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	ed.press = false
	(e.get("_ability_charges") as Dictionary)["wall"][0] = 1  # the recharge skipped: one more charge
	(e.get("_ability_cooldowns") as Dictionary)["wall"] = 0.0
	ed.press = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	ed.press = false
	await get_tree().physics_frame
	var two := get_tree().get_nodes_in_group("walls")
	if two.size() != 2 or (e.get("walls") as Array).size() != 2:
		bad.append("two charges left %d walls standing (want 2)" % two.size())
	elif absf(((two[0] as Node3D).global_position - (two[1] as Node3D).global_position).dot(fwd)) < Mech.WALL_T + 0.2:
		bad.append("the second wall stands inside the first")
	# none left: a press does nothing, the recharge counts down
	await _frames(0.2)
	var cd: float = (e.get("_ability_cooldowns") as Dictionary).get("wall", 0.0)
	ed.press = true
	await _frames(1.0)
	ed.press = false
	var cd2: float = (e.get("_ability_cooldowns") as Dictionary).get("wall", 0.0)
	if get_tree().get_nodes_in_group("walls").size() != 2:
		bad.append("a press with no charge left changed the walls (%d)" % get_tree().get_nodes_in_group("walls").size())
	if cd <= 1.0 or absf((cd - cd2) - 1.0) > 0.1:
		bad.append("with no charge left the recharge went %.2f -> %.2f in 1 s" % [cd, cd2])
	# its death drops it
	e.call("_apply_damage", 1.0e9)
	await get_tree().physics_frame
	var sinking: Array = two.filter(func(x): return is_instance_valid(x) and x.is_inside_tree())
	if not get_tree().get_nodes_in_group("walls").is_empty():
		bad.append("E died and its walls stayed")
	elif sinking.size() != 2:
		bad.append("E died and %d of its 2 walls vanished instead of sinking (T675)" % (2 - sinking.size()))
	await _frames(3.5)  # B124: the death's timers (pod ride 0.75 s, bot respawn 3 s, death sound) run out before the quit
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] wall done (controls %s; W stopped %.2f m ahead; recharge %.1f s)" % [ctrl, w_min, cd])
	_quit(0)
