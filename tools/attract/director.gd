extends Node
## T789 (user 2026-12-16: "the title screen should have a video ... Smooth crossfades of various elites at epic moments
## in battle, especially the more flashy abilities, various maps, and feature Pegasus prominently. The video length
## should last as long as the title screen soundtrack."): stages each shot in a live arena (elite squads, the star and
## its foes put face to face, the ability on cue, a scripted camera). T792 (user 2026-12-17: a 66 MB video was ~30x
## the whole game): it records state, not pixels -- per frame the camera, the arena's snapshot (the netcode's own) and
## every broadcast RPC (AttractNet) -- into res://attract/NN_Map.reel, which the title replays live (AttractReel.gd).
## Run it with tools/attract/record.sh. ATTRACT_FRAMES=1 also saves each frame as a JPG (contact sheets; needs a
## display). Total length = the theme's 91.2 s.

const AttractNet := preload("res://scripts/attract/AttractNet.gd")
const AttractStage := preload("res://scripts/attract/AttractStage.gd")
const CueInput := preload("res://tools/attract/cue_input.gd")
const FPS := 30.0
const XFADE_S := 0.6     # each shot runs this much longer, under the next one's fade-in (compose.gd)
const PREROLL_S := 0.7   # staged, not recorded: the bots turn to the fight first

