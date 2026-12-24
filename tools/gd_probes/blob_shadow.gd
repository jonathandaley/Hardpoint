extends Node
# T193 probe: the sun casts no shadows and a disc sits on the ground under every mech
# (hidden while stealthed). T315: blob is the only mode -- a profile that saved the old
# "full" setting gets the same.

func _fail(msg: String) -> void:
	push_error("[probe] blob_shadow: " + msg)

func _arena() -> Node:
	Game.mp_active_match["roster"] = []
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 90:
		await get_tree().physics_frame
	return arena

func _blob(m: Node) -> MeshInstance3D:
	for c in m.get_children():
		if c is MeshInstance3D and c.has_method("_material"):
			return c
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.loadout["team_size"] = 2
	var arena: Node = await _arena()
	if arena.get_node("Sun").shadow_enabled:
		_fail("BLOB mode left the sun casting shadows")
	var checked := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		var b := _blob(m)
		if b == null or not b.visible:
			_fail("%s has no visible blob shadow" % m.name)
			continue
		var feet: Vector3 = (m as Node3D).global_position
		var flat := Vector2(b.global_position.x - feet.x, b.global_position.z - feet.z).length()
		if flat > 0.2 or absf(b.global_position.y - feet.y) > 1.0:
			_fail("%s blob is %.2f m off in plan, %.2f m off in height" % [m.name, flat, b.global_position.y - feet.y])
		checked += 1
	# T698: one MultiMesh draws every disc; the discs' own nodes draw nothing
	var mmis: Array = arena.find_children("*", "MultiMeshInstance3D", true, false).filter(
			func(n): return (n as MultiMeshInstance3D).multimesh != null and (n as MultiMeshInstance3D).multimesh.mesh is QuadMesh \
				and (n as MultiMeshInstance3D).multimesh.use_colors and (n as MultiMeshInstance3D).multimesh.mesh.material == _blob(get_tree().get_nodes_in_group("mechs")[0]).call("_material"))
	if mmis.size() != 1:
		_fail("blob discs in %d shared MultiMeshes (want 1)" % mmis.size())
	else:
		var mm: MultiMesh = (mmis[0] as MultiMeshInstance3D).multimesh
		var shown := 0
		for i in mm.visible_instance_count:
			if mm.get_instance_transform(i).basis.get_scale().x > 0.01:
				shown += 1
		if shown != checked:
			_fail("%d discs drawn by the MultiMesh, %d mechs" % [shown, checked])
	for m in get_tree().get_nodes_in_group("mechs"):
		if _blob(m) != null and _blob(m).mesh != null:
			_fail("%s's disc still draws by itself" % m.name)
			break
	var m0: Node = arena.get("player_mech")
	m0.set("is_stealthy", true)
	for i in 2:  # process_frame fires before _process: the blob updates on the frame after
		await get_tree().process_frame
	if _blob(m0).visible:
		_fail("blob shadow shows a stealthed mech")
	m0.set("is_stealthy", false)
	arena.queue_free()
	await get_tree().process_frame
	Game.settings["shadows"] = "full"  # an old profile's saved FULL: ignored since T315
	arena = await _arena()
	if arena.get_node("Sun").shadow_enabled:
		_fail("an old saved FULL setting brought the sun's shadows back")
	if not get_tree().get_nodes_in_group("mechs").all(func(m): return _blob(m) != null):
		_fail("an old saved FULL setting dropped the blob shadows")
	Game.settings.erase("shadows")
	# the title reel's hand-over (AttractReel): out with the old arena and in with the next in one frame
	get_tree().root.remove_child(arena)
	arena.queue_free()
	arena = await _arena()
	var drawn := arena.find_children("*", "MultiMeshInstance3D", true, false).filter(
			func(n): return n == preload("res://scripts/BlobShadow.gd")._mmi and (n as MultiMeshInstance3D).multimesh.visible_instance_count > 0)
	if drawn.size() != 1:
		_fail("no blob shadows in an arena built the frame the last one was freed")
	print("[probe] blob_shadow done (%d mechs with discs)" % checked)
	get_tree().quit(0)
