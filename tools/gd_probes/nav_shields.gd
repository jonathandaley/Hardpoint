extends Node
# T803 probe (user 2026-12-24 pasted "Navigation region synchronization had 2 edge error(s)"): Everest's shield is a
# static body, so an Everest on its spawn was baked into the bots' navmesh as a wall for the whole match (on Giza it
# also folded triangles over each other: the warning, and detours). The bake must take in the map only.

const Lobby := preload("res://scripts/Lobby.gd")

func _fail(msg: String) -> void:
	push_error("[probe] nav_shields FAIL: " + msg)
	get_tree().quit(1)

func _floats(nm: NavigationMesh, region: Node) -> int:
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, region)
	return src.get_vertices().size()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	Game.force_drops = false  # on the field at once, as in the bake that went wrong
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.loadout["map_def"] = load("res://resources/maps/Factory.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = Lobby.kit_squad([["Everest", "MG"]])
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	var region: NavigationRegion3D = arena.get("_nav_region")
	for i in 3000:
		if region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
			break
		await get_tree().physics_frame
	var nm := region.navigation_mesh
	var every := nm.duplicate() as NavigationMesh
	every.geometry_collision_mask = 0xFFFFFFFF
	var baked := _floats(nm, region)
	var all := _floats(every, region)
	for s in arena.find_children("PhysicalShield*", "StaticBody3D", true, false):
		s.free()
	var map_only := _floats(every, region)
	print("[nav_shields] vertices baked %d, every static body %d, the map alone %d" % [baked / 3, all / 3, map_only / 3])
	if all <= map_only:
		return _fail("no Everest shield on the field: the probe tests nothing")
	if baked != map_only:
		return _fail("the navmesh bakes more (or less) than the map")
	print("[probe] nav_shields done")
	arena.free()
	await get_tree().process_frame
	get_tree().quit(0)
