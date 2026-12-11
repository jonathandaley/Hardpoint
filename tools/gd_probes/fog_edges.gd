extends Node
# T405 probe (HUMAN_FOUND, queued 2026-11-13: "Make the edges of the maps disappear into fog, so the hard
# world border isn't as jarring. The physical edges are good where they are now, just visual needs an
# upgrade."): every square outdoor map (Forest, Giza, Factory, Swamp, Badlands) gets fog curtains on all
# four edges in its own fog color, the outermost opaque; the walls themselves don't move.
# T676 (HUMAN_FOUND 2026-12-09: "Giza has some of the fog curtains on the map, instead of off the edge, so it's weird
# near the back edge (and presumable the others, too.)"): no curtain stands inside the walls (edge_half from the
# map's center) -- they all go out past the edge, thickening outward.

const MAPS := ["Forest", "Giza", "Factory", "Swamp", "Badlands", "Glacier", "Caldera", "Quarry"]

func _fail(msg: String) -> void:
	push_error("[probe] fog_edges FAIL: " + msg)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for mname in MAPS:
		Game.mp_active_match["roster"] = []
		Game.loadout["team_size"] = 1
		Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % mname)
		var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
		get_tree().root.add_child.call_deferred(arena)
		for i in 3:
			await get_tree().process_frame
		var map: Node = arena.get("_map")
		# T698: one mesh (FogEdges), each curtain a quad; its opacity in the vertex color
		var mi: MeshInstance3D = map.get_node_or_null("FogEdges") if map != null else null
		if map != null and map.find_children("FogEdge_*", "MeshInstance3D", false, false).size() > 0:
			_fail("%s: curtains still drawn one by one" % mname)
		if mi == null or mi.mesh == null:
			_fail("%s: no fog curtains" % mname)
		else:
			var arr: Array = mi.mesh.surface_get_arrays(0)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var half: float = float(map.get("edge_half"))
			var ctr: Vector2 = map.get("center") if map.get("center") is Vector2 else Vector2.ZERO
			var sides := {}
			var opaque := 0
			for q in vs.size() / 6:
				var a := Vector2.ZERO
				for k in 6:
					a += Vector2(vs[q * 6 + k].x, vs[q * 6 + k].z) / 6.0
				a -= ctr
				if maxf(absf(a.x), absf(a.y)) < half - 0.01:
					_fail("%s: fog curtain %d stands %.1f m inside the wall (the play area)" % [mname, q, half - maxf(absf(a.x), absf(a.y))])
					break
				sides["%d,%d" % [signi(roundi(a.x / maxf(absf(a.x), absf(a.y)))), signi(roundi(a.y / maxf(absf(a.x), absf(a.y))))]] = true
				if cs[q * 6].a >= 0.99:
					opaque += 1
			if sides.size() < 4 or opaque < 4 or vs.size() != 6 * 4 * MapScene.FOG_LAYERS.size():
				_fail("%s: fog curtains on %d sides, %d opaque, %d quads (want 4, 4, %d)" % [mname, sides.size(), opaque, vs.size() / 6, 4 * MapScene.FOG_LAYERS.size()])
			if cs[0].a < 0.99:
				_fail("%s: the opaque (outermost) curtain isn't written first, so nearer ones won't blend over it" % mname)
			var env: Environment = (arena.get_node("WorldEnvironment") as WorldEnvironment).environment
			var t: Color = (mi.material_override as ShaderMaterial).get_shader_parameter("tint")
			if env.fog_enabled and not Color(t.r, t.g, t.b).is_equal_approx(Color(env.fog_light_color.r, env.fog_light_color.g, env.fog_light_color.b)):
				_fail("%s: curtains %s, the map's fog %s" % [mname, t, env.fog_light_color])
		arena.queue_free()
		for i in 3:
			await get_tree().process_frame
	print("[probe] fog_edges done")
	get_tree().quit(0)
