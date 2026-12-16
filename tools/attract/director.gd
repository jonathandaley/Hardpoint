extends Node
## T789 (user 2026-12-16: "the title screen should have a video ... Smooth crossfades of various elites at epic moments
## in battle, especially the more flashy abilities, various maps, and feature Pegasus prominently. The video length
## should last as long as the title screen soundtrack."): pass 1 of 2 -- stages each shot in a live arena (elite
## squads, the star and its foes put face to face, the ability on cue, a scripted camera) and saves its frames as JPGs
## (only while a shot runs: loads, bakes and staging never reach the video). Pass 2, compose.gd, crossfades them
## into one .ogv. Run both with tools/attract/record.sh. Total length = the theme's 91.2 s.

const Lobby := preload("res://scripts/Lobby.gd")
const BotNames := preload("res://scripts/BotNames.gd")
const FPS := 30.0
const XFADE_S := 0.6     # each shot runs this much longer, under the next one's fade-in (compose.gd)
const PREROLL_S := 0.7   # staged, not recorded: the bots turn to the fight first

# One stage per map: two squads of [elite pilot, mech, weapon family], then its shots. A shot: star = [team, slot],
# cam = orbit / dolly / low / crane / chase / wide, ability = when the star fires its ability (-1 never), len = s
# on screen, at = which beacon it plays round, side = the camera on the star's left (-1) or right (1).
const STAGES := [
	{"map": "MathTemple", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "RIFLE"], ["Paragon", "Hippogriff", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Tempest", "Swift", "MG"], ["Corsair", "Taurus", "SHOTGUN"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "chase", "ability": 1.4, "len": 6.5, "at": 0, "side": 1},
			{"star": [0, 3], "cam": "orbit", "ability": 1.8, "len": 6.0, "at": 0, "side": -1},
		]},
	{"map": "Glacier", "mode": "deathmatch",
		"blue": [["Inexorable", "Kanchenjunga", "INFERNO"], ["Halcyon", "Pegasus", "MISSILE"], ["Vantablack", "Slip", "SNIPER"], ["Paragon", "Kestrel", "LASER"], ["Bastion", "Everest", "LASER"]],
		"red": [["Deadlock", "Hippogriff", "MISSILE"], ["Obsidian", "Vesuvius", "MORTAR"], ["Nocturne", "Seeker", "SNIPER"], ["Corsair", "Hornet", "ROCKET"], ["Wraith", "Cesh", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "low", "ability": 1.6, "len": 6.0, "at": 0, "side": 1},
			{"star": [0, 1], "cam": "orbit", "ability": 2.4, "len": 5.5, "at": 1, "side": 1},
		]},
	{"map": "Factory", "mode": "deathmatch",
		"blue": [["Inexorable", "Taurus", "SHOTGUN"], ["Bastion", "Eiger", "LASER"], ["Halcyon", "Pegasus", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Hornet", "MG"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Kestrel", "SHOTGUN"], ["Wraith", "Slip", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "dolly", "ability": 1.5, "len": 5.5, "at": 0, "side": -1},
			{"star": [0, 1], "cam": "low", "ability": 1.2, "len": 5.5, "at": 1, "side": 1},
		]},
	{"map": "Corvette", "mode": "deathmatch",
		"blue": [["Wraith", "Cesh", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "RIFLE"], ["Sable", "Hornet", "ROCKET"], ["Paragon", "Kestrel", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Bastion", "Heron", "LASER"], ["Corsair", "Vesuvius", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "chase", "ability": 1.0, "len": 5.0, "at": 0, "side": -1},
			{"star": [0, 1], "cam": "dolly", "ability": 1.3, "len": 5.0, "at": 1, "side": 1},
		]},
	{"map": "Swamp", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "LASER"], ["Bastion", "Heron", "RIFLE"], ["Paragon", "Pegasus", "RIFLE"], ["Sable", "Cesh", "ARC"], ["Tempest", "Hornet", "MG"]],
		"red": [["Obsidian", "Denali", "MG"], ["Deadlock", "Vesuvius", "MORTAR"], ["Inexorable", "Taurus", "SHOTGUN"], ["Corsair", "Hippogriff", "MISSILE"], ["Wraith", "Slip", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "ability": 1.0, "len": 5.5, "at": 0, "side": -1},
		]},
	{"map": "Caldera", "mode": "beacons",
		"blue": [["Obsidian", "Denali", "MG"], ["Halcyon", "Pegasus", "ARC"], ["Bastion", "Eiger", "LASER"], ["Paragon", "Hippogriff", "MISSILE"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Taurus", "INFERNO"], ["Deadlock", "Vesuvius", "MORTAR"], ["Sable", "Cesh", "ROCKET"], ["Corsair", "Hornet", "MISSILE"], ["Vantablack", "Seeker", "SNIPER"]],
		"shots": [
			{"star": [0, 0], "cam": "crane", "ability": 1.2, "len": 5.5, "at": 0, "side": 1},
			{"star": [0, 1], "cam": "orbit", "ability": 2.0, "len": 6.0, "at": 1, "side": -1},
		]},
	{"map": "Giza", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"], ["Nocturne", "Seeker", "SNIPER"], ["Paragon", "Kestrel", "LASER"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Deadlock", "Hippogriff", "MISSILE"], ["Wraith", "Cesh", "SHOTGUN"], ["Corsair", "Taurus", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "wide", "ability": 2.2, "len": 5.5, "at": 0, "side": 1},
		]},
	{"map": "City", "mode": "deathmatch",
		"blue": [["Corsair", "Taurus", "SHOTGUN"], ["Halcyon", "Pegasus", "RIFLE"], ["Deadlock", "Hippogriff", "MISSILE"], ["Bastion", "Eiger", "LASER"], ["Tempest", "Swift", "MG"]],
		"red": [["Inexorable", "Kanchenjunga", "SHOTGUN"], ["Obsidian", "Everest", "MG"], ["Sable", "Cesh", "ROCKET"], ["Wraith", "Hornet", "SHOTGUN"], ["Nocturne", "Seeker", "SNIPER"]],
		"shots": [
			{"star": [0, 0], "cam": "dolly", "ability": 1.4, "len": 5.5, "at": 0, "side": -1},
		]},
	{"map": "Forest", "mode": "beacons",
		"blue": [["Tempest", "Swift", "MG"], ["Halcyon", "Pegasus", "LASER"], ["Sable", "Cesh", "ARC"], ["Paragon", "Hippogriff", "MISSILE"], ["Bastion", "Eiger", "LASER"]],
		"red": [["Inexorable", "Taurus", "SHOTGUN"], ["Obsidian", "Denali", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Wraith", "Slip", "SHOTGUN"], ["Corsair", "Hornet", "ROCKET"]],
		"shots": [
			{"star": [0, 0], "cam": "low", "ability": 1.1, "len": 5.0, "at": 0, "side": -1},
			{"star": [0, 1], "cam": "chase", "ability": 1.8, "len": 5.2, "at": 1, "side": 1},
		]},
	{"map": "Badlands", "mode": "beacons",
		"blue": [["Halcyon", "Pegasus", "MISSILE"], ["Sable", "Cesh", "ROCKET"], ["Inexorable", "Kanchenjunga", "INFERNO"], ["Paragon", "Pegasus", "ROCKET"], ["Bastion", "Heron", "LASER"]],
		"red": [["Obsidian", "Everest", "MG"], ["Deadlock", "Vesuvius", "ORBITAL"], ["Corsair", "Taurus", "SHOTGUN"], ["Tempest", "Swift", "MG"], ["Wraith", "Hornet", "SHOTGUN"]],
		"shots": [
			{"star": [0, 0], "cam": "orbit", "ability": 2.6, "len": 8.0, "at": 0, "side": 1},
		]},
]

var _arena: Node
var _cam: Camera3D
var _shot_i := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var only := OS.get_environment("ATTRACT_STAGE")  # a map name: just its shots (to try one out)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/attract/frames"))
	await get_tree().process_frame
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	Game.settings["bot_difficulty"] = 4
	for st in STAGES:
		if only != "" and st["map"] != only:
			_shot_i += (st["shots"] as Array).size()
			continue
		await _stage(st)
	var total := 0.0
	for st in STAGES:
		for sh in st["shots"]:
			total += float(sh["len"])
	print("[attract] recorded %d shots, %.1f s on screen" % [_shot_i, total])
	get_tree().quit(0)

func _stage(st: Dictionary) -> void:
	Game.force_drops = false
	Game.loadout["team_size"] = 5
	Game.loadout["mode"] = st["mode"]
	Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % st["map"])
	Game.setup_sp_match()
	var at := [0, 0]
	for e in Game.mp_active_match["roster"]:
		var team := int(e["team"])
		var p: Array = st["blue" if team == 0 else "red"][at[team]]
		at[team] += 1
		e["name"] = p[0]
		e["difficulty"] = 4
		e["elite"] = p[0]
		e["skills"] = BotNames.bot_skills(p[0], 4)
		e["squad"] = Lobby.kit_squad([[p[1], p[2]]])
		e["personality"] = (BotNames.ELITE_KIT[p[0]]["personality"] as Dictionary).duplicate()
	_arena = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(_arena)
	get_tree().current_scene = _arena
	for i in 3:
		await get_tree().process_frame
	_arena.get("hud").squad_slot_selected.emit(0)
	await get_tree().process_frame
	_arena.get("hud").spawn_selected.emit(0)
	for i in 3:
		await get_tree().process_frame
	var me: Node3D = _arena.get("player_mech")
	_arena.call("_bot_ify_disconnected_mech", me, 1)
	_arena.get("hud").visible = false
	for m in get_tree().get_nodes_in_group("mechs"):
		m.set("invincible", true)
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

