extends Node
# T720 probe (user 2026-12-12: the lake "just reads as blue coloring, not ice"): Glacier's lake has
# its own glossy, textured ice sheet, every vertex of it inside the flat part of the lake floor
# (lake_k 1, ground at LAKE_Y) and a few cm over it -- so it never floats over the shore's slope
# or sinks into it. HUMAN_FOUND 2026-12-23 ("Shadows fight with the ice lake on glacier."): a mech's shadow disc on
# the lake lies clear over the sheet (it was at exactly its height).

func _fail(msg: String) -> void:
	push_error("[probe] glacier_ice: " + msg)

func _ready() -> void:
	var map: Node3D = load("res://scenes/maps/Glacier.tscn").instantiate()
	add_child(map)
	map.call("build")
	var sheet: MeshInstance3D = null
	for mi in map.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if m != null and m.albedo_texture != null and m.roughness <= 0.2:
			sheet = mi
	if sheet == null:
		_fail("no glossy textured ice sheet on Glacier")
		get_tree().quit(0)
		return
	var verts: PackedVector3Array = sheet.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var worst_k := 1.0
	var worst_dy := 0.04
	for v in verts:
		worst_k = minf(worst_k, map.call("lake_k", v.x, v.z))
		var dy: float = v.y - float(map.call("ground_y", v.x, v.z))
		if absf(dy - 0.04) > absf(worst_dy - 0.04):
			worst_dy = dy
	if worst_k < 0.999:
		_fail("a sheet vertex reaches the shore slope (lake_k %.3f)" % worst_k)
	if worst_dy < 0.01 or worst_dy > 0.07:
		_fail("the sheet sits %.3f m off the floor somewhere (want ~0.04)" % worst_dy)
	var mech := Node3D.new()
	mech.position = Vector3(0.0, map.call("ground_y", 0.0, 6.0), 6.0)
	add_child(mech)
	var disc: Node3D = preload("res://scripts/BlobShadow.gd").new()
	mech.add_child(disc)
	for i in 3:  # the collider in, then the disc's own _process
		await get_tree().physics_frame
		await get_tree().process_frame
	var over: float = disc.global_position.y - (float(map.get("LAKE_Y")) + worst_dy)
	if not disc.visible or over < 0.02:
		_fail("a mech's shadow on the lake is %.3f m over the ice sheet (visible %s; want 0.02 or more)" % [over, disc.visible])
	var n := sheet.mesh.get_faces().size() / 3
	var up := sheet.mesh.get_faces()
	var a: Vector3 = up[0]
	var b: Vector3 = up[1]
	var c: Vector3 = up[2]
	var normal := (b - a).cross(c - a)  # Godot culls counter-clockwise faces: the visible side's (b-a)x(c-a) points down
	if normal.y > 0.0:
		_fail("the sheet faces down (culled from above)")
	print("[probe] glacier_ice done (%d tris, min lake_k %.3f, height %.3f, roughness %.2f)" % [n, worst_k, worst_dy, (sheet.material_override as StandardMaterial3D).roughness])
	get_tree().quit(0)
