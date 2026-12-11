extends Node
# T682 art review: the player's RIME HV spraying an enemy 14 m ahead; draw calls idle vs spraying.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 res://tools/art/rime_shot.tscn -- <out.png>
const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

func _draws() -> int:
	await RenderingServer.frame_post_draw
	return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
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
	var slot := SlotDef.new()
	slot.slot_size = 1
	slot.position = Vector3(0, 2.0, 0)
	slot.weapon_scene = load("res://scenes/weapons/FrostBeamHeavy.tscn")
	me.call("configure_weapons", [slot])
	var fwd := -(me.get("torso") as Node3D).global_transform.basis.z
	fwd.y = 0.0
	foe.global_position = me.global_position + fwd.normalized() * 14.0
	foe.set_physics_process(false)
	for i in 5:
		await get_tree().physics_frame
	var idle := 0
	for i in 3:
		idle = await _draws()
	var gun: Node = me.get_weapons()[0]
	var cam: Camera3D = me.get("camera")
	for k in 40:
		cam.look_at(foe.call("center_mass"))
		gun.call("_do_fire")
		await get_tree().physics_frame
	var firing := await _draws()
	get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	print("[shot] draws idle %d, spraying %d" % [idle, firing])
	get_tree().quit(0)
