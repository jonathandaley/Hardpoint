extends Node
# T416 investigation tool (HUMAN_FOUND: Swamp "impassible choke points that all the bots, including
# elites, were stuck on"): a bots-only match on a map; every second each bot's position; prints the
# spots where a live bot moved < 1.5 m over 8 s (stuck), with how often. Not a suite probe (minutes).
#   ~/bin/godot --headless --path . res://tools/maps/bot_stuck_watch.tscn -- <Map> [seconds] [difficulty]
var _traced := false
var _escapes := {}  # T500: "x,z" (6 m cells) -> [escape triggers, {what it touched: n}]
var _escape_total := 0
var _steep := {}  # T740: "x,z" (6 m cells) -> [bot frames pushing into ground 45-80 deg, {collider: n}]
var _steep_total := 0

## T500 (user: "a bump the wall, reset, shift, bump again, and eventually get free"): that's the AI's
## stuck-escape cycle, not a stall -- count every escape trigger (_stuck_count going up) by place,
## with what the bot was touching then.
func _watch_escapes(me: Node, arena: Node) -> void:
	var last := {}
	while true:
		await get_tree().physics_frame
		if arena.get("_match_over"):  # frozen mechs read as stuck: count the match only
			return
		for m in get_tree().get_nodes_in_group("mechs"):
			if m == me or not is_instance_valid(m) or m.get("is_dead"):
				continue
			var ai: Node = m.get("_input_source")
			if ai == null or ai.get("_stuck_count") == null:
				continue
			# T740 (user: bots try to climb a Badlands hill / the Giza pyramids): a frame a bot
			# moves into ground too steep to stand on (floor_max_angle 45) but not a wall
			var cbs := m as CharacterBody3D
			var mv: Vector2 = ai.get("_move_dir")  # aim frame (AIInputSource._to_move) -> world
			var ab: Basis = m.call("get_aim_basis")
			var w3: Vector3 = ab.x * mv.x + ab.z * mv.y
			var md := Vector2(w3.x, w3.z).normalized()
			for k in cbs.get_slide_collision_count():
				var sc := cbs.get_slide_collision(k)
				var n := sc.get_normal()
				var col := sc.get_collider() as Node
				if n.y > 0.17 and n.y < 0.707 and col != null and not col.is_in_group("mechs") \
						and Vector2(n.x, n.z).normalized().dot(md) < -0.5:
					var p := cbs.global_position
					var key := "%d,%d" % [roundi(p.x / 6.0) * 6, roundi(p.z / 6.0) * 6]
					var row: Array = _steep.get(key, [0, {}])
					row[0] += 1
					var shp := ""
					for ch in col.get_children():
						if ch is CollisionShape3D and ch.shape != null:
							shp = ch.shape.get_class()
					var na := m.get_node_or_null("NavAgent") as NavigationAgent3D
					var led := "direct"  # is the push along the nav path (navmesh wrong) or the AI steering off it?
					if na != null and not na.is_navigation_finished():
						var nx := na.get_next_path_position() - p
						if Vector2(nx.x, nx.z).length() > 0.5:
							led = "path-up" if Vector2(nx.x, nx.z).normalized().dot(Vector2(n.x, n.z).normalized()) < -0.5 else "path-off"
					var sp: Array = m.get_meta("spawn", ["?"])
					var tag := "%s %s %s ny%.2f" % [shp, led, String(sp[0]).get_file().get_basename(), n.y]
					row[1][tag] = int(row[1].get(tag, 0)) + 1
					_steep[key] = row
					_steep_total += 1
					break
			var c := int(ai.get("_stuck_count"))
			if c > int(last.get(m, 0)):
				var p := (m as Node3D).global_position
				var key := "%d,%d" % [roundi(p.x / 6.0) * 6, roundi(p.z / 6.0) * 6]
				var row: Array = _escapes.get(key, [0, {}])
				row[0] += 1
				var cb := m as CharacterBody3D
				for k in cb.get_slide_collision_count():
					var col := cb.get_slide_collision(k).get_collider() as Node
					if col != null and not col.is_in_group("mechs") and absf(cb.get_slide_collision(k).get_normal().y) < 0.7:
						row[1][col.name] = int(row[1].get(col.name, 0)) + 1
				_escapes[key] = row
				_escape_total += 1
			last[m] = c

