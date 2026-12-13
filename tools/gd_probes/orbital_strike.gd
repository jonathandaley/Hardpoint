extends Node
# T522 probe (user 2026-11-19: "Orbital Strike: replace aerial. Just a transponder. Makes an antenna bloop
# graphic, locks on. Big circle target graphic centered on locked target's position at time of fire,
# doesn't move. 10 seconds later, big boom from above."): fired at a locked target, the strike marks the
# ground under it (a pending entry + a ring there), nothing lands before 10 s, then the target at the
# center takes ~the full hit and one 15 m off (outside the 10 m ring) nothing; a Medium+ enemy bot in
# the ring wants out of it. ORBITAL HV replaced AERIAL HV in the catalog.
const DECK_Y := 400.0
const Orbital := preload("res://scripts/OrbitalStrike.gd")

func _fail(msg: String) -> void:
	push_error("[probe] orbital_strike FAIL: " + msg)
	get_tree().quit(1)

func _plain(m: Node) -> void:
	var es: Node = m.get("_energy_shield")
	if es != null:
		es.set("_active", false)
	var ps: Node = m.get("_shield")
	if is_instance_valid(ps) and ps.visible:
		ps.call("_break")
	m.set("invincible", false)
	m.set("max_health", 5000.0)
	m.set("health", 5000.0)