# One stage per map: two squads of [elite pilot, mech, weapon family], then its shots. A shot: star = [team, slot],
# cam = orbit / dolly / low / crane / chase / wide, len = s on screen, at = which beacon it plays round, side = the
# camera on the star's left (-1) or right (1). T791 (user 2026-12-17: "have no jumps just straight up. Also more
# deaths, especially the Taurus one, and have him at full charge to get the red glow.. A few beacon captures. Eiger
# runs into his wall and looks silly. Swift should dash onto a beacon and then to cover."): `acts`, cued from the
# shot's start --
#   [t, "ability", dir]  the star's ability, moving `dir` (a jump or dash goes that way; "" = as it stands)
#   [t, "move", dir]     the star walks `dir` ("ai" = its bot again, "hold" = stands)
#   [t, "kill", j]       foe j goes down (the star's fire on it)
#   [t, "capture"]       the beacon it stands on nearly taken: it flips to the star's team a moment later
# dirs: foes / back / side / -side / beacon / cover (toward the nearest wall or trunk within 20 m). Also: capture = the star starts
# on an enemy-held beacon; back = how far behind the beacon / fight spot it starts (6); foe_near = foe 0 stands
# that far ahead of it (Taurus's ram victim). The star's bot never uses its ability on its own.
const STAGES := [
	{"map": "MathTemple", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "RIFLE"], ["Paragon", "Hippogriff", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Tempest", "Swift", "MG"], ["Corsair", "Taurus", "SHOTGUN"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "len": 6.5, "at": 0, "side": 1,
				"acts": [[1.2, "ability", "foes"], [3.0, "kill", 0], [3.8, "move", "ai"], [4.6, "kill", 1]]},
			{"star": [0, 3], "cam": "orbit", "len": 6.0, "at": 0, "side": -1,
				"acts": [[1.6, "ability", ""], [3.6, "kill", 2]]},
		]},
	{"map": "Glacier", "mode": "beacons",
		"blue": [["Inexorable", "Kanchenjunga", "INFERNO"], ["Halcyon", "Pegasus", "MISSILE"], ["Vantablack", "Slip", "SNIPER"], ["Paragon", "Kestrel", "LASER"], ["Bastion", "Everest", "LASER"]],
		"red": [["Deadlock", "Hippogriff", "MISSILE"], ["Obsidian", "Vesuvius", "MORTAR"], ["Nocturne", "Seeker", "SNIPER"], ["Corsair", "Hornet", "ROCKET"], ["Wraith", "Cesh", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "low", "len": 6.0, "at": 0, "side": 1,
				"acts": [[1.4, "ability", ""], [3.8, "kill", 0]]},
			{"star": [0, 1], "cam": "orbit", "len": 5.5, "at": 1, "side": 1, "capture": true, "back": 1.5,
				"acts": [[0.0, "move", "hold"], [0.8, "capture"], [3.0, "ability", "foes"], [4.4, "kill", 1]]},
		]},
	{"map": "Factory", "mode": "deathmatch",
		"blue": [["Inexorable", "Taurus", "SHOTGUN"], ["Bastion", "Eiger", "LASER"], ["Halcyon", "Pegasus", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Hornet", "MG"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Kestrel", "SHOTGUN"], ["Wraith", "Slip", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "orbit", "zoom": 0.7, "len": 5.5, "at": 0, "side": 1, "foe_near": 8.0,
				"acts": [[0.2, "ability", ""]]},
			{"star": [0, 1], "cam": "low", "len": 5.5, "at": 1, "side": 1,
				"acts": [[0.0, "move", "hold"], [0.9, "ability", ""], [1.2, "move", "back"], [2.2, "move", "-side"], [3.2, "move", "hold"], [3.9, "kill", 1]]},
		]},
	{"map": "Corvette", "mode": "deathmatch",
		"blue": [["Wraith", "Cesh", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "RIFLE"], ["Sable", "Hornet", "ROCKET"], ["Paragon", "Kestrel", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Bastion", "Heron", "LASER"], ["Corsair", "Vesuvius", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "chase", "len": 5.0, "at": 0, "side": -1,
				"acts": [[0.6, "ability", ""], [0.8, "move", "foes"], [3.0, "kill", 0], [3.6, "move", "ai"]]},
			{"star": [0, 1], "cam": "dolly", "len": 5.0, "at": 1, "side": 1,
				"acts": [[0.8, "ability", "foes"], [2.4, "ability", "side"], [3.2, "kill", 1]]},
		]},
	{"map": "Swamp", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "LASER"], ["Bastion", "Heron", "RIFLE"], ["Paragon", "Pegasus", "RIFLE"], ["Sable", "Cesh", "ARC"], ["Tempest", "Hornet", "MG"]],
		"red": [["Obsidian", "Denali", "MG"], ["Deadlock", "Vesuvius", "MORTAR"], ["Inexorable", "Taurus", "SHOTGUN"], ["Corsair", "Hippogriff", "MISSILE"], ["Wraith", "Slip", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "len": 5.5, "at": 0, "side": -1,
				"acts": [[0.9, "ability", "foes"], [3.4, "move", "ai"], [3.7, "kill", 0]]},
		]},
	{"map": "Caldera", "mode": "beacons",
		"blue": [["Obsidian", "Denali", "MG"], ["Halcyon", "Pegasus", "ARC"], ["Bastion", "Eiger", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Taurus", "INFERNO"], ["Deadlock", "Vesuvius", "MORTAR"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Hornet", "MISSILE"], ["Vantablack", "Seeker", "SNIPER"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "len": 5.5, "at": 0, "side": 1,
				"acts": [[1.0, "ability", ""], [2.8, "kill", 0], [4.2, "kill", 1]]},
			{"star": [0, 1], "cam": "orbit", "len": 6.0, "at": 1, "side": -1, "capture": true, "back": 1.5,
				"acts": [[0.0, "move", "hold"], [1.0, "capture"], [3.2, "ability", "foes"], [4.8, "kill", 0]]},
		]},
	{"map": "Giza", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"], ["Nocturne", "Seeker", "SNIPER"], ["Paragon", "Kestrel", "LASER"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Wraith", "Cesh", "SHOTGUN"], ["Corsair", "Taurus", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "wide", "len": 5.5, "at": 0, "side": 1,
				"acts": [[1.4, "ability", "foes"], [3.2, "kill", 0], [4.4, "kill", 2]]},
		]},
	{"map": "City", "mode": "deathmatch",
		"blue": [["Corsair", "Taurus", "SHOTGUN"], ["Halcyon", "Pegasus", "RIFLE"], ["Deadlock", "Hippogriff", "MISSILE"], ["Bastion", "Eiger", "LASER"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Sable", "Cesh", "ROCKET"], ["Wraith", "Hornet", "SHOTGUN"], ["Nocturne", "Seeker", "SNIPER"]],
		"shots": [
			{"star": [0, 0], "cam": "dolly", "len": 5.5, "at": 0, "side": -1, "foe_near": 8.0,
				"acts": [[0.2, "ability", ""]]},
		]},
	{"map": "Forest", "mode": "beacons",
		"blue": [["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "LASER"], ["Sable", "Cesh", "ARC"], ["Paragon", "Hippogriff", "MISSILE"], ["Bastion", "Eiger", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Denali", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Wraith", "Slip", "SHOTGUN"], ["Corsair", "Hornet", "ROCKET"]],
		"shots": [
			{"star": [0, 0], "cam": "orbit", "zoom": 0.6, "len": 5.0, "at": 0, "side": -1, "capture": true, "back": 13.0,
				"acts": [[0.0, "move", "hold"], [0.4, "ability", "beacon"], [0.9, "move", "beacon"], [1.5, "move", "hold"], [1.5, "capture"], [3.1, "ability", "cover"], [3.4, "move", "cover"], [4.6, "move", "hold"]]},
			{"star": [0, 1], "cam": "chase", "len": 5.2, "at": 1, "side": 1,
				"acts": [[1.4, "ability", "foes"], [3.0, "kill", 0], [3.6, "move", "ai"]]},
		]},
	{"map": "Badlands", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Inexorable", "Kanchenjunga", "INFERNO"], ["Paragon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Corsair", "Taurus", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "orbit", "len": 8.0, "at": 0, "side": 1,
				"acts": [[1.2, "kill", 0], [2.6, "ability", "foes"], [5.0, "kill", 1], [6.2, "kill", 2]]},
		]},
]

var _arena: Node
var _cam: Camera3D
var _shot_i := 0
var _net: AttractNet
var _rec: Dictionary  # this stage's recording
var _frames := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var only := OS.get_environment("ATTRACT_STAGE")  # a map name: just its shots (to try one out)
	_frames = OS.get_environment("ATTRACT_FRAMES") == "1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://attract"))
	await get_tree().process_frame
	_net = AttractNet.new()
	get_tree().set_multiplayer(_net)
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	Game.settings["bot_difficulty"] = 4
	for si in STAGES.size():
		var st: Dictionary = STAGES[si]
		if only != "" and st["map"] != only:
			_shot_i += (st["shots"] as Array).size()
			continue
		_rec = {"v": 1, "stage": st, "shots": []}
		await _stage(st)
		var path := "res://attract/%02d_%s.reel" % [si, st["map"]]
		var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
		f.store_var(_rec)
		f.close()
		print("[attract] wrote %s (%d bytes)" % [path, FileAccess.get_file_as_bytes(path).size()])
	var total := 0.0
	for st in STAGES:
		for sh in st["shots"]:
			total += float(sh["len"])
	print("[attract] recorded %d shots, %.1f s on screen" % [_shot_i, total])
	get_tree().quit(0)

