extends Node
# T681 art review: a match with a Kanchenjunga squad -- the start pick (squad + spawn), then the HUD in play with the
# ability line at its longest (READY 1/2 + the recharge), the kill feed and the TAB scoreboard.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 res://tools/art/long_names_arena.tscn -- <out_prefix>
func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + "_" + name + ".png")

func _ready() -> void:
	var k := "res://resources/mechs/Kanchenjunga.tres"
	Game.loadout["squad"] = [k, k, k, k, k]
	Game.loadout["mech_def"] = load(k)
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "beacons"
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 20:
		await get_tree().process_frame
	await _shot("pick")
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 60:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	var ch: Dictionary = me.get("_ability_charges")
	for key in ch:
		ch[key][0] = 1
	var hud: Node = arena.get("hud")
	if hud.has_method("add_kill_feed"):
		hud.call("add_kill_feed", "KANCHENJUNGA", "KANCHENJUNGA")
	for i in 10:
		await get_tree().process_frame
	await _shot("hud")
	var tab := InputEventAction.new()
	tab.action = "scoreboard"
	tab.pressed = true
	Input.parse_input_event(tab)
	for i in 6:
		await get_tree().process_frame
	await _shot("score")
	get_tree().quit(0)
