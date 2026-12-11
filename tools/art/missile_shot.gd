extends Node
# T692 art review: a MISSILE LAUNCHER HV salvo and a ROCKET LAUNCHER LT rocket in flight, seen from the side;
# draw calls with the shots in the air. Args: <out.png> [plain] -- plain = FANCY EFFECTS off (the old look).
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 res://tools/art/missile_shot.tscn -- <out.png> [plain]
const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

func _draws() -> int:
	await RenderingServer.frame_post_draw
	return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	Game.settings["fancy_effects"] = not ("plain" in args)
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 30:
		await get_tree().physics_frame
	var me: Node3D = arena.get("player_mech")
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	var slots: Array = []
	for w in ["MissileLauncherHeavy", "RocketLauncherLight"]:
		var sl := SlotDef.new()
		sl.slot_size = 1 if w.ends_with("Heavy") else 0
		sl.position = Vector3(-0.8 if sl.slot_size == 1 else 0.8, 2.0, 0)
		sl.weapon_scene = load("res://scenes/weapons/%s.tscn" % w)
		slots.append(sl)
	me.call("configure_weapons", slots)
	var fwd := -(me.get("torso") as Node3D).global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	foe.global_position = me.global_position + fwd * 40.0
	foe.set_physics_process(false)
	for i in 5:
		await get_tree().physics_frame
	var idle := await _draws()
	var cam: Camera3D = me.get("camera")
	cam.look_at(foe.call("center_mass"))
	me.set("locked_target", foe)
	var ws: Array = me.get_weapons()
	for k in 4:
		ws[0].call("_do_fire")
		if k == 0:
			ws[1].call("_do_fire")
		for i in 3:
			await get_tree().physics_frame
	# a side view of the flight
	var side := Camera3D.new()
	arena.add_child(side)
	var mid := me.global_position + fwd * 8.0 + Vector3.UP * 2.5
	side.global_position = mid + fwd.cross(Vector3.UP) * 6.0 + Vector3.UP * 1.0 - fwd * 2.0
	side.look_at(mid)
	side.current = true
	var flying := await _draws()
	get_viewport().get_texture().get_image().save_png(args[0])
	print("[shot] draws idle %d, in flight %d (fancy %s)" % [idle, flying, Game.settings["fancy_effects"]])
	get_tree().quit(0)
