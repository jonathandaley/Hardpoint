extends Node
# T698: a fixed view in a 5 v 5 (from the first player's spawn toward the map's edge, the fog curtains in
# frame) -> draw calls and a picture, to compare a change before / after.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 res://tools/art/draws_view.tscn -- <out.png> [Map]
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 5
	Game.loadout["mode"] = "beacons"
	Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % (args[1] if args.size() > 1 else "Forest"))
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 20:
		await get_tree().physics_frame
	for m in get_tree().get_nodes_in_group("mechs"):
		m.set_physics_process(false)
	var me: Node3D = arena.get("player_mech")
	var cam := Camera3D.new()
	cam.far = 500.0
	arena.add_child(cam)
	var p := me.global_position
	var out := Vector3(signf(p.x) if absf(p.x) > 1.0 else 1.0, 0.0, 0.0)
	cam.global_position = p + Vector3.UP * 6.0 - out * 10.0
	cam.look_at(p + out * 40.0 + Vector3.UP * 2.0)
	if "beacon" in args:  # T705: the nearest beacon from 14 m, a little above
		var bs := get_tree().get_nodes_in_group("beacons")
		bs.sort_custom(func(a, b): return a.global_position.distance_to(me.global_position) < b.global_position.distance_to(me.global_position))
		var bp: Vector3 = bs[0].global_position
		cam.global_position = bp + Vector3(11.0, 5.0, 9.0)
		cam.look_at(bp + Vector3.UP * 4.0)
	elif "edge" in args:  # the map's +x edge from 25 m inside, the fog curtains filling the view
		var mp: Node = arena.get("_map")
		var c: Vector2 = mp.get("center") if mp.get("center") is Vector2 else Vector2.ZERO
		var e: float = float(mp.get("edge_half"))
		cam.global_position = Vector3(c.x + e - 25.0, 12.0, c.y + 10.0)
		cam.look_at(Vector3(c.x + e + 30.0, 6.0, c.y - 10.0))
	cam.current = true
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	get_viewport().get_texture().get_image().save_png(args[0])
	print("[draws_view] %d draws" % draws)
	get_tree().quit()
