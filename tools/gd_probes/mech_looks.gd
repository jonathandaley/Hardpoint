extends Node
# T825 (user 2026-12-30: "Starfield is a little laggy"): each mech's look took 18-37 ms to build, every time (~0.9 ms per new
# BoxMesh) -- most of the loading screen's 1.8 s freeze. Now: a box's arrays come from one stretched cube and must
# match a real BoxMesh's; a design's merged meshes are made once and shared; the materials stay each mech's own.

func _merged_of(m: Node) -> Array:
	return m.find_children("*", "MeshInstance3D", true, false).filter(func(n): return n.mesh is ArrayMesh)

func _ready() -> void:
	var bad: Array[String] = []
	for size in [Vector3.ONE, Vector3(0.31, 2.4, 1.07)]:
		var b := BoxMesh.new()
		b.size = size
		var want := b.get_mesh_arrays()
		var got: Array = MechVisuals.box_arrays(size)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
			var same: bool = want[k].size() == got[k].size()
			for i in want[k].size() if same else 0:
				same = same and (want[k][i] == got[k][i] if k == Mesh.ARRAY_INDEX else want[k][i].is_equal_approx(got[k][i]))
			if not same:
				bad.append("a %s box's array %d isn't a BoxMesh's" % [size, k])
	# the loading screen makes the squads' looks ahead; a path from the net that isn't a mech or a gun is left alone
	const WV := preload("res://scripts/WeaponVisuals.gd")
	Game.mp_active_match["roster"] = [{"squad": [{"mech": "res://resources/mechs/Pegasus.tres", "weapons": ["res://scenes/weapons/RifleHeavy.tscn", ""]},
			{"mech": "res://scenes/arena/Arena.tscn", "weapons": []}, {"mech": 7}, {"mech": "res://resources/mechs/../mechs/Slip.tres"},
			{"mech": "res://resources/mechs/Cesh.tres", "weapons": ["res://scenes/arena/Arena.tscn", 7]}]}]
	await Game._prebuild_looks(Game.get("_arena_loads"))
	Game.mp_active_match["roster"] = []
	var made := {}
	for k: String in MechVisuals._merged:
		made[k.get_slice("|", 0)] = true
	if made.keys() != ["pegasus", "cesh"]:
		bad.append("the loading screen made %s" % [made.keys()])
	if not WV._meshes.keys().any(func(k): return k.begins_with("Rifle@")):
		bad.append("the loading screen made no Rifle")
	var n := 0
	for path: String in load("res://scripts/Lobby.gd").ROSTER:
		var md: Resource = load(path)
		var two: Array = []
		for k in 2:
			var m: Node = md.scene.instantiate()
			MechVisuals.apply(m, md.display_name)
			two.append(m)
		var a := _merged_of(two[0])
		var b := _merged_of(two[1])
		if a.is_empty() or a.size() != b.size():
			bad.append("%s: %d merged parts, then %d" % [md.display_name, a.size(), b.size()])
		else:
			var meshes := {}
			for i in a.size():
				meshes[a[i].mesh] = true
				if a[i].mesh != b[i].mesh or not a[i].position.is_equal_approx(b[i].position) or a[i].get_parent().name != b[i].get_parent().name:
					bad.append("%s: part %d was built again" % [md.display_name, i])
				n += 1
			if meshes.size() != a.size():
				bad.append("%s: two parts share a mesh" % md.display_name)
			var armor: Material = a[0].get_surface_override_material(0)
			if b.any(func(x): return x.get_surface_override_material(0) == armor):
				bad.append("%s: two mechs share their armor material" % md.display_name)
		for m in two:
			m.free()
	if n < 60:
		bad.append("only %d parts seen" % n)
	if not bad.is_empty():
		push_error("[probe] mech_looks FAIL: " + "; ".join(bad.slice(0, 10)))
	print("[probe] mech_looks done (%d merged parts)" % n)
	get_tree().quit(1 if not bad.is_empty() else 0)
