extends Node
## T789 (user 2026-12-16: "the title screen should have a video ... Smooth crossfades of various elites at epic moments
## in battle, especially the more flashy abilities, various maps, and feature Pegasus prominently. The video length
## should last as long as the title screen soundtrack."): stages each shot in a live arena (elite squads, the star and
## its foes put face to face, the ability on cue, a scripted camera). T792 (user 2026-12-17: a 66 MB video was ~30x
## the whole game): it records state, not pixels -- per frame the camera, the arena's snapshot (the netcode's own) and
## every broadcast RPC (AttractNet) -- into res://attract/NN_Map.reel, which the title replays live (AttractReel.gd).
## Run it with tools/attract/record.sh. ATTRACT_FRAMES=1 also saves each frame as a JPG (contact sheets; needs a
## display). Total length = the theme's 91.2 s. T796 (user 2026-12-18: "autodebug the shots"): every shot is judged as it's
## recorded (judge()) and a stage with a faulty shot is shot again, the best of ATTRACT_TAKES (3) kept; "[critic]" lines.

const AttractNet := preload("res://scripts/attract/AttractNet.gd")
const AttractStage := preload("res://scripts/attract/AttractStage.gd")
const CueInput := preload("res://tools/attract/cue_input.gd")
const FPS := 30.0
const XFADE_S := 0.6     # each shot runs this much longer, under the next one's fade-in (compose.gd)
const PREROLL_S := 0.7   # staged, not recorded: the bots turn to the fight first
# m their ability carries them at least in LEAP_S (T800: a leap is ~11 m (Pegasus) / ~14 m (Kanchenjunga) in the
# open; one that hit a wall mid-arc still went 5 m, and the user saw it "blocked again")
const LEAPERS := {"Pegasus": 7.5, "Kanchenjunga": 9.5, "Swift": 3.0, "Taurus": 3.0}
const LEAP_S := 2.2  # the windup and the whole arc
const SHAKE := 50.0  # deg/s^2: the camera's mean turn jerk past this shakes (T800: the user's "steadier" shots ran 60-140, the good ones <= 35)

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
	{"map": "Forest", "mode": "beacons",
		"blue": [["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "LASER"], ["Sable", "Cesh", "ARC"], ["Paragon", "Hippogriff", "MISSILE"], ["Bastion", "Eiger", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Denali", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Wraith", "Slip", "SHOTGUN"], ["Corsair", "Hornet", "ROCKET"]],
		"shots": [
			# user 2026-12-17: "Shot 15 is perfect as is. Make it first in the new sequence." (its kill as it was: "drop")
			{"star": [0, 1], "cam": "chase", "len": 5.2, "at": 1, "side": 1,
				"acts": [[1.4, "ability", "foes"], [3.0, "drop", 0], [3.6, "move", "ai"]]},
			{"star": [0, 0], "cam": "orbit", "zoom": 0.6, "len": 5.0, "at": 0, "side": -1, "capture": true, "back": 13.0,
				"acts": [[0.0, "move", "hold"], [0.4, "ability", "beacon"], [0.9, "move", "beacon"], [1.5, "move", "hold"], [1.5, "capture", 0.2], ["flip+0.2", "ability", "cover"], ["flip+0.5", "move", "cover"], ["flip+1.7", "move", "hold"]]},  # user: "capture shouldn't be instant" (most of the ring left: ~1.2 s with the pilot's capture skill)
		]},
	{"map": "MathTemple", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "RIFLE"], ["Paragon", "Hippogriff", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Tempest", "Swift", "MG"], ["Corsair", "Taurus", "SHOTGUN"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "len": 6.5, "at": [2, 3, 1], "side": 1, "zoom": 0.6,  # T796: at 0 it was boxed in by glass walls (2: clean)
				"acts": [[1.2, "ability", "open"], [3.0, "kill", 0], [3.4, "move", "side"], [4.6, "kill", 1], [5.3, "move", "foes"]]},  # user: it did nothing after firing
			{"star": [0, 3], "cam": "orbit", "len": 6.0, "at": [0, 2, 3], "side": -1,  # T800: "leap is blocked again" (at 0)
				"acts": [[1.6, "ability", "open"], [3.6, "kill", 2]]},  # user: its leaps were blocked / straight up -> forward, clear
		]},
	{"map": "Glacier", "mode": "beacons", "seed": 3,  # T800: the kept take's seed
		"blue": [["Inexorable", "Kanchenjunga", "INFERNO"], ["Halcyon", "Pegasus", "MISSILE"], ["Vantablack", "Slip", "SNIPER"], ["Paragon", "Kestrel", "LASER"], ["Bastion", "Everest", "LASER"]],
		"red": [["Deadlock", "Hippogriff", "MISSILE"], ["Obsidian", "Vesuvius", "MORTAR"], ["Nocturne", "Seeker", "SNIPER"], ["Corsair", "Hornet", "ROCKET"], ["Wraith", "Cesh", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "low", "len": 6.0, "at": 0, "side": 1, "zoom": 1.3,  # T800: "camera is a little odd" (it ended cut off by the frame, 4 m off)
				"acts": [[1.4, "ability", "open"], [3.8, "kill", 0], [5.0, "eye", 1]]},  # T800: (it walked on down its leap's line)
			# user 2026-12-17: "Shorten 4; jump immediately after beacon change, volley of missiles to kill the hornet,
			# don't kill the seeker, remove the cesh from this snippet."
			{"star": [0, 1], "cam": "orbit", "len": 4.5, "at": 1, "side": 1, "capture": true, "back": 1.5, "absent": ["Cesh"],
				"acts": [[0.0, "move", "hold"], [0.5, "capture"], ["flip", "ability", "foes"], ["flip+1.0", "kill", "Hornet"]]},
		]},
	{"map": "Factory", "mode": "deathmatch", "seed": 3,
		"blue": [["Inexorable", "Taurus", "SHOTGUN"], ["Bastion", "Eiger", "LASER"], ["Halcyon", "Pegasus", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Hornet", "MG"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Kestrel", "SHOTGUN"], ["Wraith", "Slip", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "orbit", "zoom": 0.7, "len": 5.5, "at": 0, "side": 1, "foe_near": 8.0,
				"acts": [[0.2, "ability", ""], [2.2, "move", "foes"], [2.4, "kill", 1], [3.0, "move", "ai"], [4.2, "kill", 2]]},  # user: after the ram, shoot somebody else; T800: not walk straight on after it
			{"star": [0, 1], "cam": "low", "len": 5.5, "at": 1, "side": 1, "turn": 35.0,  # T800: round onto the Eiger
				"acts": [[0.0, "move", "hold"], [0.9, "ability", ""], [1.2, "move", "back"], [2.2, "move", "-side"], [3.2, "move", "hold"], [3.9, "drop", 1]], "waive": ["idle", "view", "edge"]},  # user 2026-12-17: "6 is good as is"
		]},
	{"map": "Corvette", "mode": "beacons", "seed": 2,
		"blue": [["Wraith", "Cesh", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "RIFLE"], ["Sable", "Hornet", "ROCKET"], ["Paragon", "Kestrel", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Bastion", "Heron", "LASER"], ["Corsair", "Vesuvius", "SHOTGUN"]],
		"shots": [
			# user 2026-12-17: "7 should have the cesh stealthing, sneaking onto a beacon that's guarded but not occupied,
			# then sneaking away. No deaths." + "Don't make the stealth too cheesy. Have it be a corner beacon with enemies
			# facing toward the center away from the beacon." -- a corner alcove; the guards just outside its zone on the
			# middle's side, watching the middle; the Cesh comes in from the side corridor behind them
			{"star": [0, 0], "cam": "orbit", "len": 5.0, "at": 1, "side": -1, "capture": true, "back": 8.0,
				"guards": 8.0, "sneak_from": 10.0, "hold_fire": true, "unseen": true,  # user 2026-12-18: "doesn't work at all"
				"acts": [[0.0, "move", "hold"], [0.5, "onto_beacon"], ["flip+0.3", "move", "back"]]},
			# user 2026-12-22: "10 is totally messed up" (the dolly fell 20 m behind its dashes down the corridor, the
			# drop behind a crate): over its shoulder, a dash at them, a kill, a dash aside, a kill
			{"star": [0, 1], "cam": "chase", "len": 5.0, "at": 0, "side": 1,  # (at 1 its foes were round a corner; 2, 3: walled off)
				"acts": [[0.6, "ability", "open"], [1.4, "kill", 0], [2.6, "ability", "side"], [3.4, "kill", 1]]},
		]},
	{"map": "Caldera", "mode": "beacons",
		"blue": [["Obsidian", "Denali", "MG"], ["Halcyon", "Pegasus", "ARC"], ["Bastion", "Eiger", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Taurus", "INFERNO"], ["Deadlock", "Vesuvius", "MORTAR"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Hornet", "MISSILE"], ["Vantablack", "Seeker", "SNIPER"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "len": 5.5, "at": 0, "side": 1,
				"acts": [[1.0, "ability", ""], [2.8, "drop", 0], [4.2, "drop", 1]], "waive": ["idle"]},  # user 2026-12-17: "10 is great also" (kills as they were; anchored, it stands)
			{"star": [0, 1], "cam": "orbit", "zoom": 0.7, "len": 6.0, "at": 1, "side": -1, "capture": true, "back": 1.5,  # T800: closer (its arc read small)
				"acts": [[0.0, "move", "hold"], [1.0, "capture"], ["flip+0.3", "move", "side"], [2.4, "eye", "Hornet"], [3.2, "ability", "foes"], [3.8, "kill", "Hornet"]]},  # T800: firing as it goes, at a foe it can lock (it was the Cesh: cloaked, no lock, no arc)  # user: firing before it lands (T796: it stood on the taken beacon 2.5 s)
		]},
	{"map": "Giza", "mode": "beacons", "seed": 3,  # user 2026-12-22: 13, 14 good (seed 3's take)
		"blue": [["Halcyon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"], ["Nocturne", "Seeker", "SNIPER"], ["Paragon", "Everest", "MG"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Wraith", "Cesh", "SHOTGUN"], ["Corsair", "Taurus", "SHOTGUN"]],
		"shots": [
			# user 2026-12-17: "12 is great as is, except just delete the Pegasus (no star on this one) and the Kanch
			# doesn't die but fires at the Seeker."
			{"star": [0, 0], "cam": "wide", "len": 5.5, "at": 0, "side": 1, "no_star": true,
				"acts": [[0.0, "foe_aim", 0, "Seeker"], [4.4, "drop", 2]]},
			# T795 (user 2026-12-17: "an Everest machine-gunning down opponents on Giza's middle beacon while taking heavy
			# fire from the front"): it holds the middle beacon behind its shield, its mates far back so the foes' fire
			# is all on it, and mows them down
			{"star": [0, 3], "cam": "orbit", "len": 5.5, "at": "middle", "on_beacon": true, "back": 0.0, "side": 1,
				"mates_back": 22.0,
				"acts": [[0.0, "move", "hold"], [0.8, "kill", 0], [2.3, "kill", 1], [3.8, "kill", 2]]},
		]},
	{"map": "Badlands", "mode": "beacons", "seed": 2, "fixed_seed": true,  # T800: seed 2's ruins (the user's 15: at seed 4 the scope looked down over its own back)
		"blue": [["Halcyon", "Pegasus", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Vantablack", "Vesuvius", "PATIENCE"], ["Paragon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Corsair", "Taurus", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			# T794 (user 2026-12-17: "a Vesuvius patience snipe on badlands; camera where a player's camera would be, kill a
			# Hornet from maximum range"): its own camera, scoped in, the trigger up while its three Patience guns
			# charge, one volley at a Hornet ~285 m off (the gun reaches 300 m from the camera, a few m behind)
			{"star": [0, 2], "cam": "player", "len": 6.5, "at": 0, "side": 1, "snipe": 285.0, "foe_mech": "Hornet",
				"hold_fire": true, "scope": [0.6, 2.4, 4.0],
				"acts": [[0.0, "move", "hold"], [0.0, "aim", 0], [3.4, "fire"]]},
			{"star": [0, 0], "cam": "orbit", "len": 8.0, "at": 0, "side": 1,
				"acts": [[1.2, "kill", 0], [2.6, "ability", "foes"], [5.0, "kill", 1], [5.8, "eye", 0], [5.8, "move", "ai"]]},  # (0's stand-in is 2, the Taurus: the Everest's shield takes it all; T800: a third kill, at the Swift, went off the frame on every seed)
		]},
]

var _arena: Node
var _cam: Camera3D
var _shot_i := 0
var _net: AttractNet
var _rec: Dictionary  # this stage's recording
var _frames := false
var _take := 0
var _fails: Array[String] = []  # this take's judge() findings, "shot N: ..."
var _dropped := {}  # this shot's "drop" victims (a cued death the user liked as it was)
var _kill_w := 0.0  # T796: how far the camera has turned to frame the kill (0..1)
var _victim := Vector3.ZERO
var _kill_look := 0.5  # how far the look turns to the kill's midpoint (the shot's "kill_look")
var _hurt0 := 0.0  # T797: the star's damage so far (an unseen sneak takes none)
var _cam_at := Vector3.INF  # T796: where the camera is easing to (INF: the shot's first frame)
var _look_at := Vector3.INF
var _cam_v := Vector3.ZERO
var _look_v := Vector3.ZERO
const CAM_W := 6.0  # rad/s: the camera spring's stiffness (lags ~0.3 s behind a mover)
var _cam_pick := Vector2.ZERO  # T800: the clear spot it swung to, [deg round the star, m up]
var _home_t := 0  # frames its own spot has been clear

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
	var all_fails: Array[String] = []
	for si in STAGES.size():
		var st: Dictionary = STAGES[si]
		if (only == "drafts" and not st.get("draft", false)) or (only != "" and only != "drafts" and st["map"] != only):
			_shot_i += (st["shots"] as Array).size()
			continue
		var takes := int(OS.get_environment("ATTRACT_TAKES")) if OS.get_environment("ATTRACT_TAKES") != "" else 3
		var first := _shot_i
		var best := {}
		var best_fails: Array[String] = []
		var best_take := -1
		for take in maxi(takes, 1):
			_shot_i = first
			_take = take
			_fails.clear()
			_rec = {"v": 1, "stage": st, "shots": []}
			# T800: "fixed_seed": the stage (its map's random props: Badlands' ruins) always on its seed
			var sd := int(st.get("seed", 1)) + (0 if st.get("fixed_seed", false) else take)  # T796 (user: "keep the seeds so it can be the same every time")
			seed(sd)  # the global RNG: the match seed (Match.start), every bot's stream and the rest come from it
			await _stage(st)
			print("[critic] %s take %d (seed %d): %d faults" % [st["map"], take + 1, sd, _fails.size()])
			if best_take < 0 or _fails.size() < best_fails.size():
				best = _rec
				best_fails = _fails.duplicate()
				best_take = take
			if best_fails.is_empty():
				break
		_rec = best
		all_fails.append_array(best_fails)
		if _frames:  # the kept take's frames as frames/sNN (compose.gd), the rest gone
			var root := ProjectSettings.globalize_path("res://build/attract/frames")
			for i in range(first, _shot_i):
				OS.execute("rm", ["-rf", "%s/s%02d" % [root, i]])
				DirAccess.rename_absolute("%s/t%d/s%02d" % [root, best_take, i], "%s/s%02d" % [root, i])
			for take in maxi(takes, 1):
				OS.execute("rm", ["-rf", "%s/t%d" % [root, take]])
			for i in range(first, _shot_i):
				_sheet(i)
		var path := "res://attract/%02d_%s.reel" % [si, st["map"]]
		if st.get("draft", false):
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/attract/drafts"))
			path = "res://build/attract/drafts/%02d_%s.reel" % [si, st["map"]]
		var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
		f.store_var(_rec)
		f.close()
		print("[attract] wrote %s (%d bytes)" % [path, FileAccess.get_file_as_bytes(path).size()])
	var total := 0.0
	for st in STAGES:
		if not st.get("draft", false):
			for sh in st["shots"]:
				total += float(sh["len"])
	print("[attract] recorded %d shots, %.1f s on screen" % [_shot_i, total])
	print("[critic] %s" % ("every shot clean" if all_fails.is_empty() else "%d faults kept:\n  %s" % [all_fails.size(), "\n  ".join(all_fails)]))
	get_tree().quit(0)

## T798: a shot's picture sheet for the visual review pass -- 8 frames evenly across it, left to right then down,
## 320x180 each (build/attract/sheets/sNN.jpg).
func _sheet(i: int) -> void:
	var root := ProjectSettings.globalize_path("res://build/attract")
	var files := Array(DirAccess.get_files_at("%s/frames/s%02d" % [root, i]))
	files.sort()
	if files.is_empty():
		return
	var sheet := Image.create(1280, 360, false, Image.FORMAT_RGB8)
	for k in 8:
		var img := Image.load_from_file("%s/frames/s%02d/%s" % [root, i, files[int((files.size() - 1) * k / 7.0)]])
		img.convert(Image.FORMAT_RGB8)
		img.resize(320, 180, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(img, Rect2i(0, 0, 320, 180), Vector2i((k % 4) * 320, (k / 4) * 180))
	DirAccess.make_dir_recursive_absolute(root + "/sheets")
	sheet.save_jpg("%s/sheets/s%02d.jpg" % [root, i], 0.85)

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
	var beacon: Node3D = null
	if not beacons.is_empty():
		var at = sh["at"]
		if at is Array:  # T796: a list -- each retake plays round the next (the critic keeps the take that works)
			at = at[_take % at.size()]
		beacon = beacons[int(at) % beacons.size()] if at is int else _middle_beacon(beacons)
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
	if not capture and not sh.get("on_beacon", false):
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
		_cue(m).aim = null
		_cue(m).hold_fire = false
		_cue(m).ai_abilities = m != star
		if m == star:
			continue
		if int(m.get("team")) == team:
			if k < 2:  # beside it; for a capture well off to the sides (the camera circles the star)
				var w := 13.0 if capture else (16.0 if sh["cam"] == "low" else 10.0)  # (behind it they filled the foreground of the cameras that start there; T800: a low camera sits 8 m out)
				var back := float(sh.get("mates_back", 4.0 if capture else 2.0))  # T795: far back, the foes' fire is all on the star
				_put(m, c - d * back + side * (w if k == 0 else -w), d)
			k += 1
		else:  # three in a row ahead, the rest behind them
			var j := foes.size()
			_put(m, c + d * (14.0 + 5.0 * float(j / 3)) + side * (float(j % 3) - 1.0) * 8.0, -d)
			foes.append(m)
	for m in foes.duplicate():  # out of this shot altogether: far behind the camera, standing
		if _kind(m) in sh.get("absent", []):
			_put(m, c - d * 180.0, d)
			_cue(m).move = Vector3.ZERO
			_cue(m).ai_abilities = false
			foes.erase(m)
	if sh.has("foe_mech"):  # T794: this kind of foe is foe 0 (the snipe's Hornet)
		foes.sort_custom(func(a: Node3D, b: Node3D) -> bool:
			return _kind(a) == sh["foe_mech"] and _kind(b) != sh["foe_mech"])
	if sh.has("snipe"):  # T794: star and foe 0 that far apart, in sight of each other; the others round foe 0
		var sc := star.get("camera") as Node3D  # the gun fires down the camera's line, from the camera
		var cam_local: Vector3 = star.global_transform.basis.orthonormalized().inverse() * (sc.global_position - star.global_position) \
				if sc != null else Vector3(0.0, 3.0, 6.0)
		var pair := _long_pair(float(sh["snipe"]), cam_local)
		if not pair.is_empty():
			d = ((pair[1] - pair[0]) * Vector3(1, 0, 1)).normalized()
			side = d.cross(Vector3.UP).normalized()
			_put(star, pair[0], d)
			var mk := 0
			for m in get_tree().get_nodes_in_group("mechs"):
				if m != star and not m.get("is_dead") and int(m.get("team")) == team and mk < 2:
					_put(m, pair[0] - d * 3.0 + side * (7.0 if mk == 0 else -7.0), d)
					mk += 1
			for j in foes.size():
				_put(foes[j], pair[1] + side * (0.0 if j == 0 else (10.0 if j % 2 == 1 else -10.0)) + d * 6.0 * float((j + 1) / 2), -d)
			_cue(foes[0]).move = Vector3.ZERO  # where the sight line is (walking, it went behind a ridge)
			_cue(foes[0]).ai_abilities = false
			print("[attract] snipe %.0f m" % pair[0].distance_to(pair[1]))
		else:
			push_warning("[attract] no %s m line of sight on this map" % sh["snipe"])
	if sh.has("foe_near") and not foes.is_empty():  # Taurus's victim: standing in its path, not invincible
		_put(foes[0], star.global_position + d * float(sh["foe_near"]), -d)
		_cue(foes[0]).move = Vector3.ZERO
		foes[0].set("invincible", false)
		foes[0].set("health", minf(float(foes[0].get("health")), 200.0))
	if sh.has("guards") and beacon != null:  # outside its zone on the middle's side, watching the middle (away from it)
		var bp := beacon.global_position
		for j in foes.size():
			var g := float(sh["guards"])
			var at_g: Vector3 = [bp + d * g + side * 4.0, bp + d * g - side * 4.0, bp + d * (g + 4.0)][j] if j < 3 \
				else bp + d * 24.0 + side * (6.0 if j % 2 == 0 else -6.0)
			_put(foes[j], at_g, d)
	if sh.has("sneak_from") and beacon != null:  # in from the side (a corridor behind the guards), not past their faces
		var bp := beacon.global_position
		var best := Vector3.INF
		var best_s := -1.0
		for i in 24:
			var v := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
			var from := _floor(bp + v * float(sh["sneak_from"]))
			var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.5, bp + Vector3.UP * 1.5)
			q.collision_mask = 1
			if absf(from.y - bp.y) > 1.5 or not _cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				continue
			var sc := 1.0 - absf(v.dot(d))  # side on: across the middle's line, not from it or the hull
			if sc > best_s:
				best_s = sc
				best = from
		if best != Vector3.INF:
			_put(star, best, (bp - best) * Vector3(1, 0, 1))
	if sh.get("unseen", false) and beacon != null:  # T797: a sneak the guards never see
		# cloaked before the preroll (the guards had seen it), its mates out in the middle past the guards (they
		# turned to them -- behind the beacon, that was facing the Cesh), the guards extras who never notice
		var bp := beacon.global_position
		var mk := 0
		for m in get_tree().get_nodes_in_group("mechs"):
			if m != star and not m.get("is_dead") and int(m.get("team")) == team:
				_put(m, bp + d * (float(sh.get("guards", 8.0)) + 30.0) + side * (8.0 if mk % 2 == 0 else -8.0) * (1 + mk / 2), -d)
				mk += 1
		var ab: Array = star.get("_abilities")
		if not ab.is_empty():
			star.call("_activate_ability", ab[0])
		for f in foes:
			var ai: Node = _cue(f).ai
			if ai != null:
				ai.set("difficulty", 0)  # NOTICE_RATE[0]: never sees through stealth
				ai.set("_target", null)
				(ai.get("_spotted") as Dictionary).clear()
	if capture:  # the other team holds it; its foes stand and shoot (an elite capturer would walk in and retake it)
		for f in foes:
			_cue(f).move = Vector3.ZERO
			_cue(f).ai_abilities = false  # (a charging Taurus walked in all the same)
		beacon.set("owner_team", 1 - team)
		beacon.set("_capture_progress", 0.0)
		beacon.call("_set_state", beacon.call("_owner_state"), true)
	var anchor := star.global_position  # no_star: the camera frames the star's staged spot, the star itself parked
	if sh.get("no_star", false):
		_put(star, c - d * 180.0, d)
		_cue(star).move = Vector3.ZERO
	_cue(star).hold_fire = bool(sh.get("hold_fire", false))  # T794: Patience charges while the trigger is up
	_cue(star).aim = null
	_cue(star).look_only = false
	_cue(star).fire_now = false
	_cam.make_current()
	var s := anchor
	var star_cam := star.get_node_or_null("Torso/CameraArm/Camera3D") as Camera3D
	var base_fov := star_cam.fov if star_cam != null else 60.0
	await _wait(PREROLL_S)
	var len := float(sh["len"]) + XFADE_S
	var dir := "res://build/attract/frames/t%d/s%02d" % [_take, _shot_i]
	if _frames:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var rec := {"len": float(sh["len"]), "pre": _net.log.duplicate(), "f": []}  # pre: since the last shot (respawns, staging)
	_net.log.clear()
	_rec["shots"].append(rec)
	var acts: Array = (sh.get("acts", []) as Array).duplicate()
	var n := int(round(len * FPS))
	var flip_t := -1.0  # when the captured beacon turned (acts timed "flip" / "flip+s" wait for it)
	_onto = false
	_aim_only = false
	_cam_at = Vector3.INF
	_look_at = Vector3.INF
	_cam_pick = Vector2.ZERO
	_home_t = 0
	_kill_w = 0.0
	_fire_until = -1.0
	_dropped.clear()
	_nohit.clear()
	_meant = null
	_acts = acts
	var smp: Array = []  # T796: what judge() sees, a frame at a time
	_hurt0 = float(star.get("damage_taken_total")) + float(star.get("shield_blocked_total"))
	var abil: Array = []
	var up := {}  # mech -> standing at the last frame
	for m in get_tree().get_nodes_in_group("mechs"):
		up[m] = not m.get("is_dead")
	for f in n:
		var t := f / FPS
		var u := smoothstep(0.0, 1.0, t / len)
		if _onto and is_instance_valid(star) and beacon != null:
			var to_b := (beacon.global_position - star.global_position) * Vector3(1, 0, 1)
			if to_b.length() < 2.5:  # well inside the zone (6 m): a guard in the way left it short of 1.2 m
				_onto = false
				_cue(star).move = Vector3.ZERO
				_act([t, "capture"], star, foes, d, side, beacon)
			else:
				_cue(star).move = to_b.normalized()
		if flip_t < 0.0 and capture and int(beacon.get("owner_team")) == team:
			flip_t = t
		while not acts.is_empty() and t >= _act_t(acts[0][0], flip_t) and is_instance_valid(star):
			if acts[0][1] == "ability":
				abil.append(t)
			_act(acts.pop_front(), star, foes, d, side, beacon)
		if capture and int(beacon.get("owner_team")) == team:  # taken: it stays taken this shot (no bot walks in on it)
			beacon.process_mode = Node.PROCESS_MODE_DISABLED
		if is_instance_valid(star) and not sh.get("no_star", false):
			s = s.lerp(star.global_position, 0.12)
		if _fire_until >= 0.0 and t >= _fire_until:
			_cue(star).fire_now = false
			_fire_until = -1.0
		if String(sh["cam"]) == "player" and star_cam != null and is_instance_valid(star):
			# T794: the star's own camera, as its player sees it; scope = [from s, to s, zoom] (the scope skill)
			var sc: Array = sh.get("scope", [0.0, 0.0, 1.0])
			var z := lerpf(1.0, float(sc[2]), smoothstep(float(sc[0]), maxf(float(sc[1]), float(sc[0]) + 0.01), t))
			star.set("scope_zoom", z)
			star_cam.fov = base_fov / z
			_cam.global_transform = star_cam.global_transform
			_cam.fov = star_cam.fov
		else:
			# T796: a kill under way: the camera looks between the star and its victim (cued kills died off frame)
			var tg = _cue(star).get("aim") if is_instance_valid(star) else null
			var on_kill: bool = is_instance_valid(tg) and not tg.get("is_dead") and not sh.get("no_star", false)
			if on_kill:
				_victim = tg.global_position if _kill_w <= 0.0 else _victim.lerp(tg.global_position, 0.15)
			_kill_w = move_toward(_kill_w, 1.0 if on_kill else 0.0, 1.0 / (0.6 * FPS))
			_kill_look = float(sh.get("kill_look", 0.5))
			_frame_cam(String(sh["cam"]), s, d, side * float(sh["side"]), u, float(sh.get("zoom", 1.0)), float(sh.get("turn", 0.0)))
		_cam.make_current()
		_beacon_events()
		if is_instance_valid(star):
			_keep_kill_in_sight(star, foes, 1.0 / FPS)
		if OS.get_environment("ATTRACT_DEBUG") == "1" and f % 15 == 0 and is_instance_valid(star):
			var cq: Node = _cue(star)
			var tg = cq.get("aim")
			var sc2 := star.get("camera") as Camera3D
			if sc2 != null and is_instance_valid(tg):
				var fw := -sc2.global_transform.basis.z
				var rel: Vector3 = tg.call("center_mass") - sc2.global_position
				var q2 := PhysicsRayQueryParameters3D.create(sc2.global_position, sc2.global_position + fw * 300.0)
				q2.exclude = star.call("get_exclude_rids")
				var hh := star.get_world_3d().direct_space_state.intersect_ray(q2)
				print("[dbg]   miss=%.2f m  ray hits %s at %.0f m  cam->tgt %.0f m" % [rel.cross(fw).length(), hh["collider"].name if not hh.is_empty() else "nothing",
					sc2.global_position.distance_to(hh["position"]) if not hh.is_empty() else 0.0, rel.length()])
			print("[dbg] t=%.1f lock=%s guns=%s" % [t, star.get("locked_target").name if is_instance_valid(star.get("locked_target")) else "-",
				star.call("get_weapons").map(func(w): return "%s:%s" % [w.get_script().resource_path.get_file(), w.get("ammo")])])
			print("[dbg] t=%.1f aim=%s on=%s fire=%s tgt_hp=%s dist=%.0f ammo=%s" % [t, tg.name if is_instance_valid(tg) else "-", cq.get("_on"),
				cq.is_firing_primary(), tg.get("health") if is_instance_valid(tg) else "-",
				star.global_position.distance_to(tg.global_position) if is_instance_valid(tg) else 0.0,
				[] if star.call("get_weapons").is_empty() else star.call("get_weapons")[0].get("ammo")])
		var snap: Array = _arena.call("snapshot_entries")
		for e in snap:
			e.erase("st")
		rec["f"].append([_cam.global_transform, snap, _net.log.duplicate(), _cam.fov])
		var deaths: Array = []
		for m in up:
			if is_instance_valid(m) and up[m] and m.get("is_dead"):
				var by = m.get("last_attacker")
				by = by if is_instance_valid(by) else null
				# explained: its killer in view, or the star in view with its guns on it (a mate's missile finishing it)
				var why_ok: bool = (by != null and _seen(by)) or (_cue(star).get("aim") == m and _seen(star))
				deaths.append([_kind(m), _seen(m), _kind(by) if by != null else "", why_ok, by == star, _dropped.has(m), _nohit.has(m)])
				print("[critic]   %.1f s: %s down (%s), by %s (%s)" % [f / FPS, _kind(m), _unseen(m) if not _seen(m) else "in view",
					_kind(by) if by != null else "nobody", ("in view" if _seen(by) else _unseen(by)) if by != null else "-"])
			up[m] = is_instance_valid(m) and not m.get("is_dead")
		var busy := false  # firing, or on a beacon it is taking
		if is_instance_valid(star):
			busy = _cue(star).is_firing_primary() or (beacon != null and int(beacon.get("_capturing_team")) == team
				and int(beacon.get("owner_team")) != team and float(beacon.get("_capture_progress")) > 0.0)
		var spotted := ""  # T797: an "unseen" shot's star targeted, hit or looked at by a foe
		if sh.get("unseen", false) and is_instance_valid(star):
			var hurt := float(star.get("damage_taken_total")) + float(star.get("shield_blocked_total"))
			if hurt > _hurt0 + 0.01:
				spotted = "hit"
			_hurt0 = hurt
			for fo in foes:
				if not is_instance_valid(fo) or fo.get("is_dead"):
					continue
				var ai: Node = _cue(fo).ai
				var to_s: Vector3 = (star.global_position - fo.global_position) * Vector3(1, 0, 1)
				if ai != null and ai.get("_target") == star:
					spotted = "targeted by %s" % _kind(fo)
				elif to_s.length() < 25.0 and (-(fo.call("get_aim_basis") as Basis).z * Vector3(1, 0, 1)).normalized().dot(to_s.normalized()) > 0.7:
					spotted = "%s looking its way" % _kind(fo)
		smp.append([star.global_position if is_instance_valid(star) and not sh.get("no_star", false) else null, busy,
			is_instance_valid(star) and _seen(star), deaths, _cam.global_position, spotted, _framing(star),
			is_instance_valid(star) and _cue(star).move != Vector3.INF and _cue(star).move.length() > 0.01])
		_net.log.clear()
		if _frames:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/f%04d.jpg" % [dir, f], 0.98)
		await get_tree().process_frame
	if beacon != null:
		beacon.process_mode = Node.PROCESS_MODE_INHERIT
	var downed: Array = []
	for j in foes.size():
		if not is_instance_valid(foes[j]) or foes[j].get("is_dead"):
			downed.append("%d %s" % [j, _kind(foes[j]) if is_instance_valid(foes[j]) else "?"])
	var want: Array = []
	for a in sh.get("acts", []):
		if a[1] == "kill" or a[1] == "aim":
			want.append(a[2])
	print("[attract] shot %d (%s, %s) %d frames, foes down %s of cued %s%s" % [_shot_i, sh["cam"],
		star.get_meta("spawn")[0].get_file() if is_instance_valid(star) else "?", n, downed, want,
		(", beacon flipped at %.1f s" % flip_t) if flip_t >= 0.0 else (", beacon NOT flipped" if capture else "")])
	var faults := judge(sh, _kind(star) if is_instance_valid(star) else "", smp, abil)
	if capture and flip_t < 0.0:
		faults.append("the beacon never flipped")
	for msg in faults:
		_fails.append("shot %d (%s): %s" % [_shot_i, _kind(star) if is_instance_valid(star) else "?", msg])
		print("[critic]   shot %d: %s" % [_shot_i, msg])

## T798: how the shot frames the star, as a cinematographer's checks see it (cf. Cinemachine's shot quality evaluator):
## h = its height on screen (share of the frame's), x / y = where its middle sits (0..1), fg = share of a 5x3 grid of
## sight lines through the frame that hit scenery nearer than halfway to the star (2.5 m at least: a slab, a pillar,
## a crate filling the foreground -- the visual review found those), look = the camera's forward.
func _framing(star: Node3D) -> Dictionary:
	var out := {"h": 0.0, "x": 0.5, "y": 0.5, "fg": 0.0, "look": -_cam.global_transform.basis.z}
	if is_instance_valid(star):
		var cm: Vector3 = star.call("center_mass")
		var head := _screen(cm + Vector3.UP * 1.2)
		var feet := _screen(star.global_position)
		var mid := _screen(cm)
		if mid.z > 0.0:
			out["h"] = absf(feet.y - head.y)
			out["x"] = mid.x
			out["y"] = mid.y
	var near := 0
	var space := _cam.get_world_3d().direct_space_state
	var tv := tan(deg_to_rad(_cam.fov) * 0.5)
	for gx in 5:
		for gy in 3:
			var ray := _cam.global_transform.basis * Vector3(((gx + 0.5) / 5.0 * 2.0 - 1.0) * tv * ASPECT,
				(1.0 - (gy + 0.5) / 3.0 * 2.0) * tv, -1.0).normalized()
			var reach := 2.5
			if is_instance_valid(star):
				reach = maxf(reach, 0.5 * _cam.global_position.distance_to(star.call("center_mass")))
			var q := PhysicsRayQueryParameters3D.create(_cam.global_position, _cam.global_position + ray * reach)
			q.collision_mask = 1
			if not space.intersect_ray(q).is_empty():
				near += 1
	out["fg"] = near / 15.0
	# T800 (visual review: a foe walked across the lens and hid the Swift): the biggest other mech nearer than the star
	var sd := _screen(star.call("center_mass")).z if is_instance_valid(star) else 8.0
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == star or m.get("is_dead"):
			continue
		var c := _screen(m.call("center_mass"))
		if c.z <= 0.0 or c.z > 0.7 * sd or c.x < -0.2 or c.x > 1.2:
			continue
		var mh := absf(_screen(m.global_position).y - _screen(m.call("center_mass") + Vector3.UP * 1.2).y)
		out["fm"] = maxf(float(out.get("fm", 0.0)), mh)
		if mh >= float(out["fm"]):
			out["fm_kind"] = _kind(m)
	return out

## T798: composition -- the star a speck or bursting out of the frame, pinned to its edge, scenery over the lens, the
## camera whipping round. smp[f][6] = _framing().
static func _judge_framing(sh: Dictionary, smp: Array) -> Array[String]:
	var out: Array[String] = []
	var cam := String(sh.get("cam", ""))
	var hs: Array = []
	var edge := 0
	var fg := 0
	var fm := 0  # T800: frames another mech has filled the foreground
	var whip := 0
	var flagged := {}
	for f in smp.size():
		var fr: Dictionary = smp[f][6]
		if smp[f][2]:
			hs.append(float(fr["h"]))
		var x := float(fr["x"])
		var y := float(fr["y"])
		var hw := float(fr["h"]) * 0.3 / ASPECT  # T800: its half width, roughly -- a big star close in was cut off by the frame
		edge = edge + 1 if smp[f][2] and cam != "player" and not "edge" in sh.get("waive", []) and (x - hw < 0.0 or x + hw > 1.0 or x < 0.07 or x > 0.93 or y < 0.07 or y > 0.93) else 0
		if edge > int(0.7 * FPS) and not flagged.has("edge"):
			flagged["edge"] = true
			out.append("it hugs the frame's edge from %.1f s" % ((f - edge + 1) / FPS))
		fm = fm + 1 if float(fr.get("fm", 0.0)) > 0.45 and cam != "player" else 0
		if fm > int(0.3 * FPS) and not flagged.has("fm"):
			flagged["fm"] = true
			out.append("a %s fills the foreground from %.1f s" % [fr.get("fm_kind", "mech"), (f - fm + 1) / FPS])
		fg = fg + 1 if float(fr["fg"]) > 0.3 and cam != "player" else 0  # its own back fills a scoped player's view
		if fg > int(0.5 * FPS) and not flagged.has("fg"):
			flagged["fg"] = true
			out.append("scenery fills the foreground from %.1f s (%d%% of the frame)" % [(f - fg + 1) / FPS, int(float(fr["fg"]) * 100)])
		if f > 0:
			var deg := rad_to_deg((fr["look"] as Vector3).angle_to(smp[f - 1][6]["look"])) * FPS
			whip = whip + 1 if deg > 150.0 else 0
			if whip >= 3 and not flagged.has("whip"):
				flagged["whip"] = true
				out.append("the camera whips round at %.1f s (%d deg/s)" % [f / FPS, int(deg)])
	if smp.size() > 2:  # T800 (user: "camera needs to be steadier"): the mean change in its turn rate
		var jerk := 0.0
		for f in range(2, smp.size()):
			var l0: Vector3 = smp[f - 2][6]["look"]
			var l1: Vector3 = smp[f - 1][6]["look"]
			var l2: Vector3 = smp[f][6]["look"]
			var w0 := Vector2(atan2(l1.x, l1.z) - atan2(l0.x, l0.z), asin(clampf(l1.y, -1, 1)) - asin(clampf(l0.y, -1, 1)))
			var w1 := Vector2(atan2(l2.x, l2.z) - atan2(l1.x, l1.z), asin(clampf(l2.y, -1, 1)) - asin(clampf(l1.y, -1, 1)))
			w0.x = wrapf(w0.x, -PI, PI)
			w1.x = wrapf(w1.x, -PI, PI)
			jerk += rad_to_deg((w1 - w0).length()) * FPS * FPS
		jerk /= smp.size() - 2
		if jerk > SHAKE and cam != "player":
			out.append("the camera shakes (%d deg/s^2)" % int(jerk))
	if cam != "player" and not "size" in sh.get("waive", []) and not hs.is_empty():
		hs.sort()
		var med := float(hs[hs.size() / 2])
		if med < (0.04 if cam == "wide" else 0.08):
			out.append("it's a speck: %d%% of the frame's height" % int(med * 100))
		elif float(hs[int(hs.size() * 0.8)]) > 0.8:
			out.append("too close: it overfills the frame")
	return out

## T798: where a point lands in the shot's 16:9 frame -- x, y 0..1 from the top left, z = its depth (<= 0: behind the
## camera). By hand, not the viewport's: a headless run's window is 64x64 (square), its frame wasn't the render's, and
## the same seed played out differently (visibility steers the kills).
const ASPECT := 16.0 / 9.0

func _screen(p: Vector3) -> Vector3:
	var c := _cam.global_transform.affine_inverse() * p
	if c.z >= -0.01:
		return Vector3(0.5, 0.5, -1.0)
	var tv := tan(deg_to_rad(_cam.fov) * 0.5)  # fov is vertical (keep_aspect = KEEP_HEIGHT)
	return Vector3(0.5 + 0.5 * c.x / (-c.z * tv * ASPECT), 0.5 - 0.5 * c.y / (-c.z * tv), -c.z)

## T796: in this camera's frame and not behind scenery.
func _seen(m: Node3D) -> bool:
	return _unseen(m) == ""

func _unseen(m: Node3D) -> String:  # why not ("" = seen): feet, chest or head in frame and not behind scenery
	var cm: Vector3 = m.call("center_mass")
	var why := "off frame"
	for p in [m.global_position + Vector3.UP * 0.6, cm, cm + Vector3.UP * 1.2]:
		var sp := _screen(p)
		if sp.z <= 0.0 or sp.x < 0.0 or sp.x > 1.0 or sp.y < 0.0 or sp.y > 1.0:
			continue
		var q := PhysicsRayQueryParameters3D.create(_cam.global_position, p)
		q.collision_mask = 1
		var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
		var n: Node = hit.get("collider")
		while n != null and not n.is_in_group("mechs"):  # a mech (itself, one in front, a shield) still shows the fight
			n = n.get_parent()
		if hit.is_empty() or n != null:
			return ""
		why = "behind %s" % (hit["collider"] as Node).name
	return why

## T796 (user: "the kills don't make sense", "both Kanch jumps fail", "the Peg doesn't do anything after firing"): what
## a recorded shot gets wrong, empty when it's clean. smp, a frame each: [the star's position (null: a starless shot),
## busy (firing / taking a beacon), the star in view, deaths [[mech, in view, its killer's mech, explained (the killer in
## view, or the star in view with its guns on it),
## by the star, a cued drop]], the camera's position, how an "unseen" star was spotted ("": it wasn't)]; abil: s of each
## ability cue.
static func judge(sh: Dictionary, kind: String, smp: Array, abil: Array) -> Array[String]:
	var out: Array[String] = []
	var cued := 0
	for a in sh.get("acts", []):
		if a[1] == "kill" or a[1] == "aim":
			cued += 1
	var star_kills := 0
	for f in smp.size():
		for dd in smp[f][3]:
			if dd[4] and dd[1]:
				star_kills += 1
			if dd[1] and not dd[5] and not dd[3]:  # on screen, no cue, nobody in view did it: a random death
				out.append("%s died in view at %.1f s, its killer (%s) out of it" % [dd[0], f / FPS, dd[2] if dd[2] != "" else "none"])
			if dd[5] and not dd[1]:  # T800: a cued drop the shot doesn't show (one went down behind a crate)
				out.append("the cued drop (%s) went down out of view at %.1f s" % [dd[0], f / FPS])
			if dd.size() > 6 and dd[6]:  # T800: finished with no hit of the star's landing (an arc that never locked)
				out.append("%s went down at %.1f s with no hit from the star landing" % [dd[0], f / FPS])
	if star_kills < cued:
		out.append("%d of %d cued kills landed in view" % [star_kills, cued])
	for f in smp.size():  # T797: an "unseen" shot (the Cesh's sneak): no foe may target, hit or face it
		if smp[f].size() > 5 and String(smp[f][5]) != "":
			out.append("spotted at %.1f s: %s" % [f / FPS, smp[f][5]])
			break
	if smp.is_empty() or smp[0][0] == null:
		return out
	if kind in LEAPERS:
		for t0 in abil:
			var f0 := mini(int(t0 * FPS), smp.size() - 1)
			var f1 := mini(f0 + int(LEAP_S * FPS), smp.size() - 1)
			var went: float = ((smp[f1][0] - smp[f0][0]) * Vector3(1, 0, 1)).length()
			if went < LEAPERS[kind]:
				out.append("its ability at %.1f s carried it %.1f m" % [t0, went])
	if not sh.get("hold_fire", false) and not "idle" in sh.get("waive", []):  # waive: what the user passed as it is
		var still := 0
		var worst := 0
		var worst_end := 0
		for f in range(1, smp.size()):
			var v: float = ((smp[f][0] - smp[f - 1][0]) * Vector3(1, 0, 1)).length() * FPS
			still = 0 if v > 1.0 or smp[f][1] else still + 1
			if still > worst:
				worst = still
				worst_end = f
		if worst > int(1.5 * FPS):
			out.append("it stood idle %.1f s from %.1f s" % [worst / FPS, (worst_end - worst + 1) / FPS])
	if not sh.get("hold_fire", false) and not "idle" in sh.get("waive", []) and smp[0].size() > 7:  # T800: walking on down a cue, not fighting (a Taurus past its kills)
		var run := 0
		for f in smp.size():
			var leaping := false  # a leap or dash carries it along its cue
			for t0 in abil:
				leaping = leaping or (f / FPS >= t0 and f / FPS < t0 + LEAP_S)
			run = run + 1 if smp[f][7] and not smp[f][1] and not leaping else 0
			if run > int(2.0 * FPS):
				out.append("it marches on, not fighting, from %.1f s" % ((f - run + 1) / FPS))
				break
	if smp[0].size() > 6:
		out.append_array(_judge_framing(sh, smp))
	if String(sh.get("cam", "")) != "player" and smp[0].size() > 4:  # a wall pushed the camera in on top of it
		var close := 0
		for x in smp:
			close = close + 1 if (x[4] as Vector3).distance_to(x[0]) < 3.5 else 0
			if close > int(0.5 * FPS):
				out.append("the camera jammed in on it (scenery)")
				break
	if String(sh.get("cam", "")) != "player" and not "view" in sh.get("waive", []):  # its own camera: the scope narrows past its own back
		var seen := 0
		var gone := 0
		var worst := 0
		var worst_end := 0
		for f in smp.size():
			seen += 1 if smp[f][2] else 0
			gone = 0 if smp[f][2] else gone + 1
			if gone > worst:
				worst = gone
				worst_end = f
		if seen < 0.7 * smp.size():
			out.append("it was in view %d%% of the shot (out %.1f-%.1f s)" % [100 * seen / smp.size(), (worst_end - worst + 1) / FPS, worst_end / FPS])
	return out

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

var _fire_until := -1.0
var _onto := false  # walking onto the beacon (onto_beacon)
var _blocked_t := 0.0  # s the kill target has been out of the camera's line
var _firing_t := 0.0   # s the star has fired at it in a clear line
var _kill_age := 0.0   # s since the kill cue
var _mark_hp := 0.0    # T800: the target's health when marked (still that at the forced kill: no hit landed)
var _nohit := {}       # foes forced down with none of the star's hits landing
var _meant: Node3D = null  # T800: the foe the kill cue named (a stand-in may die in its place)
var _aim_only := false  # the guns on a foe between kills (it stays invincible)
var _acts: Array = []   # this shot's cues still to come

func _mark(star: Node3D, foe: Node3D, foes: Array[Node3D] = []) -> void:
	# T800: the star's mates hold their fire until it lands (at its kill's few HP, a mate's shot stole it). Not by
	# turning their guns elsewhere: a bot walks relative to its own aim, and they wandered across the lens.
	for m in get_tree().get_nodes_in_group("mechs"):
		if m != star and not m.get("is_dead") and int(m.get("team")) == int(star.get("team")):
			_cue(m).hold_fire = true
	foe.set("invincible", false)
	foe.set("health", minf(float(foe.get("health")), _burst(star)))
	_mark_hp = float(foe.get("health"))
	_aim_only = false
	_cue(star).look_only = false
	_cue(star).aim = foe

## T800 (user: "the Pegasus should turn to look at the Everest as soon as the Taurus dies"): a kill done, its guns go
## straight to the next foe -- the one the cue named if a stand-in died in its place, else the next kill cue's -- and
## fire on it (invincible) until that cue.
func _next_aim(star: Node3D, foes: Array[Node3D]) -> void:
	var nx: Node3D = _meant if is_instance_valid(_meant) and not _meant.get("is_dead") else null
	if nx == null:
		for a in _acts:
			if a[1] == "kill":
				var j: int = a[2] if a[2] is int else _foe_of(foes, String(a[2]))
				if j >= 0 and j < foes.size() and is_instance_valid(foes[j]) and not foes[j].get("is_dead"):
					nx = foes[j]
					break
	_meant = null
	if nx != null:
		_cue(star).aim = nx
		_cue(star).look_only = true  # turned on it, not firing (a missile rack emptied itself on an Everest's shield)
		_aim_only = true

## The star's camera line (its guns' line) reaches this foe's body.
func _clear(star: Node3D, foe: Node3D) -> bool:
	var cam := star.get("camera") as Camera3D
	if cam == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, foe.call("center_mass"))
	q.exclude = star.call("get_exclude_rids")
	var hit := star.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and "Shield" in String((hit["collider"] as Node).name):
		return false  # an Everest's front shield takes it all
	return hit.is_empty() or hit["collider"] == foe or (hit["collider"] as Node).is_ancestor_of(foe) or foe.is_ancestor_of(hit["collider"])

## A kill target the camera hasn't seen for 0.5 s (it walked behind cover; the star landed behind a pillar) hands over
## to a foe in sight: it goes back to invincible.
func _keep_kill_in_sight(star: Node3D, foes: Array[Node3D], dt: float) -> void:
	var cq: Node = _cue(star)
	var tg = cq.get("aim")
	if is_instance_valid(tg) and tg.get("is_dead") and not _aim_only and not bool(cq.get("hold_fire")):
		for m in get_tree().get_nodes_in_group("mechs"):  # its mates fire again
			if m != star and int(m.get("team")) == int(star.get("team")):
				_cue(m).hold_fire = false
		_next_aim(star, foes)
		return
	if is_instance_valid(tg) and not tg.get("is_dead") and star.call("has_lock_weapon"):
		# T800 (user: "the Pegasus doesn't look like it shoots"): staged, its lock is already on (an arc fires only
		# on a lock, and the 3 s one never finished through a leap: the kill was forced with nothing shown hitting)
		star.set("_lock_candidate", tg)
		star.set("_lock_timer", float(star.get("_lock_time")))
		star.call("_set_locked_target", tg)
	if not is_instance_valid(tg) or tg.get("is_dead") or bool(cq.get("hold_fire")) or _aim_only:
		return
	tg.set("health", minf(float(tg.get("health")), _burst(star)))  # no regen back out of reach
	tg.set("invincible", not (_seen(tg) and _seen(star)))  # T796: it goes down only where the shot shows it and its killer
	var clear := _clear(star, tg) and _seen(tg) and _seen(star)  # T796: both in the shot's frame (cued kills died off it)
	_blocked_t = 0.0 if clear else _blocked_t + dt
	# under its fire with a clear line this long and still up (a rocket that missed, a rack reloading): down it goes
	_firing_t = _firing_t + dt if clear and cq.is_firing_primary() else _firing_t
	_kill_age += dt
	# only ever while the star is firing at it in a clear line (user: "just not randomly"): a hit that didn't finish it
	if clear and cq.is_firing_primary() and (_firing_t >= 0.9 or _kill_age >= 1.5):
		if float(tg.get("health")) >= _mark_hp - 0.01:
			_nohit[tg] = true
		tg.call("take_damage", 1.0e6, star)
		_firing_t = 0.0
		return
	if _blocked_t < 0.5:
		return
	for f in foes:
		if f != tg and is_instance_valid(f) and not f.get("is_dead") and _clear(star, f) and _seen(f):
			tg.set("invincible", true)
			_mark(star, f, foes)
			_blocked_t = 0.0
			_firing_t = 0.0
			return

## T793: a kill cue's foe has this much health left: two of the star's hardest hits (a second of fire left a missile
## rack reloading with the foe still up) -- its first hits finish it.
func _burst(star: Node) -> float:
	var one := 5.0
	for w in star.call("get_weapons"):
		if is_instance_valid(w):  # .x: a shotgun's spread at range, not all its pellets (.y left a foe 210 HP)
			one = maxf(one, float(w.call("damage_range").x))
	return one * 2.0

func _foe_of(foes: Array[Node3D], kind: String) -> int:  # the first foe of this mech (-1: none) -- a kill by name
	for j in foes.size():
		if is_instance_valid(foes[j]) and _kind(foes[j]) == kind:
			return j
	return -1

func _kind(m: Node) -> String:  # its mech's name (Hornet, Cesh)
	return String(m.get_meta("spawn")[0]).get_file().get_basename() if m.has_meta("spawn") else ""

func _act_t(at: Variant, flip_t: float) -> float:  # an act's time: s into the shot, or "flip" / "flip+s"
	if at is String:
		return INF if flip_t < 0.0 else flip_t + (float(String(at).get_slice("+", 1)) if "+" in String(at) else 0.0)
	return float(at)

func _middle_beacon(beacons: Array) -> Node3D:  # T795: the one nearest the map's middle
	var map := get_tree().get_first_node_in_group("map_scene")
	var mc: Vector2 = map.get("center") if map != null else Vector2.ZERO
	var best: Node3D = beacons[0]
	for b in beacons:
		if Vector2(b.global_position.x, b.global_position.z).distance_to(mc) < Vector2(best.global_position.x, best.global_position.z).distance_to(mc):
			best = b
	return best

## T794: two spots on the ground about `r` m apart (no further: the gun's range is measured from the camera, a few m
## behind) where the star's camera (cam_local, facing the target) sees the target's body -- [star's, target's], or [] if the map has no such sight line.
func _long_pair(r: float, cam_local: Vector3) -> Array:
	var map := get_tree().get_first_node_in_group("map_scene")
	var mc: Vector2 = map.get("center") if map != null else Vector2.ZERO
	var half: float = float(map.get("minimap_half")) - 30.0 if map != null and map.get("minimap_half") != null else 120.0
	var space := _cam.get_world_3d().direct_space_state
	var ex: Array[RID] = []
	for m in get_tree().get_nodes_in_group("mechs"):
		ex.append((m as CollisionObject3D).get_rid())
	var best: Array = []
	var best_r := 0.0
	var step := 16.0
	var x := -half
	while x <= half:
		var z := -half
		while z <= half:
			var a := _ground(space, mc.x + x, mc.y + z)
			for i in 24:
				var dv := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
				var b2 := Vector3(a.x, 0.0, a.z) + dv * r
				if absf(b2.x - mc.x) > half or absf(b2.z - mc.y) > half:
					continue
				var b := _ground(space, b2.x, b2.z)
				var q := PhysicsRayQueryParameters3D.create(a + Basis.looking_at(dv, Vector3.UP) * cam_local, b + Vector3.UP * 2.0)
				q.exclude = ex
				if space.intersect_ray(q).is_empty():
					var rr := a.distance_to(b)
					if rr > best_r and rr <= r + 3.0:
						best_r = rr
						best = [a, b]
			z += step
		x += step
	return best

func _ground(space: PhysicsDirectSpaceState3D, x: float, z: float) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 120.0, z), Vector3(x, -60.0, z))
	q.collision_mask = 1
	var hit := space.intersect_ray(q)
	return (hit["position"] as Vector3) + Vector3.UP * 0.2 if not hit.is_empty() else Vector3(x, 0.0, z)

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
			var j: int = a[2] if a[2] is int else _foe_of(foes, String(a[2]))
			if j < 0 or j >= foes.size() or not is_instance_valid(foes[j]) or foes[j].get("is_dead"):
				for k3 in foes.size():  # down already (an earlier cue's stand-in): the next one standing
					if is_instance_valid(foes[k3]) and not foes[k3].get("is_dead"):
						j = k3
						break
			if j >= 0 and j < foes.size() and is_instance_valid(foes[j]) and not foes[j].get("is_dead"):
				_meant = foes[j]
				# T793: the star's own fire kills it -- its guns turn on it and fire once on target; two of its hits
				# are all the health it has left (the rest stay invincible). Guns fire down the camera's line: if
				# that's blocked (a pillar between the camera and the mech), the nearest foe it can see instead.
				if not (_clear(star, foes[j]) and _seen(foes[j])):  # T796: and one the shot shows
					for k2 in foes.size():
						if is_instance_valid(foes[k2]) and not foes[k2].get("is_dead") and _clear(star, foes[k2]) and _seen(foes[k2]):
							j = k2
							break
				_mark(star, foes[j], foes)
				_blocked_t = 0.0
				_firing_t = 0.0
				_kill_age = 0.0
		"drop":  # T791's kill, kept where the user liked it as it was: the foe just goes down
			var j := int(a[2])
			if j < foes.size() and is_instance_valid(foes[j]) and not foes[j].get("is_dead"):
				foes[j].set("invincible", false)
				_dropped[foes[j]] = true
				foes[j].call("take_damage", 1.0e6, star)
		"eye":  # T800: guns on foe j, firing, it invincible (the kill comes on its own cue)
			var j: int = a[2] if a[2] is int else _foe_of(foes, String(a[2]))
			if j >= 0 and j < foes.size() and is_instance_valid(foes[j]) and not foes[j].get("is_dead"):
				_cue(star).aim = foes[j]
				_cue(star).look_only = false
				_aim_only = true
		"foe_aim":  # foe j turns its guns on the star's teammate of this mech (it lives: invincible)
			var j := int(a[2])
			if j < foes.size() and is_instance_valid(foes[j]):
				for m in get_tree().get_nodes_in_group("mechs"):
					if int(m.get("team")) == int(star.get("team")) and m != star and not m.get("is_dead") and _kind(m) == String(a[3]):
						_cue(foes[j]).aim = m
						break
		"aim":  # T794: guns on foe j, trigger up; one charged Patience shot (~195 at 3 guns' first charge) finishes it
			var j := int(a[2])
			if j < foes.size() and is_instance_valid(foes[j]):
				foes[j].set("invincible", false)
				foes[j].set("health", minf(float(foes[j].get("health")), 150.0))
				_cue(star).aim = foes[j]
		"fire":  # one pull of the trigger (0.2 s)
			_cue(star).fire_now = true
			_fire_until = float(a[0]) + 0.2
		"onto_beacon":  # walk onto the beacon, stop on it and take it
			_onto = true
			_cue(star).move = _dir("beacon", star, d, side, beacon)
		"capture":
			if beacon != null:
				beacon.set("_capturing_team", int(star.get("team")))
				beacon.set("_capture_progress", float(a[2]) if a.size() > 2 else 0.88)

## A cue's world direction from the star: "" / "ai" = none (Vector3.INF), "hold" = stand.
func _dir(tok: String, star: Node3D, d: Vector3, side: Vector3, beacon: Node3D) -> Vector3:
	match tok:
		"foes": return d
		"back": return -d
		"side": return side
		"-side": return -side
		"hold": return Vector3.ZERO
		"open":  # toward the foes, turned as little as it takes for a clear 14 m (an avalanche leap hit a pillar)
			for deg in [0.0, 20.0, -20.0, 40.0, -40.0, 60.0, -60.0]:
				var v := d.rotated(Vector3.UP, deg_to_rad(deg))
				var ok := true
				for hy in [1.5, 4.0]:  # T800: the whole leap (~14 m) at its takeoff and landing heights
					var from: Vector3 = star.global_position + Vector3.UP * hy
					var q := PhysicsRayQueryParameters3D.create(from, from + v * 17.0)
					q.collision_mask = 1
					ok = ok and _cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
				if ok:
					return v
			return d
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

## turn: deg the camera swings round the star, clockwise seen from above, and the look comes that far back onto the
## star (T800, user: "camera is too far to the right, have it look more at the eiger side (camera moved and rotated
## clockwise)").
func _frame_cam(kind: String, s: Vector3, d: Vector3, side: Vector3, u: float, zoom := 1.0, turn := 0.0) -> void:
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
			pos = s + side * 6.0 * zoom + up * 0.8 - d * lerpf(3.0, -1.0, u) * zoom
			look = s + d * 6.0 + up * 2.5
		"crane":  # rising up and back over it (zoom < 1: a tighter one -- in MathTemple's maze it lost the star)
			pos = s - d * lerpf(6.0, 13.0, u) * zoom + side * 2.0 + up * lerpf(1.5, 12.0, u) * zoom
			look = s + d * 5.0 + up * 1.0
		"chase":  # over its shoulder
			pos = s - d * 7.0 + side * 1.6 + up * 3.4
			look = s + d * 20.0 + up * 1.0
		_:  # "wide": the whole fight from high on the flank, drifting
			pos = s + d * 6.0 + side * lerpf(24.0, 18.0, u) - d * lerpf(14.0, 6.0, u) + up * 13.0
			look = s + d * 9.0
	if turn != 0.0:
		pos = s + (pos - s).rotated(up, deg_to_rad(-turn))
		look = look.lerp(s + up * 1.5, clampf(absf(turn) / 90.0, 0.0, 1.0))
	if _kill_w > 0.0:
		look = look.lerp((s + _victim) * 0.5 + up * 1.5, smoothstep(0.0, 1.0, _kill_w) * _kill_look)
	# a wall between the camera and the star: T796 swing round it or rise over it, the nearest clear spot (coming in to
	# this side of the wall, as it did, jammed the camera on top of the star); last resort, come in
	var from := s + up * 2.0
	var space := _cam.get_world_3d().direct_space_state
	var want := pos
	var clear := func(pk: Vector2) -> bool:  # [deg, rise]: that spot sees the star, with 1 m of air behind it
		var c: Vector3 = s + (want - s).rotated(up, deg_to_rad(pk.x)) + up * pk.y
		var q := PhysicsRayQueryParameters3D.create(from, c + ((c - from) * Vector3(1, 0, 1)).normalized() * 1.0)  # (level: a low camera's went into the ground)
		q.collision_mask = 1
		return space.intersect_ray(q).is_empty()
	# T800 (user: "camera needs to be steadier"): it keeps the spot it swung to while that's clear, and goes home only
	# once home has been clear 0.5 s -- picked afresh every frame, it flicked between spots as a wall edge came and went
	var found := false
	_home_t = _home_t + 1 if clear.call(Vector2.ZERO) else 0
	if _cam_pick != Vector2.ZERO and _home_t < int(0.5 * FPS) and clear.call(_cam_pick):
		found = true
	else:
		var picks: Array[Vector2] = []
		for rise in [0.0, 3.0, 6.0]:
			for deg in [0.0, 25.0, -25.0, 50.0, -50.0, 75.0, -75.0]:
				picks.append(Vector2(deg, rise))
		if _cam_pick != Vector2.ZERO and _home_t < int(0.5 * FPS):  # blocked: the nearest clear spot to this one
			var cur := _cam_pick
			picks.sort_custom(func(a: Vector2, b: Vector2) -> bool: return absf(a.x - cur.x) + absf(a.y - cur.y) * 8.0 < absf(b.x - cur.x) + absf(b.y - cur.y) * 8.0)
		for pk in picks:
			if clear.call(pk):
				_cam_pick = pk
				found = true
				break
	if found:
		pos = s + (want - s).rotated(up, deg_to_rad(_cam_pick.x)) + up * _cam_pick.y
	else:
		var q := PhysicsRayQueryParameters3D.create(from, want)
		q.collision_mask = 1
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			pos = (hit["position"] as Vector3).lerp(from, 0.08)
	# eased: a new spot is a glide, not a cut. T800 (user: "camera needs to be steadier"): a critically damped spring --
	# the lerp it was set off at full speed the frame a swing began (a jolt the shake check measured)
	if _cam_at == Vector3.INF:
		_cam_at = pos
		_look_at = look
		_cam_v = Vector3.ZERO
		_look_v = Vector3.ZERO
	var dt := 1.0 / FPS
	_cam_v += ((pos - _cam_at) * CAM_W * CAM_W - _cam_v * 2.0 * CAM_W) * dt
	_cam_at += _cam_v * dt
	_look_v += ((look - _look_at) * CAM_W * CAM_W - _look_v * 2.0 * CAM_W) * dt
	_look_at += _look_v * dt
	_cam.global_position = _cam_at
	_cam.look_at(_look_at, up)
