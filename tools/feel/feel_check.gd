extends Node
# T710 (handoff s3; user 2026-12-12: "only check feel occasionally" -- an on-demand tool, not a
# suite gate): drives the real menus and a quick match, rendered, and measures what feel is made of:
#   clicks + time from the title screen to playing, and for a loadout change;
#   frames from a move / fire press to the mech moving / the gun firing;
#   camera jitter while walking straight (RMS of the per-frame second difference);
#   frame-time spikes over the match.
# Writes <out>/report.txt (failures first) and quits 1 when any LIMITS line is crossed.
#   xvfb-run -n 141 -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 \
#     --audio-driver Dummy res://tools/feel/feel_check.tscn -- <out dir>
# It refuses to run with a real audio driver (user 2026-12-12: no sound out of the speakers).
# Limits are set loose (the 2026-12-12 build passes); tighten them as feel work lands.
# ponytail: software GL under xvfb -- compare runs on one machine, not to what a player feels.

const LIMITS := {
	"start_clicks": 6,       # title -> playing
	"start_s": 20.0,         # title -> playing (scene loads + map build)
	"loadout_clicks": 3,     # hangar: change slot 1's mech
	"move_frames": 6,        # press -> mech moved 2 cm (median of 5)
	"fire_frames": 4,        # press -> fire() ran (median of 5)
	"cam_jitter_mm": 25.0,   # RMS second difference, walking straight
	"frame_p99_x": 2.0,      # slowest 1% vs the median frame (absolute ms mean nothing on llvmpipe)
	"hitches": 30,           # frames over max(50 ms, 3 x median) in the timed span
}

var _out := ""
var _lines: Array = []
var _fails: Array = []
var _clicks := 0
var _times := PackedFloat32Array()
var _timing := false

func _process(delta: float) -> void:
	if _timing:
		_times.append(delta * 1000.0)

