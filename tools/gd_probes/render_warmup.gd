extends Node
# T829: the first match after an install froze 200-550 ms when the pod, its trail, the mechs (staged till they land) and
# the first pickup were first drawn: their shaders compiled mid-fight. Every look that drops in is drawn behind the loading
# screen, lamplit and not, though single player is paused then. Needs a real renderer.

const Warmup := preload("res://scripts/ShaderWarmup.gd")
const DropPod := preload("res://scripts/DropPod.gd")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stand_in := Node.new()
	get_tree().root.add_child.call_deferred(stand_in)
	await get_tree().process_frame
	get_tree().current_scene = stand_in
	Game.loadout["team_size"] = 2
	Game.start_sp_match()
	var drawn := {}
	var t0 := Time.get_ticks_msec()
	var warm_ms := 0
	while is_instance_valid(Game.loading) and Time.get_ticks_msec() - t0 < 90000:
		var w := get_tree().root.get_node_or_null("Arena/ShaderWarmup")
		if w != null:
			warm_ms = warm_ms if warm_ms > 0 else Time.get_ticks_msec()
			for c in w.get_children():
				if c is MeshInstance3D:
					drawn["%s %s" % [Warmup.look(c.material_override), c.position.x > 0.5]] = true
			if not w.find_children("*", "Label3D", true, false).is_empty():
				drawn["pickup"] = true
		await get_tree().process_frame
	var bad: Array[String] = []
	var arena := get_tree().root.get_node_or_null("Arena")
	if arena == null or arena.has_node("ShaderWarmup"):
		bad.append("the loading screen went before the warm-up was through")
	var want := {"pod shell": DropPod.shell_material(), "pod trail": DropPod.trail_material()}
	for m in get_tree().get_nodes_in_group("mechs"):
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			for i in (mi.mesh.get_surface_count() if mi.mesh != null else 0):
				if mi.get_active_material(i) != null:
					want["%s's %s" % [m.name, mi.name]] = mi.get_active_material(i)
	var missing := want.keys().filter(func(k): return not (drawn.has(Warmup.look(want[k]) + " true") and drawn.has(Warmup.look(want[k]) + " false")))
	if not missing.is_empty():
		bad.append("%d of %d looks not drawn behind the loading screen (%s)" % [missing.size(), want.size(), missing[0]])
	if not drawn.has("pickup"):
		bad.append("no pickup drawn")
	if not bad.is_empty():
		push_error("[probe] render_warmup FAIL: " + "; ".join(bad))
	print("[probe] render_warmup done (%d looks, lamplit and not, for %d surfaces)" % [drawn.size() / 2, want.size()])
	if arena != null:
		arena.queue_free()
	for i in 5:
		await get_tree().process_frame
	get_tree().quit(1 if not bad.is_empty() else 0)
