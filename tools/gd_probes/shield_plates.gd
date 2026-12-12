extends Node
# T714 probe (handoff s8; user: decoration only): an Everest's breaking shield drops jagged plates
# (ShieldPlates, one MultiMesh) instead of only vanishing -- a few plates per break, thrown, then lying
# flat on the floor near the mech within a few seconds and frozen there (no longer updated); the shield
# itself still hides; repeated breaks never hold more than the cap.

func _fail(msg: String) -> void:
	push_error("[probe] shield_plates: " + msg)

func _ready() -> void:
	var ev: Resource = load("res://resources/mechs/Everest.tres")
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = [ev.resource_path]
	Game.loadout["team_size"] = 1
	Game.settings["casings_long"] = true
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 90:
		await get_tree().physics_frame
	var m: CharacterBody3D = arena.get("player_mech")
	m.invincible = true
	var shield: Node3D = m.get("_shield")
	if shield == null or not shield.visible:
		_fail("Everest spawned without a visible physical shield")
		get_tree().quit(0)
		return
	shield.take_damage(1.0e6)
	await get_tree().process_frame
	if shield.visible:
		_fail("the broken shield is still visible")
	var plates: Node = get_tree().current_scene.get_node_or_null("ShieldPlates")
	if plates == null:
		_fail("no ShieldPlates after the break")
		get_tree().quit(0)
		return
	var n: int = plates.used()
	if n < 3 or n > 8:
		_fail("%d plates (want a few large ones, 3-8)" % n)
	if plates.airborne() != n:
		_fail("only %d of %d plates were thrown" % [plates.airborne(), n])
	var t0 := Time.get_ticks_msec()
	while plates.airborne() > 0 and Time.get_ticks_msec() - t0 < 6000:
		await get_tree().process_frame
	if plates.airborne() > 0:
		_fail("%d plates still moving 6 s after the break" % plates.airborne())
	var space := m.get_world_3d().direct_space_state
	var worst_gap := 0.0
	var worst_tilt := 0.0
	var far := 0.0
	for i in n:
		var p: Vector3 = plates._pos[i]
		var up: Vector3 = Basis(plates._rot[i]) * Vector3.UP
		worst_tilt = maxf(worst_tilt, rad_to_deg(up.angle_to(Vector3.UP)))
		far = maxf(far, Vector2(p.x - m.global_position.x, p.z - m.global_position.z).length())
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 5.0)
		var ex: Array[RID] = []
		ex.assign(m.get_exclude_rids())
		q.exclude = ex
		var hit := space.intersect_ray(q)
		var gap: float = p.y - plates._size[i].y * 0.5 - (float(hit.position.y) if hit else -100.0)
		worst_gap = maxf(worst_gap, absf(gap))
	if worst_gap > 0.05:
		_fail("a settled plate is %.2f m off the floor" % worst_gap)
	if worst_tilt > 3.0:
		_fail("a settled plate is tilted %.1f deg (want flat)" % worst_tilt)
	if far > 10.0:
		_fail("a plate landed %.1f m from the mech" % far)
	# many breaks: never past the cap
	for k in 12:
		shield.activate(100.0)
		shield.take_damage(1.0e6)
	await get_tree().process_frame
	if plates.used() > plates.cap:
		_fail("%d plates held (cap %d)" % [plates.used(), plates.cap])
	print("[probe] shield_plates done (%d plates, off floor %.2f m, tilt %.1f deg, %.1f m out, %d held after 13 breaks / cap %d)" % [
		n, worst_gap, worst_tilt, far, plates.used(), plates.cap])
	get_tree().quit(0)