## One stalled bot, tick by tick for a second: where it is, its velocity, its move input, its aim yaw.
func _trace(m: Node3D) -> void:
	var ai: Node = m.get("_input_source")
	for k in 60:
		await get_tree().physics_frame
		if not is_instance_valid(m):
			return
		if k % 3 == 0:
			print("[trace] %d pos %s vel %s move %s yaw %.2f strafe %s dist %.1f" % [k, m.global_position.snapped(Vector3.ONE * 0.01),
				(m as CharacterBody3D).velocity.snapped(Vector3.ONE * 0.01), ai.get("_move_dir") if ai else "?",
				(m.get("torso") as Node3D).global_rotation.y, ai.get("_strafe_sign") if ai else "?",
				m.global_position.distance_to(ai.get("_target").global_position) if ai and is_instance_valid(ai.get("_target")) else -1.0])
			if k == 0:
				var sp: Array = m.get_meta("spawn", ["?"])
				print("[trace] mech %s anchored %s lunging %s dead %s physics %s mode %d floor %s" % [String(sp[0]).get_file().get_basename(),
					m.get("anchored"), m.get("lunging"), m.get("is_dead"), m.is_physics_processing(), m.process_mode, (m as CharacterBody3D).is_on_floor()])

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var secs := int(args[1]) if args.size() > 1 else 120
	Game.settings["bot_difficulty"] = int(args[2]) if args.size() > 2 else 3
	Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % (args[0] if args.size() > 0 else "Swamp"))
	Game.loadout["team_size"] = 5
	Game.loadout["sp_bots"] = [4, 5]  # bots-only 5v5 whatever the profile last saved
	Game.loadout["mode"] = "beacons"
	Game.mp_active_match["roster"] = []
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	var me: Node = arena.get("player_mech")
	me.set("invincible", true)
	me.global_position += Vector3(0, 300, 0)  # the human sits it out, far above
	var hist := {}  # mech -> [positions per second]
	_watch_escapes(me, arena)
	var played := 0
	var spots := {}
	for s in secs:
		await get_tree().create_timer(1.0, false).timeout
		if arena.get("_match_over"):
			break
		played = s + 1
		for m in get_tree().get_nodes_in_group("mechs"):
			if m == me or m.get("is_dead") or not is_instance_valid(m):
				continue
			var h: Array = hist.get(m, [])
			h.append((m as Node3D).global_position)
			hist[m] = h
			if h.size() >= 8:
				var walked := 0.0  # total path, not net: a strafing bot isn't stuck
				for k in range(h.size() - 7, h.size()):
					walked += (h[k] as Vector3).distance_to(h[k - 1])
				if walked < 1.5:
					var key := "%d,%d" % [roundi(h[-1].x / 4.0) * 4, roundi(h[-1].z / 4.0) * 4]
					spots[key] = int(spots.get(key, 0)) + 1
					if int(spots[key]) == 1 and not _traced:
						_traced = true
						_trace(m)
					if int(spots[key]) == 1:
						var ai: Node = m.get("_input_source")
						var cb := m as CharacterBody3D
						var hits: Array = []
						for c in cb.get_slide_collision_count():
							var col := cb.get_slide_collision(c)
							hits.append("%s n%s" % [(col.get_collider() as Node).name if col.get_collider() else "?", col.get_normal().snapped(Vector3.ONE * 0.01)])
						print("[stuck_watch] %s stuck at %s: move %s, vel %s, floor %s, step %.2f, hits %s, terrain %.2f" % [m.name, cb.global_position.snapped(Vector3.ONE * 0.01),
							ai.get("_move_dir") if ai else "?", cb.velocity.snapped(Vector3.ONE * 0.01), cb.is_on_floor(), float(m.get("_step_up_remaining")), hits, float(m.get("terrain_speed"))])
	var rows: Array = []
	for k in spots:
		rows.append([spots[k], k])
	rows.sort()
	rows.reverse()
	print("[stuck_watch] %s %d s (match over at %d s): %d stuck spots; top: %s" % [args[0] if args.size() > 0 else "Swamp", secs, played, rows.size(), rows.slice(0, 12)])
	var er: Array = []
	for k in _escapes:
		er.append([_escapes[k][0], k, _escapes[k][1]])
	er.sort_custom(func(a, b): return a[0] > b[0])
	print("[stuck_watch] %d escape triggers; top cells (6 m): %s" % [_escape_total, er.slice(0, 10)])
	var sr: Array = []
	for k in _steep:
		sr.append([_steep[k][0], k, _steep[k][1]])
	sr.sort_custom(func(a, b): return a[0] > b[0])
	print("[stuck_watch] %d bot frames pushing into 45-80 deg ground; top cells (6 m): %s" % [_steep_total, sr.slice(0, 12)])
	get_tree().quit(0)
