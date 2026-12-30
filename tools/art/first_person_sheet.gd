extends Node
# T823: every mech in first person with the guns named, a picture each: how the guns sit in the view.
#   xvfb-run -a -s "-screen 0 640x360x24" godot --path . --resolution 640x360 --audio-driver Dummy \
#     res://tools/art/first_person_sheet.tscn -- <out dir> <Gun,Gun..: without Light / Heavy> [Mech,Mech..] [fire: the Flamer burns]
const Lobby := preload("res://scripts/Lobby.gd")
const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

class Idle extends InputSource:
	pass

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["map_def"] = load("res://resources/maps/MathTemple.tres")
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 5:
		await get_tree().process_frame
	arena.get("hud").squad_slot_selected.emit(0)
	await get_tree().process_frame
	arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	for b in arena.get("_players"):
		if String(b.name).begins_with("Bot"):
			b.process_mode = Node.PROCESS_MODE_DISABLED
	arena.get("hud").visible = false
	var at: Vector3 = arena.get("player_mech").global_position
	var facing: Basis = arena.get("player_mech").global_basis.orthonormalized()
	for m in get_tree().get_nodes_in_group("mechs"):
		m.visible = false
		m.process_mode = Node.PROCESS_MODE_DISABLED
	arena.set_process(false)
	arena.set_physics_process(false)
	Game.shoulder = 2.0
	var k := 0
	for path: String in Lobby.ROSTER:
		var who := path.get_file().get_basename()
		if args.size() > 2 and not who in args[2].split(","):
			continue
		for gun in args[1].split(","):
			k += 1
			var md: Resource = load(path)
			var m: Node3D = arena.call("_spawn_one_mech", md, 0, 9, 10 + k, [], "FP%d" % k, 1)
			var idle := Idle.new()
			add_child(idle)
			m.call("set_input_source", idle)
			m.global_transform = Transform3D(facing.scaled(m.scale), at)
			var slots: Array = []
			for s in md.weapon_slots:
				var d := SlotDef.new()
				d.slot_size = s.slot_size
				d.position = s.position
				d.weapon_scene = load("res://scenes/weapons/%s%s.tscn" % [gun, "Heavy" if s.slot_size == 1 else "Light"])
				slots.append(d)
			m.call("configure_weapons", slots)
			m.set("owner_peer_id", 1)
			m.set("shoulder", 2.0)
			(m.get("camera") as Camera3D).make_current()
			await get_tree().process_frame
			m.get("camera_arm").spring_length = 0.0
			m.get("camera_arm").position = m.call("_eye_local")
			for i in 20 if args.size() > 3 else 5:
				for w in m.call("get_weapons"):
					if args.size() > 3 and w.has_method("_show_flame"):
						w.call("_show_flame")
				await get_tree().physics_frame
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%02d_%s_%s.png" % [args[0], k, who, gun])
			m.queue_free()
			await get_tree().process_frame
	get_tree().quit(0)
