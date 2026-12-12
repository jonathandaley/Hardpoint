extends Node
# T709 probe (handoff s6: one floor-material lookup for footsteps, wall debris, impacts): on every
# map, a 13 x 13 grid over the middle 70% of the minimap (points inside the map outline) answers MapScene.floor_at with a known
# floor (>= 80% of points; the rest may be over a gap or the water off City's quay), the map's
# terrain floor shows up, and the special floors read right: Swamp wading = water (mud on the
# hummocks), Glacier lake = ice (snow around it), Factory / Corvette decks = metal.

const WANT := {"Swamp": ["water", "mud"], "Glacier": ["ice", "snow"], "Factory": ["metal"], "Corvette": ["metal"],
		"Giza": ["sand"], "Forest": ["dirt"], "City": ["concrete"], "Caldera": ["rock"], "Badlands": ["dirt"]}

func _fail(msg: String) -> void:
	push_error("[probe] floor_lookup: " + msg)

func _arena(md: Resource) -> Node:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["map_def"] = md
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 5:
		await get_tree().physics_frame
	return arena

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scenes := {}
	for f in DirAccess.get_files_at("res://resources/maps"):
		if f.ends_with(".tres"):
			var md: Resource = load("res://resources/maps/" + f)
			if not scenes.has(md.scene_path):
				scenes[md.scene_path] = md
	var summary: Array = []
	for sp in scenes:
		var arena: Node = await _arena(scenes[sp])
		var map: MapScene = arena.get("_map")
		var mapname := String(sp).get_file().get_basename()
		var skip: Array[RID] = []
		for m in get_tree().get_nodes_in_group("mechs"):
			skip.append((m as CollisionObject3D).get_rid())
		var seen := {}
		var known := 0
		var n := 0
		var h := map.minimap_half * 0.7
		var outline := map.minimap_outline()
		for j in 13:
			for i in 13:
				var x := map.center.x - h + h * 2.0 * i / 12.0
				var z := map.center.y - h + h * 2.0 * j / 12.0
				if not Geometry2D.is_point_in_polygon(Vector2(x, z), outline):
					continue  # Corvette's hull is long and thin, Math Temple's bowl round
				var f := map.floor_at(Vector3(x, map.ground_y(x, z) + 0.3, z), 6.0, skip)
				n += 1
				seen[f] = int(seen.get(f, 0)) + 1
				if f in MapScene.FLOORS:
					known += 1
				elif f != "":
					_fail("%s: unknown floor '%s' at (%.0f, %.0f)" % [mapname, f, x, z])
		if known < n * 0.8:
			_fail("%s: only %d of %d points have a floor (%s)" % [mapname, known, n, seen])
		for w in WANT.get(mapname, []):
			if not seen.has(w):
				_fail("%s: no '%s' anywhere (%s)" % [mapname, w, seen])
		if not seen.has(map.terrain_floor) and not seen.has(map.solid_floor):
			_fail("%s: neither default floor seen (%s)" % [mapname, seen])
		summary.append("%s %s" % [mapname, seen])
		arena.queue_free()
		for i in 3:
			await get_tree().process_frame
	print("[probe] floor_lookup done (%s)" % "; ".join(summary))
	get_tree().quit(0)