func _stage(st: Dictionary) -> void:
	_arena = AttractStage.make(get_tree(), st)
	await AttractStage.settle(get_tree(), _arena)
	_net.log.clear()  # the build itself: the replay builds the same arena
	_beacon_seen.clear()
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.far = 1200.0
	_arena.add_child(_cam)
	await _wait(3.0)  # the bots' nav bake
	for sh in st["shots"]:
		await _shot(sh)
		_shot_i += 1
	_arena.queue_free()
	get_tree().paused = false
	await get_tree().process_frame
	await get_tree().process_frame

func _wait(s: float) -> void:
	var t := 0.0
	while t < s:
		await get_tree().process_frame
		t += 1.0 / FPS

func _mech(team: int, slot: int) -> Node3D:
	var n := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		if int(m.get("team")) == team and not m.get("is_dead"):
			if n == slot:
				return m
			n += 1
	return null

func _floor(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 8.0, p + Vector3.DOWN * 30.0)
	q.collision_mask = 1
	var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3) + Vector3.UP * 0.2 if not hit.is_empty() else p

func _put(m: Node3D, at: Vector3, face: Vector3) -> void:
	m.global_position = _floor(at)
	m.set("velocity", Vector3.ZERO)
	m.look_at(m.global_position + Vector3(face.x, 0.0, face.z), Vector3.UP)