func _ready() -> void:
	var lobby: Script = load("res://scripts/Lobby.gd")
	var names: Array = (lobby.get_script_constant_map()["WEAPON_CATALOG"] as Array).map(func(w): return w["name"])
	if not names.has("ORBITAL HV") or names.has("AERIAL HV"):
		_fail("the catalog has %s (want ORBITAL HV in place of AERIAL HV)" % str(names))
		return
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300, 2, 300)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var shooter: Node3D = arena.get("_team_mechs")[1][0]
	var t0: Array = arena.get("_team_mechs")[0]
	var hit: Node3D = t0[1]
	var off: Node3D = t0[2]
	var InputSource := load("res://scripts/InputSource.gd")
	# T547: a bot strikes its AI's _target (no lock) -- the shooter gets a still source that names one
	var aim_src := GDScript.new()
	aim_src.source_code = 'extends "res://scripts/InputSource.gd"\nvar _target: Node3D = null\n'
	aim_src.reload()
	for m in [shooter, hit, off]:  # the shooter too: its own AI would fire a second strike
		var src: Node = aim_src.new() if m == shooter else InputSource.new()
		add_child(src)
		m.call("set_input_source", src)
		if m != shooter:
			_plain(m)
	shooter.global_position = Vector3(0, DECK_Y + 0.5, 60)
	hit.global_position = Vector3(0, DECK_Y + 0.5, 0)
	off.global_position = Vector3(15, DECK_Y + 0.5, 0)
	var slot = load("res://scripts/WeaponSlotDef.gd").new()
	slot.slot_size = 1
	slot.position = Vector3(0.7, 1.5, 0.3)
	slot.weapon_scene = load("res://scenes/weapons/OrbitalStrikeHeavy.tscn")
	shooter.call("configure_weapons", [slot])
	shooter.set("invincible", true)
	for i in 10:
		await get_tree().physics_frame
	var w: Node = shooter.get_weapons()[0]
	# T586 (HUMAN_FOUND: "Orbital strike hit indicator should get painted on the ground."): rings laid on a
	# 20-degree slope and over a 1.5 m step both sit just above the surface under every vertex
	var bad_ring: Array = []
	var slope := StaticBody3D.new()
	var scs := CollisionShape3D.new()
	scs.shape = BoxShape3D.new()
	(scs.shape as BoxShape3D).size = Vector3(40, 1, 40)
	slope.add_child(scs)
	arena.add_child(slope)
	slope.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(20.0)), Vector3(100, DECK_Y, 100))
	var step := StaticBody3D.new()
	var tcs := CollisionShape3D.new()
	tcs.shape = BoxShape3D.new()
	(tcs.shape as BoxShape3D).size = Vector3(20, 1.5, 40)
	step.add_child(tcs)
	arena.add_child(step)
	step.global_position = Vector3(-100 + 10.0 - 3.0, DECK_Y + 0.75, -100)  # covers x > -103: most of the ring
	for i in 2:
		await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = arena.get_world_3d().direct_space_state
	for c in [[Vector3(100, DECK_Y + 0.5, 100), "slope"], [Vector3(-100, DECK_Y + 1.5, -100), "step"]]:
		var rr: Node3D = w.call("_make_ring", c[0])
		var mi: MeshInstance3D = rr.get_child(0)
		var worst := 0.0
		for v in (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var g: Vector3 = mi.global_transform * v
			var q := PhysicsRayQueryParameters3D.create(g + Vector3.UP * 5.0, g + Vector3.DOWN * 10.0)
			var gy: float = space.intersect_ray(q).get("position", Vector3.INF).y
			worst = maxf(worst, absf(g.y - gy - 0.15))
		if worst > 0.35:
			bad_ring.append("on the %s a ring vertex is %.2f m off the ground+0.15 (want painted on it)" % [c[1], worst])
		if ((mi.material_override as BaseMaterial3D).no_depth_test):
			bad_ring.append("the ring draws through terrain (want it painted, depth-tested)")
		rr.free()
	slope.free()
	step.free()
	var bad: Array = bad_ring
	if bool(w.get("requires_lock")) or float(shooter.call("lock_weapon_range")) > 0.0:
		bad.append("the orbital still locks on (T547)")
	shooter.get("_input_source").set("_target", hit)
	var h0: float = hit.get("health")
	var confirms := [0]  # T593: the strike's hit marker -- once per enemy in the ring
	w.hit_confirmed.connect(func(): confirms[0] += 1)
	w.call("_do_fire")
	if Orbital.pending.size() != 1:
		bad.append("%d strikes pending after one shot (want 1)" % Orbital.pending.size())
	else:
		var at: Vector3 = Orbital.pending[0][0]
		if Vector2(at.x, at.z).distance_to(Vector2(0, 0)) > 0.5 or absf(at.y - DECK_Y) > 0.6:
			bad.append("marked %s, want the ground under the target (0, %.0f, 0)" % [at, DECK_Y])
		if not is_instance_valid(Orbital.pending[0][4]):
			bad.append("no ring shown")
	hit.global_position = Vector3(0, DECK_Y + 0.5, 0)  # it stays put (a walker would leave)
	# a Medium+ enemy bot in the ring wants out
	var enemy_bot: Node3D = arena.get("_team_mechs")[0][0]
	for a in get_tree().get_nodes_in_group("ai_input_sources"):
		if a.get_parent() != null and a.get_parent().get("pawn") == hit:
			pass
	var ais: Array = get_tree().get_nodes_in_group("ai_input_sources").filter(func(a): return a.get("_own_team") == 0)
	if not ais.is_empty():
		var ai: Node = ais[0]
		var pawn: Node3D = ai.get_parent().get("pawn")
		var was: Vector3 = pawn.global_position
		pawn.global_position = Vector3(3, DECK_Y + 0.5, 0)
		if (ai.call("_strike_escape", pawn) as Vector2) == Vector2.ZERO:
			bad.append("a bot 3 m from the mark doesn't want out")
		pawn.global_position = Vector3(30, DECK_Y + 0.5, 0)
		if (ai.call("_strike_escape", pawn) as Vector2) != Vector2.ZERO:
			bad.append("a bot 30 m from the mark runs from it")
		pawn.global_position = was
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < 9300:
		await get_tree().process_frame
	if float(hit.get("health")) < h0:
		bad.append("damage before 10 s (%.0f at %.1f s)" % [h0 - float(hit.get("health")), (Time.get_ticks_msec() - t) / 1000.0])
	while Time.get_ticks_msec() - t < 11500:
		await get_tree().process_frame
	var took: float = h0 - float(hit.get("health"))
	if absf(took - float(w.get("damage"))) > 40.0:
		bad.append("the target at the center took %.0f (want ~%.0f)" % [took, float(w.get("damage"))])
	if float(off.get("health")) < 5000.0:
		bad.append("a mech 15 m off (outside the 10 m ring) took %.0f" % (5000.0 - float(off.get("health"))))
	if not Orbital.pending.is_empty():
		bad.append("the strike is still pending after it landed")
	if confirms[0] != 1:
		bad.append("%d hit confirms from a strike on 1 enemy in the ring (want 1: the hit marker, T593)" % confirms[0])
	# T541: a PLAYER's orbital -- the trigger alone fires nothing; T544: a pick 244 m away (past the bot lock
	# range) is marked on the ground right there; the shot is spent; the minimap maps clicks back to the ground
	shooter.call("configure_weapons", [slot])
	shooter.set("owner_peer_id", 1)
	for i in 3:
		await get_tree().physics_frame
	var pw: Node = shooter.get_weapons()[0]
	pw.call("fire")
	if not Orbital.pending.is_empty():
		bad.append("a player's orbital fired from the trigger alone")
	var far := Vector3(140, 0, -140)
	pw.call("request_strike", far)
	if Orbital.pending.size() != 1:
		bad.append("%d strikes pending after a player's pick (want 1)" % Orbital.pending.size())
	else:
		var pat: Vector3 = Orbital.pending[0][0]
		if Vector2(pat.x - far.x, pat.z - far.z).length() > 0.5 or absf(pat.y - DECK_Y) > 0.6:
			bad.append("a pick at %s (244 m off) marked %s (want there, on the deck)" % [far, pat])
	if int(pw.get("ammo")) != 0:
		bad.append("the player's strike didn't spend its shot (ammo %d)" % int(pw.get("ammo")))
	var mm: Control = load("res://scripts/Minimap.gd").new()
	mm.size = Vector2(280, 280)
	mm.set("center", Vector2(10, -20))
	mm.set("half", 150.0)
	var wp := Vector3(60, 0, -95)
	var back: Vector3 = mm.call("from_map", mm.call("to_map", wp))
	if back.distance_to(wp) > 0.01:
		bad.append("minimap from_map(to_map(%s)) = %s" % [wp, back])
	mm.free()
	# T543 (user 2026-11-21: the third orbital hit the map center): the click path -- three orbitals fired
	# together, three clicks, each lands where it was clicked (the last one went to (0,0,0))
	var pm: Node3D = arena.get("player_mech")
	pm.call("configure_weapons", [slot, slot, slot])
	pm.set("owner_peer_id", 1)
	pm.global_position = Vector3(0, DECK_Y + 0.5, -40)
	for i in 3:
		await get_tree().physics_frame
	var ot: Node = arena.get_node("OrbitalTargeting")
	ot.call("_open_for", pm.get_weapons().duplicate())
	var amm: Control = arena.get("hud").get("minimap")
	var picks := [Vector3(30, 0, -70), Vector3(-50, 0, -20), Vector3(20, 0, 30)]
	var n0 := Orbital.pending.size()
	var want := Vector2.ZERO  # T736: the last click's screen position, read while the map is centered
	for pk in picks:
		want = amm.get_global_transform_with_canvas() * (amm.call("to_map", pk) as Vector2)
		ot.call("_click", amm.call("to_map", pk))
	if ot.get("_open"):
		bad.append("targeting still open after the last click")
	if Orbital.pending.size() - n0 != 3:
		bad.append("%d strikes after 3 clicks (want 3)" % (Orbital.pending.size() - n0))
	else:
		for i in 3:
			var got: Vector3 = Orbital.pending[n0 + i][0]
			if Vector2(got.x - picks[i].x, got.z - picks[i].z).length() > 0.5:
				bad.append("click %d at %s landed at %s" % [i + 1, picks[i], got])
	# T736: an orbital not ready at that pull reopens targeting on its own: the cursor goes back to the last click
	# (the minimap is centered the same way again), not the screen center where a freed mouse lands
	var at: Vector2 = ot.call("_reopen_at")
	if at.distance_to(want) > 1.0:
		bad.append("a quick reopen puts the cursor at %s, not the last click %s" % [at, want])
	ot.set("_last_click_ms", Time.get_ticks_msec() - 60000)
	if (ot.call("_reopen_at") as Vector2).x != INF:
		bad.append("a reopen a minute later still jumps to the old click")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] orbital_strike done (center took %.0f, 1 hit confirm, 15 m off 0; player pick 244 m off lands there; 3 clicks land at 3 picks)" % took)
	get_tree().quit(0)
