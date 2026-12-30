extends Node
## T792 (user 2026-12-17: the 66 MB title video was ~30x the 2 MB game; "Sounds good" to replaying recorded state;
## fixed shot order; delete the video): the title's attract reel, played live from res://attract/*.reel (recorded by
## tools/attract/director.gd: per 30 fps frame the camera, the arena's snapshot and the broadcast RPCs). Each stage's
## arena is built as the recorder built it (AttractStage), then AttractNet turns this machine into a client that hears
## only the recording: mechs interpolate the snapshots (the remote-mech path), events replay on cue, nothing
## simulates. Between shots the last frame is frozen over the next one and fades (one scene drawn at a time); the next
## stage's map builds on a worker thread while the current shot plays (Game._prebuild_map). Silent but for the music.

signal started  # the first shot is on screen
signal ended

const AttractNet := preload("res://scripts/attract/AttractNet.gd")
const AttractStage := preload("res://scripts/attract/AttractStage.gd")
const DIR := "res://attract"
const FPS := 30.0
const XFADE_S := 0.6
const LOOKAHEAD_S := 0.1  # snapshots go into a mech's buffer this far ahead of the frame they show
const INTERP_DELAY := 0.15  # Mech.INTERP_DELAY: a remote mech draws its buffer this far in the past

var home: Node            # the title: the current scene again when the reel is done
var freeze: TextureRect   # over everything: the last frame of a shot, fading off the next one
var playing := false
var misses := 0           # probe: recorded events whose node wasn't there
var shots_played: Array = []  # probe: [map, shot index, mechs alive at its start]
var stop_at_stage := -1   # probe: only this stage

var _reels: Array = []
var _arena: Node = null
var _cam: Camera3D
var _old_api: MultiplayerAPI
var _net: AttractNet
var _saved := {}
var _muted: Array[int] = []
var _stop := false
# T816 (user 2026-12-30: "Title reel is longer than the music."): the picture stands still while a stage builds (1-3 s, seven
# times: 102 s of a 91 s reel) and the theme plays on, so the next shot starts as far in as it is late. At most
# SKIP_MAX_S at once -- every stage's first kill comes later than that; the shots after make up the rest.
const SKIP_MAX_S := 2.5
var _due := -1.0      # wall s: the next shot should start (-1: the first sets the clock)
var _shot_end := 0.0  # wall s: the shot on screen ends
var _later := 0.0     # s of the shots after it
var _gen := 0  # each play(); a stopped play's coroutine notices a newer one and bows out
var _prebuilding := false

static func available() -> bool:
	return DirAccess.dir_exists_absolute(DIR) and not _files().is_empty()

static func _files() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".reel"):
			out.append(f)
	out.sort()
	return out

## What's left to show, s (the title fades out on this).
func remaining_s() -> float:
	return maxf(_shot_end - Time.get_ticks_msec() * 0.001, 0.0) + _later

func length_s() -> float:
	_load()
	var t := 0.0
	for r in _reels:
		for sh in r["shots"]:
			t += float(sh["len"])
	return t