## Stage: the star by the beacon (on it for a capture), two teammates beside it, the foes ~14 m ahead, every mech on
## a CueInput (its bot, the shot's cues on top); the bots turn to it (PREROLL_S, unrecorded); then the camera runs,
## frames are saved and the cues play.
func _shot(sh: Dictionary) -> void:
	var star := _mech(int(sh["star"][0]), int(sh["star"][1]))
	var beacons := get_tree().get_nodes_in_group("beacons")
	var beacon: Node3D = beacons[int(sh["at"]) % beacons.size()] if not beacons.is_empty() else null
	var c: Vector3 = beacon.global_position if beacon != null else Vector3.ZERO
	var mid := Vector3.ZERO
	var map := get_tree().get_first_node_in_group("map_scene")
	if map != null:
		var mc: Vector2 = map.get("center")
		mid = Vector3(mc.x, c.y, mc.y)
	var d := (mid - c) * Vector3(1, 0, 1)
	d = d.normalized() if d.length() > 2.0 else Vector3.FORWARD
	var side := d.cross(Vector3.UP).normalized()
	var capture := bool(sh.get("capture", false)) and beacon != null
	if not capture:
		c = c + side * 9.0  # off the beacon: its light beam stays out of the middle of the frame
	var team := int(sh["star"][0])
	_put(star, c - d * float(sh.get("back", 6.0)), d)
	var k := 0
	var foes: Array[Node3D] = []
	for m in get_tree().get_nodes_in_group("mechs"):
		if m.get("is_dead"):
			continue
		m.set("invincible", true)
		_cue(m).move = Vector3.INF
		_cue(m).ai_abilities = m != star
		if m == star:
			continue
		if int(m.get("team")) == team:
			if k < 2:  # beside it; for a capture well off to the sides (the camera circles the star)
				var w := 13.0 if capture else 10.0  # (behind it they filled the foreground of the cameras that start there)
				_put(m, c - d * (4.0 if capture else 2.0) + side * (w if k == 0 else -w), d)
			k += 1
		else:  # three in a row ahead, the rest behind them
			var j := foes.size()
			_put(m, c + d * (14.0 + 5.0 * float(j / 3)) + side * (float(j % 3) - 1.0) * 8.0, -d)
			foes.append(m)
	if sh.has("foe_near") and not foes.is_empty():  # Taurus's victim: standing in its path, not invincible
		_put(foes[0], star.global_position + d * float(sh["foe_near"]), -d)
		_cue(foes[0]).move = Vector3.ZERO
		foes[0].set("invincible", false)
		foes[0].set("health", minf(float(foes[0].get("health")), 200.0))
	if capture:  # the other team holds it; its foes stand and shoot (an elite capturer would walk in and retake it)
		for f in foes:
			_cue(f).move = Vector3.ZERO
			_cue(f).ai_abilities = false  # (a charging Taurus walked in all the same)
		beacon.set("owner_team", 1 - team)
		beacon.set("_capture_progress", 0.0)
		beacon.call("_set_state", beacon.call("_owner_state"), true)
	_cam.make_current()
	var s := star.global_position
	await _wait(PREROLL_S)
	var len := float(sh["len"]) + XFADE_S
	var dir := "res://build/attract/frames/s%02d" % _shot_i
	if _frames:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var rec := {"len": float(sh["len"]), "pre": _net.log.duplicate(), "f": []}  # pre: since the last shot (respawns, staging)
	_net.log.clear()
	_rec["shots"].append(rec)
	var acts: Array = (sh.get("acts", []) as Array).duplicate()
	var n := int(round(len * FPS))
	for f in n:
		var t := f / FPS
		var u := smoothstep(0.0, 1.0, t / len)
		while not acts.is_empty() and t >= float(acts[0][0]) and is_instance_valid(star):
			_act(acts.pop_front(), star, foes, d, side, beacon)
		if capture and int(beacon.get("owner_team")) == team:  # taken: it stays taken this shot (no bot walks in on it)
			beacon.process_mode = Node.PROCESS_MODE_DISABLED
		if is_instance_valid(star):
			s = s.lerp(star.global_position, 0.12)
		_frame_cam(String(sh["cam"]), s, d, side * float(sh["side"]), u, float(sh.get("zoom", 1.0)))
		_cam.make_current()
		_beacon_events()
		var snap: Array = _arena.call("snapshot_entries")
		for e in snap:
			e.erase("st")
		rec["f"].append([_cam.global_transform, snap, _net.log.duplicate()])
		_net.log.clear()
		if _frames:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/f%04d.jpg" % [dir, f], 0.98)
		await get_tree().process_frame
	if beacon != null:
		beacon.process_mode = Node.PROCESS_MODE_INHERIT
	print("[attract] shot %d (%s, %s) %d frames" % [_shot_i, sh["cam"], star.get_meta("spawn")[0].get_file() if is_instance_valid(star) else "?", n])

## A beacon's state and capture ring as a client hears them: a live match streams them (Beacon._set_state /
## _stream_progress, gated on Game.mp_live), a single-player one doesn't, so they're logged here when they change.
var _beacon_seen := {}

func _beacon_events() -> void:
	for b in get_tree().get_nodes_in_group("beacons"):
		var path := String(b.get_path())
		var st := [int(b.get("owner_team")), int(b.get("state")), float(b.get("_capture_progress")), int(b.get("_capturing_team"))]
		var was: Array = _beacon_seen.get(path, [])
		if was.is_empty() or was[0] != st[0] or was[1] != st[1]:
			_net.log.append([path, "_sync_state", [st[0], st[1], st[2]]])
		if was.is_empty() or absf(float(was[2]) - st[2]) > 0.005 or was[3] != st[3]:
			_net.log.append([path, "_sync_progress", [st[2], st[3]]])
		_beacon_seen[path] = st

