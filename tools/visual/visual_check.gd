extends Node
# T711: on-demand visual capture + golden-image diff (not a suite entry). Walks the real title and
# hangar screens, then a fixed Factory match (Pegasus, team_size 1, the enemy bot frozen), and saves a
# PNG at each fixed point: NN_name.png in <out dir>. With a golden dir it compares every shot to the
# same-named golden PNG, flags those with too many differing pixels, saves NN_name_diff.png for them
# (differing pixels red over a darkened copy) and writes <out dir>/report.txt (flagged shots first).
# Exit code 0 = nothing flagged, 1 = something flagged, 2 = refused / aborted.
#   xvfb-run -n 142 -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 \
#     --audio-driver Dummy --fixed-fps 30 res://tools/visual/visual_check.tscn -- <out dir> [golden dir]
# T748: after the match, the hangar lineup with the five biggest mechs and the fancy hangar's drones (gantry
# clearance, drones outside the mechs) and the lobby with a full 5v5 LAN and Bot Fill off (its crowded rows);
# appended last so the earlier shot numbers -- and their goldens -- stay put. The button / text overlaps
# themselves are checked on every screen by the ui_overlap probe (suite), which also saves a PNG per page.
# Extra user arg --hide-hud hides the whole HUD (to prove the diff catches a change).
# It refuses to run with a real audio driver (user 2026-12-12: no sound out of the speakers).
# Runs should use a fresh XDG_DATA_HOME. Frames are counted, never wall-clock, so --fixed-fps 30 runs
# repeat; compare runs from one machine and one renderer only.

const CHANNEL_TOL := 24        # a pixel differs when any channel differs by more than this (of 255)
const FLAG_FRACTION := 0.005   # flag a shot when more than this share of its pixels differ
# Per-shot tolerance overrides: shot name (without the NN_ prefix) -> flag fraction.
# The death sequence is nondeterministic: EjectPod.launch is seeded with Time.get_ticks_msec(), so the
# canister ride camera (and the explosion particles) differ run to run. Measured b-vs-a 2026-12-12:
# dead 4.9%, death_screen 1.8%, respawn_pick 9.7% (the camera ends elsewhere), so these three only
# catch a gross break (black frame, wrong screen), not a small HUD change.
const OVERRIDES := {"dead": 0.10, "death_screen": 0.05, "respawn_pick": 0.20}
const MATCH_MAP := "res://resources/maps/Factory.tres"
const MATCH_MECH := "res://resources/mechs/Pegasus.tres"
const SETTLE := 8              # frames between an action and its screenshot

var _out := ""
var _golden := ""
var _n := 0
var _hide_hud := false
var _flagged: Array = []
var _lines: Array = []

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## The button whose pressed signal runs `method` (bound callables keep their method name).
func _button(root: Node, method: String) -> Button:
	for b in root.find_children("*", "Button", true, false):
		for c in (b as Button).pressed.get_connections():
			if (c["callable"] as Callable).get_method() == method:
				return b
	return null

func _click(root: Node, method: String) -> bool:
	var b := _button(root, method)
	if b == null:
		printerr("[visual] no button runs %s in %s" % [method, root.name])
		return false
	b.pressed.emit()
	return true

func _wait_scene(path: String, max_frames := 600) -> Node:
	for i in max_frames:
		await get_tree().process_frame
		var cs := get_tree().current_scene
		if cs != null and cs.scene_file_path == path:
			return cs
	return null

func _shot(name: String) -> void:
	await _frames(SETTLE)
	await RenderingServer.frame_post_draw
	_n += 1
	var base := "%02d_%s" % [_n, name]
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.save_png(_out.path_join(base + ".png"))
	print("[visual] shot ", base)
	if _golden == "":
		_lines.append("%s  saved" % base)
		return
	var gimg := Image.load_from_file(_golden.path_join(base + ".png"))
	if gimg == null or gimg.is_empty():
		_flag(base, "golden missing", "")
		return
	if gimg.get_size() != img.get_size():
		_flag(base, "size differs (golden %s, now %s)" % [gimg.get_size(), img.get_size()], "")
		return
	gimg.convert(Image.FORMAT_RGB8)
	var a := img.get_data()
	var b := gimg.get_data()
	var diff := PackedByteArray()
	diff.resize(a.size())
	var bad := 0
	for i in range(0, a.size(), 3):
		var d := maxi(absi(a[i] - b[i]), maxi(absi(a[i + 1] - b[i + 1]), absi(a[i + 2] - b[i + 2])))
		if d > CHANNEL_TOL:
			bad += 1
			diff[i] = 255
		else:
			diff[i] = a[i] / 3
			diff[i + 1] = a[i + 1] / 3
			diff[i + 2] = a[i + 2] / 3
	var frac := float(bad) / float(a.size() / 3)
	var limit: float = OVERRIDES.get(name, FLAG_FRACTION)
	if frac > limit:
		var dp := _out.path_join(base + "_diff.png")
		Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8, diff).save_png(dp)
		_flag(base, "%.3f%% differ (limit %.3f%%)" % [frac * 100.0, limit * 100.0], dp)
	else:
		_lines.append("%s  ok  %.3f%% differ" % [base, frac * 100.0])