func _load() -> void:
	if not _reels.is_empty():
		return
	for f in _files():
		var fa := FileAccess.open_compressed("%s/%s" % [DIR, f], FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if fa == null:
			continue
		var r = fa.get_var()
		if r is Dictionary and int(r.get("v", 0)) == 1:
			_reels.append(r)

## The first stage's map, while the title waits (built on a worker thread; the arena adopts it).
func prebuild_first() -> void:
	_load()
	if not _reels.is_empty() and not _prebuilding and not playing:
		_prebuild(_reels[0])

func _prebuild(r: Dictionary) -> void:
	var md: Resource = load("res://resources/maps/%s.tres" % r["stage"]["map"])
	var pm = Game.get("_prebuilt_map")
	if is_instance_valid(pm) and String(pm.get_meta("prebuilt_path", "")) == String(md.scene_path):
		return  # built already (while the title waited)
	_prebuilding = true
	await Game._prebuild_map(Game._arena_loads, String(md.scene_path))
	_prebuilding = false

## Plays every stage in order, then hands the screen back (ended). stop() ends it early (a button on the title).
func play() -> void:
	_load()
	if _reels.is_empty() or playing:
		ended.emit()
		return
	playing = true
	Game.attract = true
	_stop = false
	_due = -1.0
	_gen += 1
	var gen := _gen
	_saved = {"loadout": Game.loadout.duplicate(true), "match": Game.mp_active_match.duplicate(true),
		"drops": Game.force_drops}
	for b in AudioServer.bus_count:  # the theme only: no guns, no steps
		var n := AudioServer.get_bus_name(b)
		if n != "Master" and n != "Music" and not AudioServer.is_bus_mute(b):
			AudioServer.set_bus_mute(b, true)
			_muted.append(b)
	_old_api = get_tree().get_multiplayer()
	_net = AttractNet.new()
	get_tree().set_multiplayer(_net)
	var first := true
	for si in _reels.size():
		if _stop or gen != _gen or (stop_at_stage >= 0 and si != stop_at_stage):
			continue
		var r: Dictionary = _reels[si]
		while _prebuilding:
			await get_tree().process_frame
		if _stop or gen != _gen:
			break
		_free_arena()
		_net.replay = false  # the build is the game's own single-player arena (the recorder's)
		_arena = AttractStage.make(get_tree(), r["stage"])
		await AttractStage.settle(get_tree(), _arena)
		if _stop or gen != _gen or not is_instance_valid(_arena):
			break
		_quiet_arena()
		_net.replay = true
		var shots: Array = r["shots"]
		for k in shots.size():
			if _stop or gen != _gen:
				break
			if k == shots.size() - 1 and si + 1 < _reels.size() and stop_at_stage < 0:
				_prebuild(_reels[si + 1])  # the next map, while this stage's last shot plays
			await _play_shot(r, k, first, gen)
			first = false
	if gen == _gen:
		_finish()

func _exit_tree() -> void:  # the title going away with the reel on: never leave its arena behind
	stop()

func stop() -> void:
	if playing:
		_stop = true
		_finish()

func _finish() -> void:
	if not playing:
		return
	playing = false
	_free_arena()
	if is_instance_valid(home) and home.get_parent() == get_tree().root:
		get_tree().current_scene = home
	get_tree().set_multiplayer(_old_api)
	for b in _muted:
		AudioServer.set_bus_mute(b, false)
	_muted.clear()
	Game.loadout = _saved.get("loadout", Game.loadout)
	Game.mp_active_match = _saved.get("match", Game.mp_active_match)
	Game.force_drops = bool(_saved.get("drops", Game.force_drops))
	Game.attract = false
	Game.set_mouse_captured(false)
	if is_instance_valid(freeze):
		freeze.visible = false
	ended.emit()

func _free_arena() -> void:
	if is_instance_valid(_arena):
		if _arena.get_parent() != null:  # out of the tree now: the next one is "Arena" too (the recorded paths)
			_arena.get_parent().remove_child(_arena)
		_arena.queue_free()
	_arena = null

## A replay arena: no bot thinks, no HUD or overlay draws, no key opens its menus, our camera.
func _quiet_arena() -> void:
	Game.set_mouse_captured(false)
	for n in _arena.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	for n in _arena.get_children():
		if String(n.name).begins_with("BotPlayer"):
			n.process_mode = Node.PROCESS_MODE_DISABLED
	_arena.set_process_input(false)
	_arena.set_process_unhandled_input(false)
	_arena.set_process_unhandled_key_input(false)
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.far = 1200.0
	_arena.add_child(_cam)

func _call(e: Array) -> void:
	var n := get_node_or_null(NodePath(String(e[0])))
	if n == null or not n.has_method(String(e[1])):
		misses += 1
		return
	n.callv(String(e[1]), e[2])

func _play_shot(r: Dictionary, k: int, first: bool, gen: int) -> void:
	var sh: Dictionary = r["shots"][k]
	for e in sh["pre"]:  # since the last shot: respawns, deaths, beacons (the staging's moves are in the snapshots)
		_call(e)
	var tm: Array = _arena.get("_team_mechs")
	var alive := 0
	for team in tm:
		for m in team:
			if is_instance_valid(m):
				(m.get("_snap_buf") as Array).clear()
				if not m.get("is_dead"):
					alive += 1
	shots_played.append([r["stage"]["map"], k, alive])
	var frames: Array = sh["f"]
	var len := float(sh["len"])
	var up := Time.get_ticks_msec() * 0.001  # on screen from here
	var t0 := up - (clampf(up - _due, 0.0, SKIP_MAX_S) if _due >= 0.0 else 0.0)
	_due = (_due if _due >= 0.0 else up) + len
	_shot_end = t0 + len
	_later = 0.0
	var past := false
	for rr in _reels:
		for ss in rr["shots"]:
			if past and (stop_at_stage < 0 or is_same(rr, _reels[stop_at_stage])):
				_later += float(ss["len"])
			past = past or is_same(ss, sh)
	var fed := 0
	var fired := 0
	var faded := false
	if first:
		started.emit()
	while not _stop and gen == _gen:
		var now := Time.get_ticks_msec() * 0.001
		var t := now - t0
		if t >= len or not is_instance_valid(_arena):
			break
		while fed < frames.size() and fed / FPS <= t + LOOKAHEAD_S:
			# a remote mech draws its buffer INTERP_DELAY late: stamped so it shows this frame at t0 + fed / FPS
			_feed(frames[fed][1], t0 + fed / FPS - INTERP_DELAY)
			fed += 1
		while fired < frames.size() and fired / FPS <= t:
			for e in frames[fired][2]:
				_call(e)
			fired += 1
		var i := mini(int(t * FPS), frames.size() - 1)
		var j := mini(i + 1, frames.size() - 1)
		_cam.global_transform = (frames[i][0] as Transform3D).interpolate_with(frames[j][0], t * FPS - float(i))
		if (frames[i] as Array).size() > 3:  # T794: the frame's field of view (a scoped player camera)
			_cam.fov = lerpf(float(frames[i][3]), float(frames[j][3]), t * FPS - float(i))
		_cam.make_current()
		if is_instance_valid(freeze) and freeze.visible:
			freeze.modulate.a = clampf(1.0 - (now - up) / XFADE_S, 0.0, 1.0)
			if now - up >= XFADE_S:
				freeze.visible = false
		await get_tree().process_frame
	# the last frame stays over the next shot while it starts (and the next arena builds), then fades
	if is_instance_valid(freeze) and not _stop and gen == _gen and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		freeze.texture = ImageTexture.create_from_image(get_viewport().get_texture().get_image())
		freeze.modulate.a = 1.0
		freeze.visible = true

func _feed(snap: Array, local_t: float) -> void:
	var tm: Array = _arena.get("_team_mechs")
	for entry in snap:
		var t: int = entry.get("team", -1)
		var i: int = entry.get("idx", -1)
		if t < 0 or t >= tm.size() or i < 0 or i >= (tm[t] as Array).size():
			continue
		var m = tm[t][i]
		if is_instance_valid(m):
			m.receive_snapshot(entry, local_t)
