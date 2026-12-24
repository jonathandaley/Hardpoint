extends Node
# One spot on a map with the squad beside it, for comparing GRAPHICS > TEXTURE DETAIL by eye.
#   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --resolution 1920x1080 --audio-driver Dummy \
#     res://tools/art/texel_shot.tscn -- <out.png> <Mech> <map .tres> <1 | 2 | 4>
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	Game.settings["texel_detail"] = int(args[3])
	Game.loadout["team_size"] = 3
	Game.loadout["map_def"] = load(args[2])
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = [{"mech": "res://resources/mechs/%s.tres" % args[1], "weapons": []}]
	var t := Time.get_ticks_msec()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	print("[texel] detail %s: arena up in %d ms" % [args[3], Time.get_ticks_msec() - t])
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 20:
		await get_tree().physics_frame
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	var m0 := (arena.get("_team_mechs")[1] as Array)[0] as Node3D
	var b := m0.global_transform.basis
	var cam := Camera3D.new()
	arena.add_child(cam)
	cam.global_position = m0.global_position - b.z * 4.2 + Vector3.UP * 2.6 + b.x * 2.0
	cam.look_at(m0.global_position + Vector3.UP * 0.9)
	cam.current = true
	arena.get("hud").visible = false
	for i in 4:
		await RenderingServer.frame_post_draw
	print("[texel] draw calls %d, texture memory %.1f MB" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0])
	get_viewport().get_texture().get_image().save_png(args[0])
	get_tree().quit(0)
