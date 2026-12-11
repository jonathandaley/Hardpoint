extends Node
# T698: rides a mech's view every 2 s during a balance_match; logs draw calls and the node groups that
# draw more than once (same mesh + material, many MeshInstance3D: MultiMesh candidates).
var _t := 0.0
var _draws: Array = []
var _groups := {}
var _cam: Camera3D

func _process(delta: float) -> void:
	_t += delta
	if _t < 2.0:
		return
	_t = 0.0
	var mechs := get_tree().get_nodes_in_group("mechs")
	if mechs.is_empty():
		return
	if _cam == null:
		_cam = Camera3D.new()
		_cam.far = 400.0
		get_tree().root.add_child(_cam)
	var m: Node3D = mechs[randi() % mechs.size()]
	if not is_instance_valid(m) or not m.is_inside_tree():
		return
	var fwd := -m.global_transform.basis.z
	_cam.global_position = m.global_position + Vector3.UP * 4.0 - fwd * 6.0
	_cam.look_at(m.global_position + fwd * 20.0 + Vector3.UP * 1.0)
	_cam.current = true
	await RenderingServer.frame_post_draw
	_draws.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	if _draws.size() % 5 == 0:
		_scan()
	if _draws.size() >= 40:
		_report()

func _scan() -> void:
	for n in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var mat = mi.material_override if mi.material_override != null else mi.get_active_material(0)
		var owner_path := String(mi.get_script().resource_path) if mi.get_script() else ""
		var p := mi.get_parent()
		var key := "%s | %s | parent %s %s" % [mi.mesh.resource_path if mi.mesh.resource_path != "" else mi.mesh.get_class(),
			(mat.resource_path if mat != null and mat.resource_path != "" else (mat.get_class() if mat else "none")),
			p.get_class(), (p.get_script().resource_path.get_file() if p.get_script() else p.name)]
		_groups[key] = maxi(int(_groups.get(key, 0)), 0) + 1

func _report() -> void:
	var d := _draws.duplicate()
	d.sort()
	print("[t698] draws n=%d min %d med %d p90 %d max %d" % [d.size(), d[0], d[d.size() / 2], d[int(d.size() * 0.9)], d[-1]])
	var ks := _groups.keys()
	ks.sort_custom(func(a, b): return _groups[a] > _groups[b])
	for k in ks.slice(0, 25):
		print("[t698] group %5.1f  %s" % [_groups[k] / 8.0, k])
	get_tree().quit()
