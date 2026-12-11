extends Node
# T485 probe (HUMAN_FOUND 2026-11-18: "Caldera looks great, but the center bridge has a flicker that looks
# like two materials at the same height. Falling into the lava should kill you."): a mech dropped into
# the lava dies; one on the causeway lives; the island and causeway tops sit off the terrain (y 0) and
# off each other (no two surfaces at one height).
# T690 (balance logs: ~1 lava death a match, 9 in 8 matches: 3 walked off the island, 4 through a slot beside a
# causeway end at the column ring, 2 jumped the ring): mechs walked at the island's edge, toward its corner beside a
# causeway and into the old slot from the rim all stay out of the lava; a bot's leap / dash check (AIInputSource
# .lands_in_hazard) sees the lava from the rim and nothing along a causeway.

class Walk extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

const InputSource := preload("res://scripts/InputSource.gd")
const ISLAND_R := 14.0  # Caldera.ISLAND_R

func _fail(msg: String) -> void:
	push_error("[probe] caldera_lava FAIL: " + msg)
	get_tree().quit(1)

func _down(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 20.0, at + Vector3.DOWN * 20.0)
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit.position.y) if not hit.is_empty() else -999.0

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["map_def"] = load("res://resources/maps/Caldera.tres")
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var bad: Array = []
	var island := _down(Vector3(0, 0, 0))
	var cause := _down(Vector3(25, 0, 0))
	if absf(island) < 0.02 or absf(cause) < 0.02 or absf(island - cause) < 0.02:
		bad.append("tops at island %.3f / causeway %.3f: coplanar with the terrain (0) or each other" % [island, cause])
	var foes: Array = arena.get("_team_mechs")[1]
	var lava: Node3D = foes[0]
	var safe: Node3D = foes[1]
	for m in [lava, safe]:
		var src: Node = InputSource.new()
		add_child(src)
		m.call("set_input_source", src)
		m.set("invincible", false)
	lava.global_position = Vector3(0, -2.5, 27)  # r 27: over the lava bed, off the causeways
	safe.global_position = Vector3(25, cause + 0.6, 0)
	for i in 30:
		await get_tree().physics_frame
	if not lava.get("is_dead"):
		bad.append("a mech in the lava (y %.1f) is alive at %.0f HP" % [lava.global_position.y, float(lava.get("health"))])
	if safe.get("is_dead"):
		bad.append("a mech on the causeway died")
	# T690: walk the second foe at each edge for 3 s (forward = the world direction given)
	var walker: Node3D = foes[1]
	var w := Walk.new()
	add_child(w)
	walker.call("set_input_source", w)
	var map: Node = get_tree().get_first_node_in_group("map_scene")
	var gy := func(x: float, z: float) -> float: return _down(Vector3(x, 0, z)) + 1.0
	# the island's edge: walking stops at it on the spike tips (r ~14.3), but shoves and blasts took 3 mechs over
	# -> a rail at knee height all round but the causeway openings (rays out from the middle, 0.65 m up)
	var space := get_viewport().get_world_3d().direct_space_state
	for deg in range(0, 360, 10):
		var dir := Vector3(cos(deg_to_rad(deg)), 0, sin(deg_to_rad(deg)))
		var from := Vector3(0, 0.65, 0) + dir * 6.0
		var to := Vector3(0, 0.65, 0) + dir * 22.0
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [walker.get_rid(), lava.get_rid()]
		var hit := space.intersect_ray(q)
		var out_along_causeway := absf(dir.x) > absf(dir.z) and absf(dir.z / dir.x) * ISLAND_R < 3.2  # crosses the edge in the opening
		if not out_along_causeway and (hit.is_empty() or maxf(absf(hit.position.x), absf(hit.position.z)) > ISLAND_R + 0.1):
			bad.append("no rail at the island's edge at %d deg" % deg)
	for t in [["slot beside the east causeway end", Vector3(45, 0, 5), Vector3(-1, 0, 0)],
			["slot beside the west causeway end", Vector3(-45, 0, -5), Vector3(1, 0, 0)]]:
		var at: Vector3 = t[1]
		at.y = gy.call(at.x, at.z)
		walker.global_position = at
		walker.velocity = Vector3.ZERO
		var d: Vector3 = (t[2] as Vector3).normalized()
		(walker.get("torso") as Node3D).rotation.y = atan2(-d.x, -d.z)
		walker.rotation.y = 0.0
		var low := INF
		for i in 180:
			await get_tree().physics_frame
			low = minf(low, walker.global_position.y)
		if walker.get("is_dead") or low < -1.0:
			bad.append("walking off the %s: fell to y %.1f at %s%s" % [t[0], low, str(walker.global_position.snapped(Vector3.ONE * 0.1)),
				" (dead)" if walker.get("is_dead") else ""])
			walker.set("is_dead", false)
			walker.set("health", walker.get("max_health"))
	var AIS: Script = load("res://scripts/AIInputSource.gd")
	if not AIS.get_script_method_list().any(func(mm): return mm["name"] == "lands_in_hazard"):
		bad.append("no AIInputSource.lands_in_hazard (bots leap anywhere)")
	else:
		walker.global_position = Vector3(46, gy.call(46.0, 20.0), 20)
		if not AIS.call("lands_in_hazard", walker, Vector2(-1, -0.4), 16.0):
			bad.append("a leap from the rim toward the center isn't seen to land in the lava")
		walker.global_position = Vector3(25, cause + 0.6, 0)
		if AIS.call("lands_in_hazard", walker, Vector2(-1, 0), 16.0):
			bad.append("a leap along the causeway is seen to land in the lava")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] caldera_lava done (island top %.2f, causeway %.2f)" % [island, cause])
	get_tree().quit(0)
