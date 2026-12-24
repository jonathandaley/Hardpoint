extends Node
# T684 probe (user 2026-12-10: "the try it button works for weapons now, but not for mechs." + "there should be no
# timed cutoff, just a banner reading (ESC TO EXIT). It should exit automatically if the enemy dies, though."):
# in the hangar a mech's (i) box shows TRY IT; a real click on it starts that mech's drill in the arena, flying that
# mech; the drill shows (ESC TO EXIT), doesn't finish on its own (hits / time), and leaves for the hangar when its
# target dies. Audit 2026-12-24: after a quick match the drill flies on its own map, not the single-player pick, and
# that pick is still there afterwards.

const PATH := "res://resources/mechs/Eiger.tres"

func _fail(msg: String) -> void:
	push_error("[probe] tryit_mech FAIL: " + msg)
	get_tree().quit(1)

func _click(c: Control) -> void:
	var at := c.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	get_viewport().push_input(mv, true)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	get_tree().current_scene = h
	h.call("_show_detail_screen", 0)
	Game.loadout["mech_def"] = load(PATH)
	h.call("_update_mech_panel")
	for i in 2:
		await get_tree().process_frame
	var info: Button = h.find_child("MechInfo", true, false)
	if info == null or not info.is_visible_in_tree():
		_fail("no visible mech (i) button (%s)" % str(info))
		return
	_click(info)
	for i in 2:
		await get_tree().process_frame
	var box: Control = h.get("_info_box")
	var tryit: Button = null
	if box != null and box.visible:
		for b in box.find_children("*", "Button", true, false):
			if (b as Button).text.contains("TRY IT") and (b as Button).is_visible_in_tree():
				tryit = b
	if tryit == null:
		_fail("a click on the mech's (i) opened no box with TRY IT (box %s)" % ("open" if box != null and box.visible else "closed"))
		return
	_click(tryit)
	var arena: Node = null
	for i in 600:
		await get_tree().process_frame
		var s := get_tree().current_scene
		if s != null and s.scene_file_path == "res://scenes/arena/Arena.tscn" and s.get("player_mech") != null:
			arena = s
			break
	if arena == null:
		_fail("TRY IT never reached the arena with a player mech (scene %s)" % str(get_tree().current_scene))
		return
	for i in 30:
		await get_tree().physics_frame
	var me: Node = arena.get("player_mech")
	var flying := String(me.get_meta("spawn", [""])[0])
	if flying != PATH:
		_fail("the drill flies %s, not %s" % [flying, PATH])
		return
	var t: Node = get_tree().get_first_node_in_group("tutorial")
	if t == null:
		_fail("no drill director in the arena")
		return
	var shown := ""
	for l in t.find_children("*", "Label", true, false):
		shown += (l as Label).text + " | "
	if not shown.contains("(ESC TO EXIT)"):
		_fail("no (ESC TO EXIT) banner: %s" % shown)
		return
	# a hit and the ability: the drill goes on (it ended at the last step, and the user read it as a cutoff)
	var foe: Node = (arena.get("_team_mechs")[1] as Array)[0]
	t.set("_seen", {})
	for k in ["ability", "hit"]:
		t.call("_advance")
	await get_tree().process_frame
	if get_tree().current_scene != arena or bool(t.get("_done")):
		_fail("the drill finished with its target alive (done %s)" % str(t.get("_done")))
		return
	foe.call("_apply_damage", 1.0e9)
	var home := false
	for i in 600:
		await get_tree().process_frame
		var s := get_tree().current_scene
		if s != null and s.scene_file_path == "res://scenes/ui/Hangar.tscn":
			home = true
			break
	if not home:
		_fail("the target died but the drill stayed (scene %s)" % str(get_tree().current_scene.scene_file_path if get_tree().current_scene else ""))
		return
	# every mech with an ability: its line is its whole first sentence (Eiger's was cut at "3." of 3.5 m)
	var T: Script = load("res://scripts/Tutorial.gd")
	for path in load("res://scripts/Lobby.gd").ROSTER:
		var st: Array = T.drill_mech(path)["steps"]
		if not String(load(path).get("description")).contains("(SPACE)"):
			continue  # no ability: no ability step
		var txt: String = st[0]["text"] if st[0]["check"] == "ability" else ""
		if txt == "" or not txt.ends_with(".") or txt[-2] in "0123456789":
			_fail("%s's drill ability line reads \"%s\"" % [path.get_file(), txt])
			return
	# Esc leaves a weapon drill for the hangar (started after a quick match on Badlands; the single-player pick: Quarry)
	Game.loadout["map_def"] = load("res://resources/maps/Quarry.tres")
	Game.setup_sp_match("", ["res://resources/maps/Badlands.tres", "beacons"])
	Game._clear_mp_session()
	T.start_drill(T.drill_weapon(load("res://scripts/Lobby.gd").WEAPON_CATALOG[0]))
	var in_arena := false
	for i in 600:
		await get_tree().process_frame
		var s := get_tree().current_scene
		if s != null and s.scene_file_path == "res://scenes/arena/Arena.tscn" and s.get("player_mech") != null:
			in_arena = true
			break
	var on_map := String(get_tree().current_scene.get("_map").scene_file_path) if in_arena else ""
	for i in 20:
		await get_tree().physics_frame
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	Input.parse_input_event(esc)
	home = false
	for i in 300:
		await get_tree().process_frame
		var s := get_tree().current_scene
		if s != null and s.scene_file_path == "res://scenes/ui/Hangar.tscn":
			home = true
			break
	if not in_arena or not home:
		_fail("Esc in a weapon drill didn't go back to the hangar (reached arena %s; paused %s)" % [str(in_arena), str(get_tree().paused)])
		return
	await get_tree().process_frame
	var pick: Resource = Game.loadout.get("sp_map_def", Game.loadout.get("map_def"))
	if on_map != "res://scenes/maps/MathTemple.tscn" or pick == null or pick.resource_path != "res://resources/maps/Quarry.tres":
		_fail("after a quick match the drill ran on %s and the single-player map pick became %s" % [on_map, pick.resource_path if pick != null else "none"])
		return
	print("[probe] tryit_mech done (Eiger drill: banner, kept going, home on the kill; every mech's ability line; Esc exits)")
	get_tree().quit(0)