func _metric(key: String, v: float, unit: String, extra := "") -> void:
	var lim: float = float(LIMITS.get(key, INF))
	var line := "%-15s %8.1f %-3s (limit %s)%s" % [key, v, unit, str(lim), extra]
	_lines.append(line)
	if v > lim:
		_fails.append("FAIL " + line)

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
		_fails.append("FAIL no button runs %s in %s" % [method, root.name])
		return false
	_clicks += 1
	b.pressed.emit()
	return true

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _secs(s: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < s * 1000.0:
		await get_tree().process_frame

func _phase(name: String) -> void:
	print("[feel] %s at %.1f s, %d frames timed" % [name, Time.get_ticks_msec() / 1000.0, _times.size()])

func _wait_scene(path: String, max_s := 30.0) -> Node:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < max_s * 1000.0:
		await get_tree().process_frame
		var cs := get_tree().current_scene
		if cs != null and cs.scene_file_path == path:
			return cs
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_driver_name() != "Dummy":
		printerr("[feel] run with --audio-driver Dummy (it would play the match out loud)")
		get_tree().quit(2)
		return
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else "user://feel"
	DirAccess.make_dir_recursive_absolute(_out)
	Game.has_profile = true  # a fresh user dir would start at the tutorial
	# ---- title -> hangar -> quick match -> playing
	var title: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	get_tree().root.add_child.call_deferred(title)  # (the root is busy while this _ready runs)
	await _frames(2)
	get_tree().current_scene = title  # change_scene frees it, not this driver
	await _frames(5)
	var t0 := Time.get_ticks_msec()
	_click(title, "_on_play_pressed")
	var hangar := await _wait_scene("res://scenes/ui/Hangar.tscn")
	if hangar == null:
		return _finish("hangar never opened")
	await _frames(5)
	_lines.append("title -> hangar %d ms" % (Time.get_ticks_msec() - t0))
	# loadout change: slot 1's detail screen, then a different mech
	var c0 := _clicks
	var before: Array = Game.loadout.get("squad", []).duplicate()
	if _click(hangar, "_on_slot_btn_pressed"):
		await _frames(3)
		var picks: Array = hangar.find_children("*", "Button", true, false).filter(func(b: Node) -> bool:
				return b.is_visible_in_tree() and _button_runs(b as Button, "_on_roster_selected"))
		if not picks.is_empty():
			_clicks += 1
			(picks[picks.size() - 1] as Button).pressed.emit()  # the last: never slot 1's default
		await _frames(3)
	if Game.loadout.get("squad", []) == before:
		_fails.append("FAIL the loadout change didn't change the squad")
	_metric("loadout_clicks", _clicks - c0, "")
	_click(hangar, "_on_back_pressed")  # back to the squad screen (not counted as part of the change)
	_clicks -= 1
	await _frames(3)
	c0 = _clicks
	t0 = Time.get_ticks_msec()
	_click(hangar, "_on_matchmaking_pressed")
	await _frames(3)
	_click(hangar, "_on_find_quick_pressed")
	var arena := await _wait_scene("res://scenes/arena/Arena.tscn")
	if arena == null:
		return _finish("the quick match never opened")
	await _frames(2)
	if arena.get("_start_pick_open"):
		_clicks += 2  # squad slot + spawn point, as a player picks them
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	var me: Node3D = null
	while Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
		me = arena.get("player_mech")
		if me != null and is_instance_valid(me) and not me.get("is_dead") and me.is_inside_tree():
			break
	if me == null:
		return _finish("no player mech")
	await RenderingServer.frame_post_draw
	_metric("start_clicks", _clicks - c0 + 1, "", " incl. PLAY")
	_metric("start_s", (Time.get_ticks_msec() - t0) / 1000.0, "s", " map %s" % String(arena.get("_map").scene_file_path).get_file().get_basename())
	me.set("invincible", true)
	_timing = true
	_phase("playing")
	await _secs(2.0)
	# ---- move latency
	var res: Array = []
	for k in 5:
		await _secs(0.7)
		var p0 := me.global_position
		Input.action_press("move_forward")
		var n := 0
		while n < 60 and Vector2(me.global_position.x - p0.x, me.global_position.z - p0.z).length() < 0.02:
			await get_tree().process_frame
			n += 1
		Input.action_release("move_forward")
		res.append(n)
	res.sort()
	_metric("move_frames", res[2], "fr", " %s" % str(res))
	_phase("moved")
	# ---- camera jitter, 3 s walking straight
	var cam: Camera3D = me.get("camera")
	var ps := PackedVector3Array()
	Input.action_press("move_forward")
	await _frames(30)
	for i in 180:
		await get_tree().process_frame
		ps.append(cam.global_position)
	Input.action_release("move_forward")
	var sq := 0.0
	var worst := 0.0
	for i in range(1, ps.size() - 1):
		var a := (ps[i + 1] - 2.0 * ps[i] + ps[i - 1]).length() * 1000.0
		sq += a * a
		worst = maxf(worst, a)
	_metric("cam_jitter_mm", sqrt(sq / maxf(1.0, ps.size() - 2)), "mm", " worst %.1f" % worst)
	# ---- fire latency (primary weapon fire() sets its cooldown)
	res = []
	var guns: Array = me.call("get_weapons")
	for k in 5:
		await _secs(1.5)  # past any cooldown / short reload
		var n := 0
		Input.action_press("fire_primary")
		while n < 60 and not guns.any(func(w: Node) -> bool: return float(w.get("_cooldown")) > 0.0):
			await get_tree().process_frame
			n += 1
		Input.action_release("fire_primary")
		res.append(n)
	res.sort()
	_metric("fire_frames", res[2], "fr", " %s" % str(res))
	_phase("fired")
	# ---- 15 s more of the match, then frame times
	await _secs(15.0)
	_timing = false
	var t := _times.duplicate()
	t.sort()
	var med: float = t[t.size() / 2]
	var cut := maxf(50.0, 3.0 * med)
	var hitches := 0
	for v in t:
		if v > cut:
			hitches += 1
	_lines.append("frames %d, median %.1f ms, max %.1f ms" % [t.size(), med, t[t.size() - 1]])
	_metric("frame_p99_x", t[int(t.size() * 0.99)] / med, "x", " p99 %.1f ms" % t[int(t.size() * 0.99)])
	_metric("hitches", hitches, "", " over %.0f ms" % cut)
	_finish("")

func _button_runs(b: Button, method: String) -> bool:
	for c in b.pressed.get_connections():
		if (c["callable"] as Callable).get_method() == method:
			return true
	return false

func _finish(abort: String) -> void:
	if abort != "":
		_fails.append("FAIL aborted: " + abort)
	var text := "\n".join(_fails + ["", "-- all metrics --"] + _lines) + "\n"
	var f := FileAccess.open(_out.path_join("report.txt"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("[feel] %s\n%s" % ["PASS" if _fails.is_empty() else "%d FAIL" % _fails.size(), text])
	get_tree().quit(0 if _fails.is_empty() else 1)
