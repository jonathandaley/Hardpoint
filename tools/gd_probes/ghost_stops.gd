extends Node
# A client's ghosts end where the real shot does (audit 2026-12-24): a homing rocket's ghost reached its target and then
# circled it till its lifetime ran out (a swarm left ~20 of them), and flew through walls. Here a rocket ghost flown at a
# mech is gone at the mech, and one flown at a mech behind a slab is gone at the slab; a bullet's ghost too.

const DECK_Y := 400.0

var arena: Node

func _t(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _slab(size: Vector3, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = size
	c.shape = x
	b.add_child(c)
	arena.add_child(b)
	b.global_position = at
	return b

func _homing(target: Node3D) -> Node3D:
	var g: Node3D = load("res://scenes/weapons/HomingProjectile.tscn").instantiate()
	g.set("is_ghost", true)
	g.set("speed", 18.0)
	g.set("lifetime", 8.0)
	g.set("team", 0)
	g.set("near_miss", 0.0)
	g.set("target", target)
	g.set("arc_time", 0.0)
	return g

## Flies `g` from 20 m out along -z: [seconds till it was gone, where it was last].
func _fly(g: Node3D, secs: float) -> Array:
	arena.add_child(g)
	g.global_position = Vector3(0, DECK_Y + 1.5, 0)
	var at := g.global_position
	for k in int(secs * Engine.physics_ticks_per_second):
		await _t(1)
		if not is_instance_valid(g) or g.is_queued_for_deletion():
			return [float(k) / Engine.physics_ticks_per_second, at]
		at = g.global_position
	g.queue_free()
	return [INF, at]

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	arena = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	get_tree().current_scene = arena
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	await _t(10)
	_slab(Vector3(400, 2, 400), Vector3(0, DECK_Y - 1.0, 0))
	for side in 2:
		for m in arena.get("_team_mechs")[side]:
			var idle := InputSource.new()
			add_child(idle)
			m.call("set_input_source", idle)
			m.global_position = Vector3(100, DECK_Y + 0.5, 100.0 + 20.0 * side)
	var t: Node3D = arena.get("_team_mechs")[1][0]
	var hp: float = t.get("health")
	t.global_position = Vector3(0, DECK_Y + 0.05, -20)
	t.set("velocity", Vector3.ZERO)
	await _t(2)
	var bad: Array = []
	var r: Array = await _fly(_homing(t), 6.0)
	if r[0] > 2.0 or absf((r[1] as Vector3).z + 20.0) > 2.0:
		bad.append("a rocket ghost at a mech 20 m off was gone after %.1f s, last at %s" % r)
	if float(t.get("health")) < hp:
		bad.append("a ghost did damage")
	_slab(Vector3(200, 200, 1), Vector3(0, DECK_Y, -10.5))  # too big to steer round
	await _t(2)
	r = await _fly(_homing(t), 6.0)
	if (r[1] as Vector3).z < -10.0:
		bad.append("a rocket ghost flew through a slab at z -10 (last at %s)" % r[1])
	var b: Node3D = load("res://scenes/weapons/ProjectileGrey.tscn").instantiate()
	b.set("is_ghost", true)
	b.set("speed", 40.0)
	b.set("lifetime", 2.0)
	r = await _fly(b, 1.5)
	if r[0] > 1.0 or (r[1] as Vector3).z < -10.0:
		bad.append("a bullet ghost flew through the slab (last at %s)" % r[1])
	if not bad.is_empty():
		push_error("[probe] ghost_stops FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] ghost_stops done")
	get_tree().quit(0)
