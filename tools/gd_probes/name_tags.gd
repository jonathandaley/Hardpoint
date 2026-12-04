extends Node
# T626 probe (HUMAN_FOUND 2026-12-03: "Name tags are currently pretty jittery. Make them move smoothly"): the
# over-head bars and name tags are placed from THIS frame's camera -- the HUD processes after the mechs, whose
# _process moves the camera (shoulder ease, pitch, shake). A node processing after the HUD re-runs the placement
# every frame under camera shake: nothing may move (it did: the HUD placed them from the last frame's camera).

const InputSource := preload("res://scripts/InputSource.gd")

var _hud: Node = null
var _frames := 0
var _stale := 0
var _worst := 0.0

func _fail(msg: String) -> void:
	push_error("[probe] name_tags FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_priority = 100000  # after everything, the HUD included
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var me: Node3D = arena.get("player_mech")
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	for m in [arena.get("_team_mechs")[0][1], foe]:
		var src: Node = InputSource.new()
		add_child(src)
		m.call("set_input_source", src)
	var fwd: Vector3 = -(me.get("torso") as Node3D).global_transform.basis.z
	foe.global_position = me.global_position + Vector3(fwd.x, 0.0, fwd.z).normalized() * 20.0
	_hud = arena.get("hud")
	for k in 120:
		if k % 10 == 0:
			me.call("apply_camera_shake", 0.05, 0.5)
		await get_tree().process_frame
	if _frames < 60:
		_fail("only %d frames with a bar on screen (setup)" % _frames)
		return
	if _stale > 0:
		_fail("%d of %d frames placed the bars from a stale camera (up to %.1f px off)" % [_stale, _frames, _worst])
		return
	print("[probe] name_tags done (%d frames under shake, bars placed from the frame's own camera)" % _frames)
	get_tree().quit(0)

func _process(_delta: float) -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	var bars: Array = _hud.get("_bot_bg_bars")
	var before: Array = bars.map(func(b): return Vector2((b as ColorRect).offset_left, (b as ColorRect).offset_top) if (b as ColorRect).visible else Vector2.INF)
	_hud.call("_update_bot_bar_impl")
	var shown := false
	for i in bars.size():
		var b := bars[i] as ColorRect
		if not b.visible or before[i] == Vector2.INF:
			continue
		shown = true
		var d: float = (before[i] as Vector2).distance_to(Vector2(b.offset_left, b.offset_top))
		if d > 0.01:
			_stale += 1
			_worst = maxf(_worst, d)
	if shown:
		_frames += 1