func _cue(m: Node) -> Node:
	var src: Node = m.get("_input_source")
	if src != null and src.get_script() == CueInput:
		return src
	var cue: Node = CueInput.new()
	cue.ai = src
	cue.mech = m
	_arena.add_child(cue)
	m.call("set_input_source", cue)
	return cue

func _act(a: Array, star: Node3D, foes: Array[Node3D], d: Vector3, side: Vector3, beacon: Node3D) -> void:
	match String(a[1]):
		"move":
			_cue(star).move = _dir(String(a[2]), star, d, side, beacon)
		"ability":
			var w := _dir(String(a[2]), star, d, side, beacon)
			if w != Vector3.INF:
				_cue(star).move = w
				star.set("_desired_move_dir", w)  # a jump carries it; a dash reads the move
			var ab: Array = star.get("_abilities")
			if not ab.is_empty():
				star.call("_activate_ability", ab[0])
			if star.get("_charge"):  # Taurus: the full level's red glow and ram
				star.set("_charge_l0", 1.0)
		"kill":
			var j := int(a[2])
			if j < foes.size() and is_instance_valid(foes[j]) and not foes[j].get("is_dead"):
				foes[j].set("invincible", false)
				foes[j].call("take_damage", 1.0e6, star)
		"capture":
			if beacon != null:
				beacon.set("_capturing_team", int(star.get("team")))
				beacon.set("_capture_progress", 0.88)

## A cue's world direction from the star: "" / "ai" = none (Vector3.INF), "hold" = stand.
func _dir(tok: String, star: Node3D, d: Vector3, side: Vector3, beacon: Node3D) -> Vector3:
	match tok:
		"foes": return d
		"back": return -d
		"side": return side
		"-side": return -side
		"hold": return Vector3.ZERO
		"beacon":
			if beacon != null:
				var v := (beacon.global_position - star.global_position) * Vector3(1, 0, 1)
				return v.normalized() if v.length() > 0.5 else Vector3.ZERO
		"cover":
			var best := Vector3.INF
			var best_r := 1.0e9
			var ex: Array[RID] = []
			for m in get_tree().get_nodes_in_group("mechs"):
				ex.append((m as CollisionObject3D).get_rid())
			var from := star.global_position + Vector3.UP * 1.5
			for i in 16:
				var v := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0)
				var q := PhysicsRayQueryParameters3D.create(from, from + v * 20.0)
				q.exclude = ex
				var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty():
					var r := from.distance_to(hit["position"])
					if r > 3.0 and r < best_r:
						best_r = r
						best = v
			return best if best != Vector3.INF else -side
	return Vector3.INF

func _frame_cam(kind: String, s: Vector3, d: Vector3, side: Vector3, u: float, zoom := 1.0) -> void:
	var up := Vector3.UP
	var pos: Vector3
	var look: Vector3
	match kind:
		"orbit":  # a slow arc round the star from behind its shoulder to its flank
			var a := lerpf(-0.9, 0.5, u)
			var r := (-d).rotated(up, a * signf(side.dot(d.cross(up)) + 0.001))
			pos = s + r * 11.0 * zoom + up * 4.0 * zoom
			look = s + d * 4.0 + up * 1.5
		"dolly":  # pushing in from behind, toward the fight
			pos = s - d * lerpf(16.0, 7.0, u) + side * lerpf(5.0, 3.0, u) + up * lerpf(5.0, 3.0, u)
			look = s + d * 8.0 + up * 1.5
		"low":  # down by its feet, alongside, looking up past it at the foes
			pos = s + side * 6.0 + up * 0.8 - d * lerpf(3.0, -1.0, u)
			look = s + d * 6.0 + up * 2.5
		"crane":  # rising up and back over it
			pos = s - d * lerpf(6.0, 13.0, u) + side * 2.0 + up * lerpf(1.5, 12.0, u)
			look = s + d * 5.0 + up * 1.0
		"chase":  # over its shoulder
			pos = s - d * 7.0 + side * 1.6 + up * 3.4
			look = s + d * 20.0 + up * 1.0
		_:  # "wide": the whole fight from high on the flank, drifting
			pos = s + d * 6.0 + side * lerpf(24.0, 18.0, u) - d * lerpf(14.0, 6.0, u) + up * 13.0
			look = s + d * 9.0
	# a wall between the camera and the star: come in to just this side of it (no shots from inside scenery)
	var from := s + up * 2.0
	var q := PhysicsRayQueryParameters3D.create(from, pos)
	q.collision_mask = 1
	var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		pos = (hit["position"] as Vector3).lerp(from, 0.08)
	_cam.global_position = pos
	_cam.look_at(look, up)