## Stage: the star at the beacon, two teammates beside it, three foes ~18 m ahead; let the bots turn to it
## (PREROLL_S, unrecorded); then the camera runs and frames are saved; the ability fires on cue.
func _shot(sh: Dictionary) -> void:
	var star := _mech(int(sh["star"][0]), int(sh["star"][1]))
	var beacons := get_tree().get_nodes_in_group("beacons")
	var c: Vector3 = (beacons[int(sh["at"]) % beacons.size()] as Node3D).global_position if not beacons.is_empty() else Vector3.ZERO
	var mid := Vector3.ZERO
	var map := get_tree().get_first_node_in_group("map_scene")
	if map != null:
		var mc: Vector2 = map.get("center")
		mid = Vector3(mc.x, c.y, mc.y)
	var d := (mid - c) * Vector3(1, 0, 1)
	d = d.normalized() if d.length() > 2.0 else Vector3.FORWARD
	var side := d.cross(Vector3.UP).normalized()
	c = c + side * 9.0  # off the beacon: its light beam stays out of the middle of the frame
	var team := int(sh["star"][0])
	_put(star, c - d * 6.0, d)
	var k := 0
	var j := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == star or m.get("is_dead"):
			continue
		if int(m.get("team")) == team:
			if k < 2:
				_put(m, c - d * 9.0 + side * (7.0 if k == 0 else -7.0), d)
			k += 1
		else:  # three in a row ahead, the rest behind them
			_put(m, c + d * (14.0 + 5.0 * float(j / 3)) + side * (float(j % 3) - 1.0) * 8.0, -d)
			j += 1
	_cam.make_current()
	var s := star.global_position
	await _wait(PREROLL_S)
	var len := float(sh["len"]) + XFADE_S
	var dir := "res://build/attract/frames/s%02d" % _shot_i
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var fired := false
	var n := int(round(len * FPS))
	for f in n:
		var t := f / FPS
		var u := smoothstep(0.0, 1.0, t / len)
		if is_instance_valid(star):
			s = s.lerp(star.global_position, 0.12)
			if not fired and float(sh["ability"]) >= 0.0 and t >= float(sh["ability"]):
				fired = true
				var ab: Array = star.get("_abilities")
				if not ab.is_empty():
					star.call("_activate_ability", ab[0])
		_frame_cam(String(sh["cam"]), s, d, side * float(sh["side"]), u)
		_cam.make_current()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s/f%04d.jpg" % [dir, f], 0.9)
		await get_tree().process_frame
	print("[attract] shot %d (%s, %s) %d frames" % [_shot_i, sh["cam"], star.get_meta("spawn")[0].get_file() if is_instance_valid(star) else "?", n])

func _frame_cam(kind: String, s: Vector3, d: Vector3, side: Vector3, u: float) -> void:
	var up := Vector3.UP
	var pos: Vector3
	var look: Vector3
	match kind:
		"orbit":  # a slow arc round the star from behind its shoulder to its flank
			var a := lerpf(-0.9, 0.5, u)
			var r := (-d).rotated(up, a * signf(side.dot(d.cross(up)) + 0.001))
			pos = s + r * 11.0 + up * 4.0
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