func _flag(base: String, why: String, diff_path: String) -> void:
	var line := "FLAGGED %s  %s  diff: %s" % [base, why, diff_path if diff_path != "" else "(none)"]
	_flagged.append(line)
	_lines.append(line)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_driver_name() != "Dummy":
		printerr("[visual] run with --audio-driver Dummy (it would play the match out loud)")
		get_tree().quit(2)
		return
	var pos: Array = []
	for a in OS.get_cmdline_user_args():
		if a == "--hide-hud":
			_hide_hud = true
		else:
			pos.append(a)
	if pos.is_empty():
		printerr("[visual] usage: -- <out dir> [golden dir]")
		get_tree().quit(2)
		return
	_out = pos[0]
	_golden = pos[1] if pos.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(_out)
	Game.has_profile = true  # a fresh user dir would start at the tutorial
	# ---- menus
	var title: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	get_tree().root.add_child.call_deferred(title)  # (the root is busy while this _ready runs)
	await _frames(2)
	get_tree().current_scene = title
	await _shot("title")
	_click(title, "_on_play_pressed")
	var hangar := await _wait_scene("res://scenes/ui/Hangar.tscn")
	if hangar == null:
		return _finish("hangar never opened")
	await _shot("hangar_squad")
	_click(hangar, "_on_slot_btn_pressed")
	await _shot("hangar_detail")
	_click(hangar, "_on_back_pressed")
	await _frames(3)
	_click(hangar, "_on_matchmaking_pressed")
	await _shot("find_match")
	# ---- a fixed match, started directly (the quick match picks a random map)
	hangar.queue_free()
	await _frames(3)
	Game.loadout["team_size"] = 1
	Game.loadout["map_def"] = load(MATCH_MAP)
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = [{"mech": MATCH_MECH, "weapons": []}, {"mech": MATCH_MECH, "weapons": []}]
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await _frames(3)
	get_tree().current_scene = arena
	if not arena.get("_start_pick_open"):
		return _finish("the start pick never opened")
	await _shot("spawn_pick")
	arena.get("hud").squad_slot_selected.emit(0)
	arena.get("hud").spawn_selected.emit(0)
	await _frames(3)
	# freeze every other mech and its bot driver: the shots must not depend on bot motion
	var me: Node3D = arena.get("player_mech")
	if me == null:
		return _finish("no player mech")
	me.set("invincible", true)
	_freeze_others(arena, me)
	if _hide_hud:
		arena.get("hud").visible = false
	await _shot("hud_spawn")
	# ---- one shot per weapon
	var guns: Array = me.call("get_weapons")
	for i in guns.size():
		me.call("fire_weapon", i)
		await _shot("fire_weapon_%d" % (i + 1))
	# ---- damage, then death
	me.set("invincible", false)
	me.call("take_damage", 120.0)
	await _shot("damaged")
	me.call("take_damage", 100000.0)
	if not me.get("is_dead"):
		return _finish("the player did not die")
	await _shot("dead")
	await _frames(45)  # past the canister ride (POD_RIDE_S)
	await _shot("death_screen")
	# ---- respawn in the other mech
	arena.get("hud").squad_slot_selected.emit(1)
	await _shot("respawn_pick")
	arena.get("hud").spawn_selected.emit(0)
	await _frames(20)
	_freeze_others(arena, arena.get("player_mech"))
	await _shot("respawned")
	# ---- T748: the big-mech lineup and a crowded lobby
	arena.queue_free()
	get_tree().paused = false
	await _frames(3)
	Game.loadout["squad"] = ["Kanchenjunga", "Everest", "Denali", "Eiger", "Vesuvius"].map(
		func(n): return "res://resources/mechs/%s.tres" % n)
	Game.settings["fancy_hangar"] = true
	var big: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child(big)
	get_tree().current_scene = big
	await _frames(90)  # the drones settle at their first mechs
	await _shot("hangar_big_mechs")
	big.queue_free()
	await _frames(3)
	Game.mp_lobby = {"peers": {}, "bot_fill": false, "team_size": 5, "mode": "beacons",
		"map_path": "res://resources/maps/MathTemple.tres", "match_seed": 0}
	var lobby: Node = load("res://scenes/ui/Lobby.tscn").instantiate()
	get_tree().root.add_child(lobby)
	get_tree().current_scene = lobby
	await _frames(2)
	Game.mp_lobby["peers"][multiplayer.get_unique_id()] = lobby.call("_local_peer_meta")
	for k in 9:
		Game.mp_lobby["peers"][100 + k] = {"pilot_name": "Pilot%d" % k, "squad": [], "ready": k % 2 == 0}
	Game.broadcast_lobby()
	lobby.get_node("HostControls/BotFillRow/BotFillCheck").button_pressed = false  # the per-side bot counts show
	await _shot("lobby_full")
	_finish("")

func _freeze_others(arena: Node, me: Node) -> void:
	for m in get_tree().get_nodes_in_group("mechs"):
		if m != me and is_instance_valid(m):
			m.process_mode = Node.PROCESS_MODE_DISABLED
	for c in arena.get_children():
		if String(c.name).begins_with("BotPlayer"):
			c.process_mode = Node.PROCESS_MODE_DISABLED

func _finish(abort: String) -> void:
	var head: Array = _flagged.duplicate()
	if abort != "":
		head.append("ABORTED: " + abort)
	var text := "\n".join(head + ["", "-- all shots (%d) --" % _n] + _lines) + "\n"
	var f := FileAccess.open(_out.path_join("report.txt"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("[visual] %s\n%s" % ["OK" if head.is_empty() else "%d FLAGGED" % head.size(), text])
	get_tree().quit(0 if head.is_empty() else (2 if abort != "" else 1))
