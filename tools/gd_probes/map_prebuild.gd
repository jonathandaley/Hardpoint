extends Node
# T782 probe (user 2026-12-16: "Loading screen is still not smooth; there's a loading bar, but the ship freezes during
# parts of it."): a real match builds its map off the tree on a worker thread behind the loading screen
# (Game._prebuild_map; not headless, so here on the main thread, the same calls). Every map builds off the tree to
# the same nodes as in it (build() reaches nothing outside the map: sky / fog / sun are dress()), and an arena adopts
# a prebuilt map instead of building its own, and dresses it (Giza's fog).

func _fail(msg: String) -> void:
	push_error("[probe] map_prebuild FAIL: " + msg)
	get_tree().quit(1)

func _count(m: Node) -> int:
	return m.find_children("*", "", true, false).size()

func _ready() -> void:
	for f in DirAccess.get_files_at("res://scenes/maps"):
		if not f.ends_with(".tscn"):
			continue
		var path := "res://scenes/maps/" + f
		var inside: Node = load(path).instantiate()
		add_child(inside)
		inside.build()
		inside.add_surface_detail()
		await get_tree().process_frame  # MathTemple's baked wall parts go at the frame's end in the tree
		var want := _count(inside)
		inside.free()
		var off: Node = load(path).instantiate()
		off.build()
		off.add_surface_detail()
		add_child(off)  # adopted: its beacons etc. build their own looks in _ready, as in the arena
		var got := _count(off)
		remove_child(off)
		off.merge_static_meshes()  # it folds off the tree too
		off.free()
		if got != want:
			_fail("%s built off the tree has %d nodes, %d in it (build() reached outside the map?)" % [f, got, want])
			return
	# the arena adopts one
	var giza: Node = load("res://scenes/maps/Giza.tscn").instantiate()
	giza.build()
	giza.add_surface_detail()
	giza.set_meta("prebuilt_path", "res://scenes/maps/Giza.tscn")
	Game.set("_prebuilt_map", giza)
	Game.mp_active_match["roster"] = []
	Game.setup_sp_match()
	Game.loadout["map_def"] = load("res://resources/maps/Giza.tres")
	Game.loadout.erase("sp_map_def")
	Game.mp_active_match["roster"] = []
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	await get_tree().process_frame
	if arena.get("_map") != giza or not is_instance_valid(giza):
		_fail("the arena built its own map instead of adopting the prebuilt one")
		return
	var env: Environment = (arena.get_node("WorldEnvironment") as WorldEnvironment).environment
	if not env.fog_enabled or not env.fog_light_color.is_equal_approx(Color("#d9c29a")):
		_fail("the adopted map wasn't dressed (Giza's fog)")
		return
	print("[probe] map_prebuild done")
	get_tree().quit(0)
